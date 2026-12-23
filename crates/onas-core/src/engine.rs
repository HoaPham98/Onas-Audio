#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
use crate::ffi;
#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
use crate::g2p::G2pFrontend;
use crate::vipocket_onnx::{ViPocketOnnxSession, ViPocketScales, VIPOCKET_SAMPLE_RATE};
use crate::wav_cache::{AtomicWavWriter, WavWriteResult};
use vipocket_phonemizer::{
    build_router_telemetry, phonemize_chunks_with_router, MicroRouter, RouterTelemetryKind,
    SeaDictionary, VocabConfig,
};
#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
use std::ffi::CStr;
use std::fs;
#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
use std::os::raw::{c_int, c_void};
use std::path::{Path, PathBuf};
#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
use std::ptr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{mpsc, Arc, Mutex, OnceLock};
use std::thread;
use std::time::Instant;

#[derive(Debug, Clone)]
pub struct AssetFileStatus {
    pub id: String,
    pub label: String,
    pub path: String,
    pub ok: bool,
    pub detail: String,
}

#[derive(Debug, Clone)]
pub struct AssetStatus {
    pub root: String,
    pub all_ready: bool,
    pub items: Vec<AssetFileStatus>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum EnginePhase {
    Uninitialized,
    Initializing,
    Ready,
    Synthesizing,
    Stopping,
    Error,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum ComputeBackendPreference {
    #[default]
    Cpu,
    Gpu,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum LocalTtsEngineKind {
    #[default]
    VieNeuV3Turbo,
    ViPocketV1,
    ViPocketV2,
}

impl LocalTtsEngineKind {
    pub fn sample_rate(self) -> u32 {
        match self {
            Self::VieNeuV3Turbo => 48_000,
            Self::ViPocketV1 | Self::ViPocketV2 => VIPOCKET_SAMPLE_RATE,
        }
    }
}

#[derive(Debug, Clone)]
pub struct EngineStatus {
    pub phase: EnginePhase,
    pub asset_root: Option<String>,
    pub threads: i32,
    pub build_version: String,
    pub active_backend: Option<String>,
    pub backend_fallback_reason: Option<String>,
    pub last_error: Option<String>,
    pub active_engine: LocalTtsEngineKind,
    pub active_voice: String,
    pub sample_rate: u32,
}

#[derive(Debug, Clone)]
pub struct StreamingMetricsEvent {
    pub phase: String,
    pub ttfa_ms: Option<f64>,
    pub frames: u64,
    pub audio_duration_s: f64,
    pub elapsed_s: f64,
    pub rtf: Option<f64>,
    pub phonemes_preview: Option<String>,
    pub error: Option<String>,
}

pub type StatusCallback = Arc<dyn Fn(EngineStatus) + Send + Sync>;
pub type MetricsCallback = Arc<dyn Fn(StreamingMetricsEvent) + Send + Sync>;
pub type RouterTelemetryCallback = Arc<dyn Fn(String) + Send + Sync>;

#[derive(Clone, Default)]
pub struct EventSinks {
    status: Arc<Mutex<Option<StatusCallback>>>,
    metrics: Arc<Mutex<Option<MetricsCallback>>>,
    router_telemetry: Arc<Mutex<Option<RouterTelemetryCallback>>>,
    router_telemetry_enabled: Arc<AtomicBool>,
    router_telemetry_include_phonemes: Arc<AtomicBool>,
}

impl EventSinks {
    pub fn set_status_callback(&self, cb: StatusCallback) {
        *self.status.lock().unwrap() = Some(cb);
    }

    pub fn set_metrics_callback(&self, cb: MetricsCallback) {
        *self.metrics.lock().unwrap() = Some(cb);
    }

    pub fn set_router_telemetry_callback(&self, cb: RouterTelemetryCallback) {
        *self.router_telemetry.lock().unwrap() = Some(cb);
    }

    pub fn set_router_telemetry_enabled(&self, enabled: bool, include_phonemes: bool) {
        self.router_telemetry_enabled
            .store(enabled, Ordering::Release);
        self.router_telemetry_include_phonemes
            .store(include_phonemes, Ordering::Release);
    }

    pub fn router_telemetry_include_phonemes(&self) -> bool {
        self.router_telemetry_include_phonemes.load(Ordering::Acquire)
    }

    pub fn router_telemetry_active(&self) -> bool {
        self.router_telemetry_enabled.load(Ordering::Acquire)
            && self.router_telemetry.lock().unwrap().is_some()
    }

    fn emit_status(&self, event: &EngineStatus) {
        if let Some(cb) = self.status.lock().unwrap().as_ref() {
            cb(event.clone());
        }
    }

    fn emit_metrics(&self, event: &StreamingMetricsEvent) {
        if let Some(cb) = self.metrics.lock().unwrap().as_ref() {
            cb(event.clone());
        }
    }

    fn emit_router_telemetry(&self, line: String) {
        if !self.router_telemetry_enabled.load(Ordering::Acquire) {
            return;
        }
        let cb = self.router_telemetry.lock().unwrap().clone();
        if let Some(cb) = cb {
            cb(line);
        }
    }
}

pub fn default_asset_root() -> PathBuf {
    let manifest_guess = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .and_then(|p| p.parent())
        .map(|p| p.join("assets").join("vieneu"));
    if let Some(ref p) = manifest_guess {
        if p.exists() {
            return p.clone();
        }
    }
    std::env::current_dir()
        .unwrap_or_else(|_| PathBuf::from("."))
        .join("assets")
        .join("vieneu")
}

pub fn resolve_sea_g2p_path(asset_root: &Path) -> Option<PathBuf> {
    let local = asset_root.join("g2p").join("sea_g2p.bin");
    if local.is_file() {
        return Some(local);
    }
    if let Some(sibling) = asset_root
        .parent()
        .map(|p| p.join("vieneu").join("g2p").join("sea_g2p.bin"))
    {
        if sibling.is_file() {
            return Some(sibling);
        }
    }
    let repo_fallback = default_asset_root().join("g2p").join("sea_g2p.bin");
    if repo_fallback.is_file() {
        return Some(repo_fallback);
    }
    None
}

#[allow(dead_code)]
pub const VIPOCKET_FP32_MODEL_FILE: &str = "vipocket_tts_v1_fp32.onnx";
#[allow(dead_code)]
pub const VIPOCKET_FP16_MODEL_FILE: &str = "vipocket_tts_v1_fp16.onnx";
#[allow(dead_code)]
pub const VIPOCKET_V2_FP32_MODEL_FILE: &str = "vipocket_tts_v2_fp32.onnx";
#[allow(dead_code)]
pub const VIPOCKET_V2_FP16_MODEL_FILE: &str = "vipocket_tts_v2_fp16.onnx";

pub const VIPOCKET_V1_LENGTH_SCALE: f32 = 1.0;
pub const VIPOCKET_V2_NGOC_HUYEN_LENGTH_SCALE: f32 = 1.0;
pub const VIPOCKET_V2_THIEN_TAM_DUC_LENGTH_SCALE: f32 = 0.85;

#[allow(dead_code)]
pub fn vipocket_model_filename_for_os(target_os: &str) -> &'static str {
    match target_os {
        "windows" | "linux" | "macos" => VIPOCKET_FP32_MODEL_FILE,
        _ => VIPOCKET_FP16_MODEL_FILE,
    }
}

#[allow(dead_code)]
pub fn vipocket_v2_model_filename_for_os(target_os: &str) -> &'static str {
    match target_os {
        "windows" | "linux" | "macos" => VIPOCKET_V2_FP32_MODEL_FILE,
        _ => VIPOCKET_V2_FP16_MODEL_FILE,
    }
}

pub const fn vipocket_model_filename() -> &'static str {
    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
    {
        VIPOCKET_FP32_MODEL_FILE
    }
    #[cfg(not(any(target_os = "windows", target_os = "linux", target_os = "macos")))]
    {
        VIPOCKET_FP16_MODEL_FILE
    }
}

pub const fn vipocket_v2_model_filename() -> &'static str {
    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
    {
        VIPOCKET_V2_FP32_MODEL_FILE
    }
    #[cfg(not(any(target_os = "windows", target_os = "linux", target_os = "macos")))]
    {
        VIPOCKET_V2_FP16_MODEL_FILE
    }
}

pub fn resolve_vipocket_voice(
    engine: LocalTtsEngineKind,
    voice_id: &str,
) -> Result<(Option<i64>, f32, &'static str), String> {
    match engine {
        LocalTtsEngineKind::ViPocketV1 => Ok((None, VIPOCKET_V1_LENGTH_SCALE, "vipocket_v1")),
        LocalTtsEngineKind::ViPocketV2 => match voice_id.trim() {
            "ngoc_huyen" => Ok((Some(0), VIPOCKET_V2_NGOC_HUYEN_LENGTH_SCALE, "ngoc_huyen")),
            "thien_tam_duc" => Ok((
                Some(1),
                VIPOCKET_V2_THIEN_TAM_DUC_LENGTH_SCALE,
                "thien_tam_duc",
            )),
            other => Err(format!(
                "Unsupported ViPocket-TTS v2 voice '{other}': expected 'ngoc_huyen' or 'thien_tam_duc'"
            )),
        },
        LocalTtsEngineKind::VieNeuV3Turbo => {
            Err("resolve_vipocket_voice does not apply to VieNeuV3Turbo".to_string())
        }
    }
}

pub fn check_assets(root: &Path) -> AssetStatus {
    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
    {
        check_assets_for_engine(root, LocalTtsEngineKind::VieNeuV3Turbo, "ngoc_huyen")
    }
    #[cfg(not(any(target_os = "windows", target_os = "linux", target_os = "macos")))]
    {
        check_assets_for_engine(root, LocalTtsEngineKind::ViPocketV1, "vipocket_v1")
    }
}

pub fn check_assets_for_engine(
    root: &Path,
    engine: LocalTtsEngineKind,
    _voice_id: &str,
) -> AssetStatus {
    match engine {
        LocalTtsEngineKind::VieNeuV3Turbo => check_vieneu_assets(root),
        LocalTtsEngineKind::ViPocketV1 => check_vipocket_assets(root),
        LocalTtsEngineKind::ViPocketV2 => check_vipocket_v2_assets(root),
    }
}

fn check_vipocket_v2_assets(root: &Path) -> AssetStatus {
    let model_filename = vipocket_v2_model_filename();
    let model_path = root.join("models").join(model_filename);
    let g2p_path =
        resolve_sea_g2p_path(root).unwrap_or_else(|| root.join("g2p").join("sea_g2p.bin"));
    let model_label = if model_filename == VIPOCKET_V2_FP32_MODEL_FILE {
        format!("ViPocket-TTS v2 FP32 ONNX ({model_filename})")
    } else {
        format!("ViPocket-TTS v2 FP16 ONNX ({model_filename})")
    };

    let items = vec![
        check_non_empty_file("vipocket_v2_model", &model_label, &model_path),
        check_non_empty_file("g2p", "SEA-G2P Dictionary (sea_g2p.bin)", &g2p_path),
    ];
    let all_ready = items.iter().all(|i| i.ok);
    AssetStatus {
        root: root.display().to_string(),
        all_ready,
        items,
    }
}

fn check_vipocket_assets(root: &Path) -> AssetStatus {
    let model_filename = vipocket_model_filename();
    let model_path = root.join("models").join(model_filename);
    let g2p_path = resolve_sea_g2p_path(root).unwrap_or_else(|| root.join("g2p").join("sea_g2p.bin"));
    let model_label = if model_filename == VIPOCKET_FP32_MODEL_FILE {
        format!("ViPocket-TTS v1 FP32 ONNX ({model_filename})")
    } else {
        format!("ViPocket-TTS v1 FP16 ONNX ({model_filename})")
    };

    let items = vec![
        check_non_empty_file("vipocket_model", &model_label, &model_path),
        check_non_empty_file(
            "g2p",
            "SEA-G2P Dictionary (sea_g2p.bin)",
            &g2p_path,
        ),
    ];

    let all_ready = items.iter().all(|i| i.ok);
    AssetStatus {
        root: root.display().to_string(),
        all_ready,
        items,
    }
}

#[cfg(not(any(target_os = "windows", target_os = "linux", target_os = "macos")))]
fn check_vieneu_assets(root: &Path) -> AssetStatus {
    AssetStatus {
        root: root.display().to_string(),
        all_ready: false,
        items: vec![AssetFileStatus {
            id: "unsupported".to_string(),
            label: "VieNeu-TTS v3 Turbo".to_string(),
            path: String::new(),
            ok: false,
            detail: "VieNeu-TTS v3 Turbo is supported on desktop only; mobile supports ViPocket-TTS v1 only.".to_string(),
        }],
    }
}

#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
fn check_vieneu_assets(root: &Path) -> AssetStatus {
    let model_path = root.join("models").join("vieneu-v3-turbo-q8_0.gguf");
    let g2p_path = root.join("g2p").join("sea_g2p.bin");
    let ref_codes_path = root.join("voices").join("ngoc_huyen").join("ref_codes.txt");
    let speaker_emb_path = root.join("voices").join("ngoc_huyen").join("speaker.emb.txt");

    let mut items = Vec::with_capacity(4);

    items.push(check_non_empty_file(
        "model",
        "VieNeu-TTS v3 Turbo Q8_0 GGUF",
        &model_path,
    ));
    items.push(check_non_empty_file(
        "g2p",
        "SEA-G2P Dictionary (sea_g2p.bin)",
        &g2p_path,
    ));
    items.push(check_non_empty_file(
        "ref_codes",
        "Ngọc Huyền ref_codes.txt",
        &ref_codes_path,
    ));

    let emb_item = match validate_speaker_embedding(&speaker_emb_path) {
        Ok(detail) => AssetFileStatus {
            id: "speaker_emb".to_string(),
            label: "Ngọc Huyền speaker.emb.txt (PR #234)".to_string(),
            path: speaker_emb_path.display().to_string(),
            ok: true,
            detail,
        },
        Err(err) => AssetFileStatus {
            id: "speaker_emb".to_string(),
            label: "Ngọc Huyền speaker.emb.txt (PR #234)".to_string(),
            path: speaker_emb_path.display().to_string(),
            ok: false,
            detail: err,
        },
    };
    items.push(emb_item);

    let all_ready = items.iter().all(|i| i.ok);
    AssetStatus {
        root: root.display().to_string(),
        all_ready,
        items,
    }
}

fn check_non_empty_file(id: &str, label: &str, path: &Path) -> AssetFileStatus {
    match fs::metadata(path) {
        Ok(meta) if meta.is_file() && meta.len() > 0 => AssetFileStatus {
            id: id.to_string(),
            label: label.to_string(),
            path: path.display().to_string(),
            ok: true,
            detail: format!("{:.1} MB", meta.len() as f64 / (1024.0 * 1024.0)),
        },
        Ok(_) => AssetFileStatus {
            id: id.to_string(),
            label: label.to_string(),
            path: path.display().to_string(),
            ok: false,
            detail: "File is empty or not a regular file".to_string(),
        },
        Err(_) => AssetFileStatus {
            id: id.to_string(),
            label: label.to_string(),
            path: path.display().to_string(),
            ok: false,
            detail: "File not found".to_string(),
        },
    }
}

#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
fn validate_speaker_embedding(path: &Path) -> Result<String, String> {
    let content = fs::read_to_string(path).map_err(|_| "File not found".to_string())?;
    let mut count = 0usize;
    for token in content.split(',') {
        let trimmed = token.trim();
        if trimmed.is_empty() {
            continue;
        }
        let val: f32 = trimmed
            .parse()
            .map_err(|_| format!("Invalid float in speaker.emb.txt: {trimmed}"))?;
        if !val.is_finite() {
            return Err("Non-finite float in speaker.emb.txt".to_string());
        }
        count += 1;
    }
    if count != 192 {
        return Err(format!("Expected 192 floats, found {count}"));
    }
    Ok("192-d finite floats".to_string())
}

#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
struct LoadedSession {
    registry: *mut ffi::audiocpp_registry,
    model: *mut ffi::audiocpp_model,
    session: *mut ffi::audiocpp_session,
    ref_codes_path: String,
    speaker_emb_path: String,
}

#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
impl Drop for LoadedSession {
    fn drop(&mut self) {
        unsafe {
            if !self.session.is_null() {
                ffi::audiocpp_session_free(self.session);
            }
            if !self.model.is_null() {
                ffi::audiocpp_model_free(self.model);
            }
            if !self.registry.is_null() {
                ffi::audiocpp_registry_free(self.registry);
            }
        }
    }
}

static VIPOCKET_ROUTER: OnceLock<Result<MicroRouter, String>> = OnceLock::new();

fn embedded_vipocket_router() -> Result<&'static MicroRouter, String> {
    VIPOCKET_ROUTER
        .get_or_init(|| {
            MicroRouter::from_embedded()
                .map_err(|e| format!("Failed to load embedded VPRT v1 micro-router: {e}"))
        })
        .as_ref()
        .map_err(|e| e.clone())
}

fn vipocket_router_telemetry_line(
    raw_text: &str,
    out: &vipocket_phonemizer::PhonemizeOutput,
    route: Option<&vipocket_phonemizer::RouteResult>,
    router: &MicroRouter,
    dict: &SeaDictionary,
    include_phonemes: bool,
) -> Option<String> {
    build_router_telemetry(
        raw_text,
        out,
        route,
        Some(router),
        Some(dict),
        RouterTelemetryKind::Trace,
        include_phonemes,
        None,
    )
    .map(|record| record.to_jsonl())
}

enum ActiveBackend {
    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
    VieNeu {
        session: LoadedSession,
        g2p: G2pFrontend,
    },
    ViPocket {
        session: ViPocketOnnxSession,
        dict: SeaDictionary,
        vocab: VocabConfig,
        speaker_id: Option<i64>,
        fixed_length_scale: f32,
        engine: LocalTtsEngineKind,
        model_path: PathBuf,
        threads: i32,
    },
}

enum SynthCmd {
    Init {
        asset_root: PathBuf,
        threads: i32,
        backend: ComputeBackendPreference,
        engine: LocalTtsEngineKind,
        voice_id: String,
        reply: mpsc::Sender<Result<EngineStatus, String>>,
    },
    SynthesizeToWav {
        text: String,
        cache_wav_path: String,
        trailing_pause_ms: u32,
        reply: mpsc::Sender<Result<Option<WavWriteResult>, String>>,
    },
}

pub struct EngineManager {
    synth_tx: mpsc::Sender<SynthCmd>,
    status: Arc<Mutex<EngineStatus>>,
    sinks: EventSinks,
    synth_busy: Arc<AtomicBool>,
    cancel_flag: Arc<AtomicBool>,
    vipocket_scales: Arc<Mutex<ViPocketScales>>,
}

impl EngineManager {
    pub fn new() -> Self {
        #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
        let build_version = unsafe {
            let ptr = ffi::audiocpp_build_version();
            if ptr.is_null() {
                "unknown".to_string()
            } else {
                CStr::from_ptr(ptr).to_str().unwrap_or("unknown").to_string()
            }
        };
        #[cfg(not(any(target_os = "windows", target_os = "linux", target_os = "macos")))]
        let build_version = format!("vipocket-onnx-{}", env!("CARGO_PKG_VERSION"));

        #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
        let (default_engine, default_voice) =
            (LocalTtsEngineKind::VieNeuV3Turbo, "ngoc_huyen".to_string());
        #[cfg(not(any(target_os = "windows", target_os = "linux", target_os = "macos")))]
        let (default_engine, default_voice) =
            (LocalTtsEngineKind::ViPocketV1, "vipocket_v1".to_string());

        let status = Arc::new(Mutex::new(EngineStatus {
            phase: EnginePhase::Uninitialized,
            asset_root: None,
            threads: 4,
            build_version,
            active_backend: None,
            backend_fallback_reason: None,
            last_error: None,
            active_engine: default_engine,
            active_voice: default_voice,
            sample_rate: default_engine.sample_rate(),
        }));

        let sinks = EventSinks::default();
        let (synth_tx, synth_rx) = mpsc::channel::<SynthCmd>();
        let synth_busy = Arc::new(AtomicBool::new(false));
        let cancel_flag = Arc::new(AtomicBool::new(false));

        let sw_status = Arc::clone(&status);
        let sw_sinks = sinks.clone();
        let sw_busy = Arc::clone(&synth_busy);
        let sw_cancel_flag = Arc::clone(&cancel_flag);
        let vipocket_scales = Arc::new(Mutex::new(ViPocketScales::default()));
        let sw_scales = Arc::clone(&vipocket_scales);
        thread::Builder::new()
            .name("audiocpp-tts-worker".to_string())
            .spawn(move || {
                run_synth_worker(synth_rx, sw_status, sw_sinks, sw_busy, sw_cancel_flag, sw_scales);
            })
            .expect("failed to spawn TTS synth worker thread");

        Self {
            synth_tx,
            status,
            sinks,
            synth_busy,
            cancel_flag,
            vipocket_scales,
        }
    }

    pub fn set_vipocket_scales(&self, scales: ViPocketScales) -> Result<(), String> {
        let validated = scales.validate()?;
        *self.vipocket_scales.lock().unwrap() = validated;
        Ok(())
    }

    pub fn set_status_callback(&self, cb: StatusCallback) {
        self.sinks.set_status_callback(cb);
        let current = self.get_status();
        self.sinks.emit_status(&current);
    }

    pub fn set_metrics_callback(&self, cb: MetricsCallback) {
        self.sinks.set_metrics_callback(cb);
    }

    pub fn set_router_telemetry_callback(&self, cb: RouterTelemetryCallback) {
        self.sinks.set_router_telemetry_callback(cb);
    }

    pub fn set_router_telemetry_enabled(&self, enabled: bool, include_phonemes: bool) {
        self.sinks
            .set_router_telemetry_enabled(enabled, include_phonemes);
    }

    pub fn get_status(&self) -> EngineStatus {
        self.status.lock().unwrap().clone()
    }

    pub fn init_engine(
        &self,
        asset_root: PathBuf,
        threads: i32,
        backend: ComputeBackendPreference,
    ) -> Result<EngineStatus, String> {
        self.init_engine_with_options(
            asset_root,
            threads,
            backend,
            LocalTtsEngineKind::VieNeuV3Turbo,
            "ngoc_huyen".to_string(),
        )
    }

    pub fn init_engine_with_options(
        &self,
        asset_root: PathBuf,
        threads: i32,
        backend: ComputeBackendPreference,
        engine: LocalTtsEngineKind,
        voice_id: String,
    ) -> Result<EngineStatus, String> {
        if self
            .synth_busy
            .compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire)
            .is_err()
        {
            return Err("Engine is currently busy; wait or cancel first".to_string());
        }

        let (reply_tx, reply_rx) = mpsc::channel();
        if self
            .synth_tx
            .send(SynthCmd::Init {
                asset_root,
                threads: threads.max(1),
                backend,
                engine,
                voice_id,
                reply: reply_tx,
            })
            .is_err()
        {
            self.synth_busy.store(false, Ordering::Release);
            return Err("Engine worker thread stopped unexpectedly".to_string());
        }

        reply_rx
            .recv()
            .map_err(|_| "Engine initialization channel closed".to_string())?
    }

    pub fn synthesize_to_wav(
        &self,
        text: String,
        cache_wav_path: String,
        trailing_pause_ms: u32,
    ) -> Result<Option<WavWriteResult>, String> {
        if text.trim().is_empty() {
            return Err("Input text must not be empty".to_string());
        }

        let current_phase = self.get_status().phase;
        if current_phase != EnginePhase::Ready {
            return Err(format!(
                "Engine is not ready for synthesis (current phase: {current_phase:?})"
            ));
        }

        if self
            .synth_busy
            .compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire)
            .is_err()
        {
            return Err("Synthesis already in progress".to_string());
        }

        self.cancel_flag.store(false, Ordering::Release);
        let (reply_tx, reply_rx) = mpsc::channel();
        if self
            .synth_tx
            .send(SynthCmd::SynthesizeToWav {
                text,
                cache_wav_path,
                trailing_pause_ms,
                reply: reply_tx,
            })
            .is_err()
        {
            self.synth_busy.store(false, Ordering::Release);
            return Err("Engine worker thread stopped unexpectedly".to_string());
        }
        reply_rx
            .recv()
            .map_err(|_| "SynthesizeToWav reply channel closed".to_string())?
    }

    pub fn cancel_synthesis(&self) -> Result<(), String> {
        self.cancel_flag.store(true, Ordering::Release);
        let mut guard = self.status.lock().unwrap();
        if guard.phase == EnginePhase::Synthesizing {
            guard.phase = EnginePhase::Stopping;
        }
        let snapshot = guard.clone();
        drop(guard);
        self.sinks.emit_status(&snapshot);
        Ok(())
    }
}

fn update_status(
    status: &Arc<Mutex<EngineStatus>>,
    sinks: &EventSinks,
    f: impl FnOnce(&mut EngineStatus),
) -> EngineStatus {
    let mut guard = status.lock().unwrap();
    f(&mut guard);
    let snapshot = guard.clone();
    drop(guard);
    sinks.emit_status(&snapshot);
    snapshot
}

fn run_synth_worker(
    rx: mpsc::Receiver<SynthCmd>,
    status: Arc<Mutex<EngineStatus>>,
    sinks: EventSinks,
    synth_busy: Arc<AtomicBool>,
    cancel_flag: Arc<AtomicBool>,
    vipocket_scales: Arc<Mutex<ViPocketScales>>,
) {
    let mut active: Option<ActiveBackend> = None;

    while let Ok(cmd) = rx.recv() {
        match cmd {
            SynthCmd::Init {
                asset_root,
                threads,
                backend,
                engine,
                voice_id,
                reply,
            } => {
                update_status(&status, &sinks, |s| {
                    s.phase = EnginePhase::Initializing;
                    s.last_error = None;
                });

                let res = init_session_on_worker(
                    &asset_root,
                    threads,
                    backend,
                    engine,
                    &voice_id,
                    &mut active,
                );

                let final_status = match res {
                    Ok((active_backend, fallback_reason, resolved_voice)) => {
                        update_status(&status, &sinks, |s| {
                            s.phase = EnginePhase::Ready;
                            s.asset_root = Some(asset_root.display().to_string());
                            s.threads = threads;
                            s.active_backend = Some(active_backend);
                            s.backend_fallback_reason = fallback_reason;
                            s.last_error = None;
                            s.active_engine = engine;
                            s.active_voice = resolved_voice;
                            s.sample_rate = engine.sample_rate();
                        })
                    }
                    Err(err) => {
                        active = None;
                        update_status(&status, &sinks, |s| {
                            s.phase = EnginePhase::Error;
                            s.active_backend = None;
                            s.backend_fallback_reason = None;
                            s.last_error = Some(err.clone());
                        });
                        synth_busy.store(false, Ordering::Release);
                        let _ = reply.send(Err(err));
                        continue;
                    }
                };

                synth_busy.store(false, Ordering::Release);
                let _ = reply.send(Ok(final_status));
            }
            SynthCmd::SynthesizeToWav {
                text,
                cache_wav_path,
                trailing_pause_ms,
                reply,
            } => {
                update_status(&status, &sinks, |s| {
                    s.phase = EnginePhase::Synthesizing;
                    s.last_error = None;
                });

                let outcome = match active.as_mut() {
                    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
                    Some(ActiveBackend::VieNeu { session, g2p }) => run_synthesize_to_wav(
                        session,
                        g2p,
                        &text,
                        &cache_wav_path,
                        trailing_pause_ms,
                        &sinks,
                        &cancel_flag,
                    ),
                    Some(ActiveBackend::ViPocket {
                        session,
                        dict,
                        vocab,
                        speaker_id,
                        fixed_length_scale,
                        ..
                    }) => {
                        let mut scales = *vipocket_scales.lock().unwrap();
                        scales.length_scale = *fixed_length_scale;
                        run_vipocket_synthesize_to_wav(
                            session,
                            dict,
                            vocab,
                            scales,
                            *speaker_id,
                            &text,
                            &cache_wav_path,
                            trailing_pause_ms,
                            &sinks,
                            &cancel_flag,
                        )
                    }
                    None => Err("Engine is not initialized".to_string()),
                };

                synth_busy.store(false, Ordering::Release);

                let reply_val = match outcome {
                    Ok((metrics, wav_res)) => {
                        sinks.emit_metrics(&metrics);
                        update_status(&status, &sinks, |s| {
                            s.phase = EnginePhase::Ready;
                            s.last_error = None;
                        });
                        Ok(wav_res)
                    }
                    Err(err) => {
                        let err_metrics = StreamingMetricsEvent {
                            phase: "error".to_string(),
                            ttfa_ms: None,
                            frames: 0,
                            audio_duration_s: 0.0,
                            elapsed_s: 0.0,
                            rtf: None,
                            phonemes_preview: None,
                            error: Some(err.clone()),
                        };
                        sinks.emit_metrics(&err_metrics);
                        update_status(&status, &sinks, |s| {
                            s.phase = EnginePhase::Ready;
                            s.last_error = Some(err.clone());
                        });
                        Err(err)
                    }
                };

                let _ = reply.send(reply_val);
            }
        }
    }
}

fn vipocket_model_path_for_engine(
    engine: LocalTtsEngineKind,
    asset_root: &Path,
) -> Option<PathBuf> {
    match engine {
        LocalTtsEngineKind::ViPocketV1 => {
            Some(asset_root.join("models").join(vipocket_model_filename()))
        }
        LocalTtsEngineKind::ViPocketV2 => {
            Some(asset_root.join("models").join(vipocket_v2_model_filename()))
        }
        LocalTtsEngineKind::VieNeuV3Turbo => None,
    }
}

fn can_reuse_vipocket_session(
    active_engine: LocalTtsEngineKind,
    active_model_path: &Path,
    active_threads: i32,
    requested_engine: LocalTtsEngineKind,
    requested_model_path: &Path,
    requested_threads: i32,
) -> bool {
    active_engine == LocalTtsEngineKind::ViPocketV2
        && requested_engine == LocalTtsEngineKind::ViPocketV2
        && active_model_path == requested_model_path
        && active_threads == requested_threads
}

fn init_session_on_worker(
    asset_root: &Path,
    threads: i32,
    backend_pref: ComputeBackendPreference,
    engine: LocalTtsEngineKind,
    voice_id: &str,
    active: &mut Option<ActiveBackend>,
) -> Result<(String, Option<String>, String), String> {
    if let Some(requested_model_path) = vipocket_model_path_for_engine(engine, asset_root) {
        if let Some(ActiveBackend::ViPocket {
            speaker_id,
            fixed_length_scale,
            engine: active_engine,
            model_path: active_model_path,
            threads: active_threads,
            ..
        }) = active.as_mut()
        {
            if can_reuse_vipocket_session(
                *active_engine,
                active_model_path,
                *active_threads,
                engine,
                &requested_model_path,
                threads,
            ) {
                let (new_speaker_id, new_length_scale, normalized_voice) =
                    resolve_vipocket_voice(engine, voice_id)?;
                *speaker_id = new_speaker_id;
                *fixed_length_scale = new_length_scale;
                return Ok(("cpu".to_string(), None, normalized_voice.to_string()));
            }
        }
    }

    *active = None;

    match engine {
        LocalTtsEngineKind::ViPocketV1 | LocalTtsEngineKind::ViPocketV2 => {
            let (speaker_id, fixed_length_scale, normalized_voice) =
                resolve_vipocket_voice(engine, voice_id)?;
            let assets = check_assets_for_engine(asset_root, engine, normalized_voice);
            let engine_label = match engine {
                LocalTtsEngineKind::ViPocketV1 => "ViPocket-TTS v1",
                LocalTtsEngineKind::ViPocketV2 => "ViPocket-TTS v2",
                LocalTtsEngineKind::VieNeuV3Turbo => unreachable!(),
            };
            if !assets.all_ready {
                let missing: Vec<String> = assets
                    .items
                    .iter()
                    .filter(|i| !i.ok)
                    .map(|i| format!("{} ({})", i.label, i.detail))
                    .collect();
                return Err(format!(
                    "Missing or invalid {engine_label} assets: {}",
                    missing.join(", ")
                ));
            }
            let g2p_path = resolve_sea_g2p_path(asset_root)
                .ok_or_else(|| "Missing SEA-G2P dictionary (sea_g2p.bin)".to_string())?;
            let model_path = vipocket_model_path_for_engine(engine, asset_root)
                .ok_or_else(|| format!("Missing ViPocket model path for {engine:?}"))?;

            let dict = SeaDictionary::from_file(&g2p_path)
                .map_err(|e| format!("Failed to load SEA-G2P dictionary {}: {e}", g2p_path.display()))?;
            let vocab = VocabConfig::default_vipocket_v1()
                .map_err(|e| format!("Failed to load {engine_label} vocab: {e}"))?;
            let onnx_session = ViPocketOnnxSession::load(&model_path, threads)?;
            *active = Some(ActiveBackend::ViPocket {
                session: onnx_session,
                dict,
                vocab,
                speaker_id,
                fixed_length_scale,
                engine,
                model_path,
                threads,
            });
            return Ok(("cpu".to_string(), None, normalized_voice.to_string()));
        }
        LocalTtsEngineKind::VieNeuV3Turbo => init_vieneu_session_on_worker(
            asset_root,
            threads,
            backend_pref,
            active,
        ),
    }
}

#[cfg(not(any(target_os = "windows", target_os = "linux", target_os = "macos")))]
fn init_vieneu_session_on_worker(
    _asset_root: &Path,
    _threads: i32,
    _backend_pref: ComputeBackendPreference,
    _active: &mut Option<ActiveBackend>,
) -> Result<(String, Option<String>, String), String> {
    Err(
        "VieNeu-TTS v3 Turbo is supported on desktop only; mobile supports ViPocket-TTS v1 only."
            .to_string(),
    )
}

#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
fn init_vieneu_session_on_worker(
    asset_root: &Path,
    threads: i32,
    backend_pref: ComputeBackendPreference,
    active: &mut Option<ActiveBackend>,
) -> Result<(String, Option<String>, String), String> {

    let assets = check_assets(asset_root);
    if !assets.all_ready {
        let missing: Vec<String> = assets
            .items
            .iter()
            .filter(|i| !i.ok)
            .map(|i| format!("{} ({})", i.label, i.detail))
            .collect();
        return Err(format!("Missing or invalid assets: {}", missing.join(", ")));
    }

    let g2p_path = asset_root.join("g2p").join("sea_g2p.bin");
    let g2p_frontend = G2pFrontend::new(&g2p_path)?;

    let model_path = asset_root.join("models").join("vieneu-v3-turbo-q8_0.gguf");
    let ref_codes_path = asset_root
        .join("voices")
        .join("ngoc_huyen")
        .join("ref_codes.txt");
    let speaker_emb_path = asset_root
        .join("voices")
        .join("ngoc_huyen")
        .join("speaker.emb.txt");

    let c_model_path = ffi::c_string(
        model_path
            .to_str()
            .ok_or_else(|| "Invalid UTF-8 model path".to_string())?,
    )?;
    let c_family = ffi::c_string("vieneu_v3_turbo")?;
    let c_task = ffi::c_string("tts")?;
    let c_mode = ffi::c_string("streaming")?;

    unsafe {
        let mut registry: *mut ffi::audiocpp_registry = ptr::null_mut();
        let st = ffi::audiocpp_registry_create(ptr::null(), &mut registry);
        if st != ffi::AUDIOCPP_OK {
            return Err(ffi::last_error_string(st));
        }

        let model_cfg = ffi::audiocpp_model_config {
            family_hint: c_family.as_ptr(),
            config_id: ptr::null(),
            weight_id: ptr::null(),
            model_spec_override: ptr::null(),
        };
        let mut model: *mut ffi::audiocpp_model = ptr::null_mut();
        let st = ffi::audiocpp_model_load(
            registry,
            c_model_path.as_ptr(),
            &model_cfg,
            ptr::null(),
            &mut model,
        );
        if st != ffi::AUDIOCPP_OK {
            ffi::audiocpp_registry_free(registry);
            return Err(ffi::last_error_string(st));
        }

        let (chosen_backend, fallback_reason, session) =
            match create_session_for_preference(backend_pref, |backend_name| {
                configure_gpu_backend_env(backend_name);
                let session_opts = build_session_options(backend_name);
                let c_opts = create_audiocpp_options(&session_opts)?;

                let c_backend = ffi::c_string(backend_name)?;
                let backend_cfg = ffi::audiocpp_backend_config {
                    backend: c_backend.as_ptr(),
                    device: 0,
                    threads,
                };
                let mut candidate: *mut ffi::audiocpp_session = ptr::null_mut();
                let st = ffi::audiocpp_session_create(
                    model,
                    c_task.as_ptr(),
                    c_mode.as_ptr(),
                    &backend_cfg,
                    c_opts.cast_const(),
                    &mut candidate,
                );
                if !c_opts.is_null() {
                    ffi::audiocpp_options_free(c_opts);
                }
                if st != ffi::AUDIOCPP_OK {
                    return Err(ffi::last_error_string(st));
                }
                Ok(candidate)
            }) {
                Ok((chosen, reason, s)) => (chosen.to_string(), reason, s),
                Err(err) => {
                    ffi::audiocpp_model_free(model);
                    ffi::audiocpp_registry_free(registry);
                    return Err(err);
                }
            };

        *active = Some(ActiveBackend::VieNeu {
            session: LoadedSession {
                registry,
                model,
                session,
                ref_codes_path: ref_codes_path.display().to_string(),
                speaker_emb_path: speaker_emb_path.display().to_string(),
            },
            g2p: g2p_frontend,
        });
        return Ok((chosen_backend, fallback_reason, "ngoc_huyen".to_string()));
    }
}

fn run_vipocket_synthesize_to_wav(
    session: &mut ViPocketOnnxSession,
    dict: &SeaDictionary,
    vocab: &VocabConfig,
    scales: ViPocketScales,
    speaker_id: Option<i64>,
    raw_text: &str,
    cache_wav_path: &str,
    trailing_pause_ms: u32,
    sinks: &EventSinks,
    cancel_flag: &AtomicBool,
) -> Result<(StreamingMetricsEvent, Option<WavWriteResult>), String> {
    let router = embedded_vipocket_router()?;
    let (out, route) = phonemize_chunks_with_router(raw_text, dict, vocab, Some(router))
        .map_err(|e| format!("ViPocket phonemization failed: {e}"))?;
    if out.chunks.is_empty() {
        return Err("Input text produced empty ViPocket phonemes".to_string());
    }
    if sinks.router_telemetry_active() {
        if let Some(line) = vipocket_router_telemetry_line(
            raw_text,
            &out,
            route.as_ref(),
            router,
            dict,
            sinks.router_telemetry_include_phonemes(),
        ) {
            sinks.emit_router_telemetry(line);
        }
    }
    let phonemes_preview = out
        .chunks
        .iter()
        .map(|c| c.phonemes.as_str())
        .collect::<Vec<_>>()
        .join(" ");

    let start = Instant::now();
    let wav_res = session.synthesize_chunks_to_wav(
        &out.chunks,
        scales,
        speaker_id,
        Path::new(cache_wav_path),
        trailing_pause_ms,
        cancel_flag,
    )?;
    let elapsed_s = start.elapsed().as_secs_f64();

    let total_audio_s = wav_res
        .as_ref()
        .map(|w| (w.duration_ms as f64) / 1000.0)
        .unwrap_or(0.0);
    let speech_audio_s = (total_audio_s - (trailing_pause_ms as f64) / 1000.0).max(0.0);
    let rtf = if speech_audio_s > 0.0 {
        Some(elapsed_s / speech_audio_s)
    } else if total_audio_s > 0.0 {
        Some(elapsed_s / total_audio_s)
    } else {
        None
    };

    let event = StreamingMetricsEvent {
        phase: if cancel_flag.load(Ordering::Acquire) {
            "cancelled".to_string()
        } else {
            "completed".to_string()
        },
        ttfa_ms: Some(elapsed_s * 1000.0),
        frames: out.chunks.len() as u64,
        audio_duration_s: total_audio_s,
        elapsed_s,
        rtf,
        phonemes_preview: Some(phonemes_preview),
        error: None,
    };
    sinks.emit_metrics(&event);
    Ok((event, wav_res))
}

#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
struct StreamCallbackCtx<'a> {
    start: Instant,
    first_frame_ms: Option<f64>,
    frames: u64,
    total_samples_per_ch: u64,
    sample_rate: u32,
    phonemes_preview: String,
    sinks: &'a EventSinks,
    cancel_flag: &'a AtomicBool,
    cache_wav_path: Option<PathBuf>,
    wav_writer: Option<AtomicWavWriter>,
    io_error: Option<String>,
}

#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
unsafe extern "C" fn on_stream_event(event: *const ffi::audiocpp_event, user_data: *mut c_void) {
    if event.is_null() || user_data.is_null() {
        return;
    }
    let ctx = &mut *(user_data as *mut StreamCallbackCtx<'_>);
    if ctx.cancel_flag.load(Ordering::Acquire) {
        return;
    }

    let result_view = ffi::audiocpp_event_as_result(event);
    if result_view.is_null() {
        return;
    }

    let mut samples_ptr: *const f32 = ptr::null();
    let mut frames: usize = 0;
    let mut rate: c_int = 0;
    let mut channels: c_int = 0;
    let st = ffi::audiocpp_result_audio(
        result_view,
        &mut samples_ptr,
        &mut frames,
        &mut rate,
        &mut channels,
    );
    if st != ffi::AUDIOCPP_OK || samples_ptr.is_null() || frames == 0 || rate <= 0 || channels <= 0
    {
        return;
    }

    let total_floats = frames.saturating_mul(channels as usize);
    let slice = std::slice::from_raw_parts(samples_ptr, total_floats);
    if let Some(path) = ctx.cache_wav_path.take() {
        match AtomicWavWriter::create(&path, rate as u32) {
            Ok(writer) => ctx.wav_writer = Some(writer),
            Err(err) => {
                if ctx.io_error.is_none() {
                    ctx.io_error = Some(err);
                }
            }
        }
    }
    if let Some(writer) = ctx.wav_writer.as_mut() {
        if let Err(err) = writer.push_interleaved(slice, channels as u16) {
            if ctx.io_error.is_none() {
                ctx.io_error = Some(err);
            }
        }
    }

    let elapsed_s = ctx.start.elapsed().as_secs_f64();
    if ctx.first_frame_ms.is_none() {
        ctx.first_frame_ms = Some(elapsed_s * 1000.0);
    }
    ctx.frames += 1;
    ctx.sample_rate = rate as u32;
    ctx.total_samples_per_ch += frames as u64;

    let audio_duration_s = ctx.total_samples_per_ch as f64 / (ctx.sample_rate.max(1) as f64);
    let rtf = if audio_duration_s > 0.0 {
        Some(elapsed_s / audio_duration_s)
    } else {
        None
    };

    let metrics = StreamingMetricsEvent {
        phase: "synthesizing".to_string(),
        ttfa_ms: ctx.first_frame_ms,
        frames: ctx.frames,
        audio_duration_s,
        elapsed_s,
        rtf,
        phonemes_preview: if ctx.frames == 1 {
            Some(ctx.phonemes_preview.clone())
        } else {
            None
        },
        error: None,
    };
    ctx.sinks.emit_metrics(&metrics);
}

// Vietnamese SEA-G2P IPA strings expand to ~2x UTF-8 bytes over plain text, so
// raise text_chunk_size (byte-budgeted in audio.cpp) above 200 and use moderated
// sampling to eliminate mid-clause chunk splits and stochastic hesitation pauses.
#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
const DEFAULT_TEXT_CHUNK_SIZE: &str = "360";
#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
const DEFAULT_SAMPLING_TEMPERATURE: &str = "0.35";
#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
const DEFAULT_SAMPLING_TOP_K: &str = "10";

#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
fn build_tts_request_options<'a>(
    ref_codes_path: &'a str,
    speaker_emb_path: &'a str,
) -> [(&'static str, &'a str); 5] {
    [
        ("reference_codes_file", ref_codes_path),
        ("speaker_embedding_file", speaker_emb_path),
        ("text_chunk_size", DEFAULT_TEXT_CHUNK_SIZE),
        ("temperature", DEFAULT_SAMPLING_TEMPERATURE),
        ("top_k", DEFAULT_SAMPLING_TOP_K),
    ]
}

#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
unsafe fn apply_request_options(
    req: *mut ffi::audiocpp_request,
    options: &[(&str, &str)],
) -> Result<(), String> {
    for &(key, value) in options {
        let c_key = ffi::c_string(key)?;
        let c_val = ffi::c_string(value)?;
        let st = ffi::audiocpp_request_set_option(req, c_key.as_ptr(), c_val.as_ptr());
        if st != ffi::AUDIOCPP_OK {
            return Err(ffi::last_error_string(st));
        }
    }
    Ok(())
}

#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
fn run_synthesize_to_wav(
    loaded: &LoadedSession,
    g2p: &G2pFrontend,
    raw_text: &str,
    cache_wav_path: &str,
    trailing_pause_ms: u32,
    sinks: &EventSinks,
    cancel_flag: &AtomicBool,
) -> Result<(StreamingMetricsEvent, Option<WavWriteResult>), String> {
    let phonemes = g2p.phonemize(raw_text);
    if phonemes.is_empty() {
        return Err("Input text produced empty phonemes".to_string());
    }

    let c_phonemes = ffi::c_string(&phonemes)?;
    let options = build_tts_request_options(&loaded.ref_codes_path, &loaded.speaker_emb_path);

    let mut ctx = StreamCallbackCtx {
        start: Instant::now(),
        first_frame_ms: None,
        frames: 0,
        total_samples_per_ch: 0,
        sample_rate: 48_000,
        phonemes_preview: phonemes,
        sinks,
        cancel_flag,
        cache_wav_path: Some(PathBuf::from(cache_wav_path)),
        wav_writer: None,
        io_error: None,
    };

    unsafe {
        let req = ffi::audiocpp_request_create();
        if req.is_null() {
            return Err("Failed to allocate audiocpp_request".to_string());
        }

        let setup_res = (|| -> Result<(), String> {
            let st = ffi::audiocpp_request_set_text(req, c_phonemes.as_ptr(), ptr::null());
            if st != ffi::AUDIOCPP_OK {
                return Err(ffi::last_error_string(st));
            }
            apply_request_options(req, &options)
        })();

        if let Err(err) = setup_res {
            ffi::audiocpp_request_free(req);
            return Err(err);
        }

        let st = ffi::audiocpp_stream_set_event_callback(
            loaded.session,
            Some(on_stream_event),
            (&mut ctx as *mut StreamCallbackCtx<'_>).cast::<c_void>(),
        );
        if st != ffi::AUDIOCPP_OK {
            ffi::audiocpp_request_free(req);
            return Err(ffi::last_error_string(st));
        }

        let start_status = ffi::audiocpp_stream_start(loaded.session, req);
        let _ = ffi::audiocpp_stream_set_event_callback(loaded.session, None, ptr::null_mut());

        let mut final_result: *mut ffi::audiocpp_result = ptr::null_mut();
        if start_status == ffi::AUDIOCPP_OK {
            let finish_status = ffi::audiocpp_stream_finish(loaded.session, &mut final_result);
            if !final_result.is_null() {
                ffi::audiocpp_result_free(final_result);
            }
            if finish_status != ffi::AUDIOCPP_OK {
                ffi::audiocpp_request_free(req);
                return Err(ffi::last_error_string(finish_status));
            }
        } else {
            let _ = ffi::audiocpp_stream_reset(loaded.session);
            ffi::audiocpp_request_free(req);
            return Err(ffi::last_error_string(start_status));
        }

        ffi::audiocpp_request_free(req);
    }

    let wav_result = if !cancel_flag.load(Ordering::Acquire) {
        if let Some(err) = ctx.io_error.take() {
            drop(ctx.wav_writer.take());
            return Err(err);
        }
        if let Some(mut writer) = ctx.wav_writer.take() {
            if writer.total_frames() > 0 {
                if trailing_pause_ms > 0 {
                    writer.push_silence_ms(trailing_pause_ms)?;
                }
                Some(writer.finalize()?)
            } else {
                drop(writer);
                None
            }
        } else {
            None
        }
    } else {
        drop(ctx.wav_writer.take());
        None
    };

    let elapsed_s = ctx.start.elapsed().as_secs_f64();
    let audio_duration_s = ctx.total_samples_per_ch as f64 / (ctx.sample_rate.max(1) as f64);
    let rtf = if audio_duration_s > 0.0 {
        Some(elapsed_s / audio_duration_s)
    } else {
        None
    };

    Ok((
        StreamingMetricsEvent {
            phase: if cancel_flag.load(Ordering::Acquire) {
                "cancelled".to_string()
            } else {
                "completed".to_string()
            },
            ttfa_ms: ctx.first_frame_ms,
            frames: ctx.frames,
            audio_duration_s,
            elapsed_s,
            rtf,
            phonemes_preview: Some(ctx.phonemes_preview),
            error: None,
        },
        wav_result,
    ))
}

/// Routes `vieneu_v3_turbo`'s tiny per-frame Code Predictor graphs onto CPU when
/// running a GPU session (`"vulkan"` / `"metal"`), eliminating host-device transfers
/// and small-graph dispatch overhead while keeping heavy prefill/decode on GPU.
#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
fn build_session_options(backend_name: &str) -> Vec<(&'static str, &'static str)> {
    if backend_name != "cpu" {
        vec![("vieneu_v3_turbo.code_predictor_backend", "cpu")]
    } else {
        Vec::new()
    }
}

/// Allocates and populates an `audiocpp_options` handle from key-value pairs.
/// Returns `Ok(ptr::null_mut())` when `options` is empty.
#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
unsafe fn create_audiocpp_options(
    options: &[(&str, &str)],
) -> Result<*mut ffi::audiocpp_options, String> {
    if options.is_empty() {
        return Ok(ptr::null_mut());
    }
    let handle = ffi::audiocpp_options_create();
    if handle.is_null() {
        return Err("Failed to allocate audiocpp_options".to_string());
    }
    for &(key, value) in options {
        let (Ok(c_key), Ok(c_val)) = (ffi::c_string(key), ffi::c_string(value)) else {
            ffi::audiocpp_options_free(handle);
            return Err(format!("Invalid UTF-8/NUL in session option '{key}'"));
        };
        let st = ffi::audiocpp_options_set(handle, c_key.as_ptr(), c_val.as_ptr());
        if st != ffi::AUDIOCPP_OK {
            let err = ffi::last_error_string(st);
            ffi::audiocpp_options_free(handle);
            return Err(err);
        }
    }
    Ok(handle)
}

/// Applies runtime Vulkan env defaults before creating a Vulkan session:
/// - `audio.cpp` (>= PR #1616) natively selects cached/coherent UMA memory and
///   routes large uncached APU readbacks via cached staging, so we must NOT set
///   `GGML_VK_PREFER_HOST_MEMORY=1` (which would force discrete GPUs into host RAM).
/// - `GGML_VK_DISABLE_MMVQ=1` (Android only): avoids slower M=1 MMVQ shaders
///   on ARM Mali (`subgroup_size=16`) while keeping Intel Arc MMVQ enabled.
#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
fn configure_gpu_backend_env(backend_name: &str) {
    if backend_name != "vulkan" {
        return;
    }
}

#[cfg(target_os = "macos")]
const PREFERRED_GPU_BACKEND: &str = "metal";
#[cfg(any(target_os = "windows", target_os = "linux"))]
const PREFERRED_GPU_BACKEND: &str = "vulkan";

/// Creates a session honoring `ComputeBackendPreference`:
/// - `Cpu` directly initializes `"cpu"` without probing GPU.
/// - `Gpu` attempts the platform GPU backend (`"vulkan"` or `"metal"`) first
///   and falls back to `"cpu"` with the GPU error reason if GPU init fails.
#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
fn create_session_for_preference<T, F>(
    pref: ComputeBackendPreference,
    mut try_backend: F,
) -> Result<(&'static str, Option<String>, T), String>
where
    F: FnMut(&str) -> Result<T, String>,
{
    match pref {
        ComputeBackendPreference::Cpu => try_backend("cpu")
            .map(|s| ("cpu", None, s))
            .map_err(|cpu_err| format!("CPU backend failed: {cpu_err}")),
        ComputeBackendPreference::Gpu => match try_backend(PREFERRED_GPU_BACKEND) {
            Ok(session) => Ok((PREFERRED_GPU_BACKEND, None, session)),
            Err(gpu_err) => try_backend("cpu")
                .map(|s| ("cpu", Some(gpu_err.clone()), s))
                .map_err(|cpu_err| {
                    format!(
                        "GPU ('{PREFERRED_GPU_BACKEND}') failed: {gpu_err}; CPU fallback failed: {cpu_err}"
                    )
                }),
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn compute_backend_preference_defaults_to_cpu() {
        assert_eq!(
            ComputeBackendPreference::default(),
            ComputeBackendPreference::Cpu
        );
    }

    #[test]
    fn vipocket_model_filename_matches_platform_policy() {
        assert_eq!(vipocket_model_filename_for_os("windows"), VIPOCKET_FP32_MODEL_FILE);
        assert_eq!(vipocket_model_filename_for_os("linux"), VIPOCKET_FP32_MODEL_FILE);
        assert_eq!(vipocket_model_filename_for_os("macos"), VIPOCKET_FP32_MODEL_FILE);
        assert_eq!(vipocket_model_filename_for_os("android"), VIPOCKET_FP16_MODEL_FILE);
        assert_eq!(vipocket_model_filename_for_os("ios"), VIPOCKET_FP16_MODEL_FILE);

        #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
        assert_eq!(vipocket_model_filename(), VIPOCKET_FP32_MODEL_FILE);
        #[cfg(not(any(target_os = "windows", target_os = "linux", target_os = "macos")))]
        assert_eq!(vipocket_model_filename(), VIPOCKET_FP16_MODEL_FILE);
    }

    #[test]
    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
    fn create_session_for_preference_honors_cpu_and_gpu_fallback() {
        let mut cpu_calls = Vec::new();
        let (chosen, reason, val) =
            create_session_for_preference(ComputeBackendPreference::Cpu, |b| {
                cpu_calls.push(b.to_string());
                Ok::<_, String>(99)
            })
            .unwrap();
        assert_eq!(chosen, "cpu");
        assert_eq!(reason, None);
        assert_eq!(val, 99);
        assert_eq!(cpu_calls, vec!["cpu"]);

        let mut gpu_calls = Vec::new();
        let (chosen, reason, val) =
            create_session_for_preference(ComputeBackendPreference::Gpu, |b| {
                gpu_calls.push(b.to_string());
                Ok::<_, String>(42)
            })
            .unwrap();
        assert_eq!(chosen, PREFERRED_GPU_BACKEND);
        assert_eq!(reason, None);
        assert_eq!(val, 42);
        assert_eq!(gpu_calls, vec![PREFERRED_GPU_BACKEND]);

        let mut fallback_calls = Vec::new();
        let (chosen, reason, val) =
            create_session_for_preference(ComputeBackendPreference::Gpu, |b| {
                fallback_calls.push(b.to_string());
                if b == PREFERRED_GPU_BACKEND {
                    Err("no gpu device".to_string())
                } else {
                    Ok(7)
                }
            })
            .unwrap();
        assert_eq!(chosen, "cpu");
        assert_eq!(reason.as_deref(), Some("no gpu device"));
        assert_eq!(val, 7);
        assert_eq!(fallback_calls, vec![PREFERRED_GPU_BACKEND, "cpu"]);
    }

    #[test]
    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
    fn session_options_route_code_predictor_to_cpu_on_gpu_backends() {
        assert!(build_session_options("cpu").is_empty());
        assert_eq!(
            build_session_options("vulkan"),
            vec![("vieneu_v3_turbo.code_predictor_backend", "cpu")]
        );
        assert_eq!(
            build_session_options("metal"),
            vec![("vieneu_v3_turbo.code_predictor_backend", "cpu")]
        );
    }

    #[test]
    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
    fn default_tts_request_options_mitigate_chunking_and_pauses() {
        let opts = build_tts_request_options("ref.txt", "emb.txt");
        assert_eq!(
            opts,
            [
                ("reference_codes_file", "ref.txt"),
                ("speaker_embedding_file", "emb.txt"),
                ("text_chunk_size", "360"),
                ("temperature", "0.35"),
                ("top_k", "10"),
            ]
        );
    }

    #[test]
    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
    fn configure_gpu_backend_env_does_not_force_prefer_host_memory() {
        let prev = std::env::var_os("GGML_VK_PREFER_HOST_MEMORY");
        std::env::remove_var("GGML_VK_PREFER_HOST_MEMORY");
        configure_gpu_backend_env("vulkan");
        assert!(std::env::var_os("GGML_VK_PREFER_HOST_MEMORY").is_none());
        if let Some(val) = prev {
            std::env::set_var("GGML_VK_PREFER_HOST_MEMORY", val);
        }
    }

    #[test]
    fn cancel_synthesis_trips_cancel_flag_and_rejects_when_busy_or_uninitialized() {
        let mgr = EngineManager::new();
        assert_eq!(mgr.get_status().phase, EnginePhase::Uninitialized);

        // Uninitialized engine rejects synthesis cleanly.
        let err = mgr
            .synthesize_to_wav("Xin chào.".to_string(), "out.wav".to_string(), 0)
            .unwrap_err();
        assert!(err.contains("not ready"));

        // Empty text rejects before checking phase.
        let empty_err = mgr
            .synthesize_to_wav("   ".to_string(), "out.wav".to_string(), 0)
            .unwrap_err();
        assert!(empty_err.contains("empty"));

        // cancel_synthesis sets cancel_flag and transitions Synthesizing -> Stopping.
        mgr.cancel_flag.store(false, Ordering::Release);
        {
            let mut guard = mgr.status.lock().unwrap();
            guard.phase = EnginePhase::Synthesizing;
        }
        mgr.cancel_synthesis().unwrap();
        assert!(mgr.cancel_flag.load(Ordering::Acquire));
        assert_eq!(mgr.get_status().phase, EnginePhase::Stopping);
    }

    #[test]
    fn vipocket_v2_model_filename_selection_matches_platform() {
        assert_eq!(vipocket_v2_model_filename_for_os("windows"), VIPOCKET_V2_FP32_MODEL_FILE);
        assert_eq!(vipocket_v2_model_filename_for_os("linux"), VIPOCKET_V2_FP32_MODEL_FILE);
        assert_eq!(vipocket_v2_model_filename_for_os("macos"), VIPOCKET_V2_FP32_MODEL_FILE);
        assert_eq!(vipocket_v2_model_filename_for_os("android"), VIPOCKET_V2_FP16_MODEL_FILE);
        assert_eq!(vipocket_v2_model_filename_for_os("ios"), VIPOCKET_V2_FP16_MODEL_FILE);
        assert_eq!(LocalTtsEngineKind::ViPocketV2.sample_rate(), 24_000);
    }

    #[test]
    fn resolve_vipocket_voice_maps_sid_and_locked_length_scale() {
        assert_eq!(
            resolve_vipocket_voice(LocalTtsEngineKind::ViPocketV1, "anything").unwrap(),
            (None, 1.0, "vipocket_v1")
        );
        assert_eq!(
            resolve_vipocket_voice(LocalTtsEngineKind::ViPocketV2, "ngoc_huyen").unwrap(),
            (Some(0), 1.0, "ngoc_huyen")
        );
        assert_eq!(
            resolve_vipocket_voice(LocalTtsEngineKind::ViPocketV2, "thien_tam_duc").unwrap(),
            (Some(1), 0.85, "thien_tam_duc")
        );
        assert!(resolve_vipocket_voice(LocalTtsEngineKind::ViPocketV2, "unknown_voice").is_err());
    }

    #[test]
    fn check_assets_supports_vipocket_v1_and_v2_coexistence() {
        let dir = std::env::temp_dir().join(format!(
            "onas_vipocket_v2_assets_{}",
            std::process::id()
        ));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(dir.join("models")).unwrap();
        std::fs::create_dir_all(dir.join("g2p")).unwrap();
        std::fs::write(dir.join("g2p").join("sea_g2p.bin"), b"dict").unwrap();

        let v1_path = dir.join("models").join(vipocket_model_filename());
        let v2_path = dir.join("models").join(vipocket_v2_model_filename());
        std::fs::write(&v1_path, b"v1").unwrap();

        assert!(check_assets_for_engine(&dir, LocalTtsEngineKind::ViPocketV1, "vipocket_v1").all_ready);
        assert!(!check_assets_for_engine(&dir, LocalTtsEngineKind::ViPocketV2, "ngoc_huyen").all_ready);

        std::fs::write(&v2_path, b"v2").unwrap();
        assert!(check_assets_for_engine(&dir, LocalTtsEngineKind::ViPocketV1, "vipocket_v1").all_ready);
        assert!(check_assets_for_engine(&dir, LocalTtsEngineKind::ViPocketV2, "ngoc_huyen").all_ready);

        std::fs::remove_file(&v1_path).unwrap();
        assert!(!check_assets_for_engine(&dir, LocalTtsEngineKind::ViPocketV1, "vipocket_v1").all_ready);
        assert!(check_assets_for_engine(&dir, LocalTtsEngineKind::ViPocketV2, "thien_tam_duc").all_ready);

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn router_telemetry_sinks_gate_emission_on_enabled_and_callback() {
        let sinks = EventSinks::default();
        assert!(!sinks.router_telemetry_active());

        // Enabled without a registered callback: inactive, and emit is a no-op.
        sinks.set_router_telemetry_enabled(true, false);
        assert!(!sinks.router_telemetry_active());
        sinks.emit_router_telemetry("ignored".to_string());

        let seen = Arc::new(Mutex::new(Vec::<String>::new()));
        let capture = Arc::clone(&seen);
        sinks.set_router_telemetry_callback(Arc::new(move |line| {
            capture.lock().unwrap().push(line);
        }));
        assert!(sinks.router_telemetry_active());
        assert!(!sinks.router_telemetry_include_phonemes());
        sinks.emit_router_telemetry("line-1".to_string());
        assert_eq!(seen.lock().unwrap().as_slice(), &["line-1".to_string()]);

        // Disabled with callback registered: no emission.
        sinks.set_router_telemetry_enabled(false, false);
        assert!(!sinks.router_telemetry_active());
        sinks.emit_router_telemetry("line-2".to_string());
        assert_eq!(seen.lock().unwrap().len(), 1);

        // Re-enabled with phonemes flag: emits again.
        sinks.set_router_telemetry_enabled(true, true);
        assert!(sinks.router_telemetry_include_phonemes());
        sinks.emit_router_telemetry("line-3".to_string());
        assert_eq!(seen.lock().unwrap().len(), 2);
        assert_eq!(seen.lock().unwrap()[1], "line-3");
    }

    #[test]
    fn vipocket_router_telemetry_line_matches_canonical_trace_contract() {
        let router = embedded_vipocket_router().expect("embedded router loads");
        let dict = empty_sea_dictionary();
        let vocab = VocabConfig::default_vipocket_v1().expect("default vocab");

        let routed_text = "Dùng ONNX, YAML, Vocos và ViPocket trên máy tính.";
        let (routed_out, routed_route) =
            phonemize_chunks_with_router(routed_text, &dict, &vocab, Some(router))
                .expect("routed phonemization");
        let line = vipocket_router_telemetry_line(
            routed_text,
            &routed_out,
            routed_route.as_ref(),
            router,
            &dict,
            false,
        )
        .expect("routed utterance must produce a trace line");
        assert!(!line.contains('\n'), "JSONL line must be single-line");
        let value: serde_json::Value = serde_json::from_str(&line).expect("valid JSON");
        assert_eq!(value["v"], 1);
        assert_eq!(value["kind"], "trace");
        assert!(value.get("ts").is_none(), "producer must omit ts");
        assert_eq!(value["text"], routed_text);
        assert!(
            value["decisions"]
                .as_array()
                .is_some_and(|decisions| !decisions.is_empty()),
            "routed trace must include decisions"
        );
        assert!(
            value["router_sha"]
                .as_str()
                .is_some_and(|sha| sha.len() == 8),
            "router_sha must be 8 hex chars"
        );
        assert!(
            value["frontend_rev"]
                .as_str()
                .is_some_and(|rev| rev.starts_with("vipocket-frontend-")),
            "frontend_rev must identify the frontend revision"
        );

        let fast_text = "Bác sĩ bảo mẫu mã này khá bền.";
        let (fast_out, fast_route) =
            phonemize_chunks_with_router(fast_text, &dict, &vocab, Some(router))
                .expect("fast-path phonemization");
        assert!(
            vipocket_router_telemetry_line(
                fast_text,
                &fast_out,
                fast_route.as_ref(),
                router,
                &dict,
                false,
            )
            .is_none(),
            "fast-path utterance must not produce a trace record"
        );
    }

    #[test]
    fn embedded_vipocket_router_loads_and_handles_fast_path_and_overrides() {
        let router = embedded_vipocket_router().expect("embedded router loads");
        assert_eq!(router.file_sha256.len(), 64);

        let fast = router.route_sentence("Bác sĩ bảo mẫu mã này khá bền.", None);
        assert_eq!(fast.num_candidates, 0);
        assert!(fast.is_fast_path());

        let override_route =
            router.route_sentence("Dùng ONNX, YAML, Vocos và ViPocket trên máy tính.", None);
        assert!(!override_route.is_fast_path());
        assert!(override_route.num_candidates > 0);

        let dict = empty_sea_dictionary();
        let vocab = VocabConfig::default_vipocket_v1().expect("default vocab");
        let (fast_out, fast_route) = phonemize_chunks_with_router(
            "Bác sĩ bảo mẫu mã này khá bền.",
            &dict,
            &vocab,
            Some(router),
        )
        .expect("fast-path phonemization");
        assert!(fast_route.expect("route result").is_fast_path());
        assert!(!fast_out.chunks.is_empty());

        let (override_out, _) = phonemize_chunks_with_router(
            "Dùng ONNX, YAML, Vocos và ViPocket trên máy tính.",
            &dict,
            &vocab,
            Some(router),
        )
        .expect("override phonemization");
        let phonemes = override_out
            .chunks
            .iter()
            .map(|c| c.phonemes.as_str())
            .collect::<Vec<_>>()
            .join(" ");
        assert!(
            phonemes.contains("ˈɑːnɪks"),
            "ONNX override missing in {phonemes}"
        );
        assert!(
            phonemes.contains("jˈæməl"),
            "YAML override missing in {phonemes}"
        );
        assert!(
            phonemes.contains("vˈoʊkoʊs"),
            "Vocos override missing in {phonemes}"
        );
        assert!(
            phonemes.contains("vˌiːpˈɑːkɪt"),
            "ViPocket override missing in {phonemes}"
        );
    }

    #[test]
    fn vipocket_session_reuse_predicate_and_speaker_mapping_cover_voice_switches() {
        let root = Path::new("assets");
        let v2_model =
            vipocket_model_path_for_engine(LocalTtsEngineKind::ViPocketV2, root).unwrap();
        let v1_model =
            vipocket_model_path_for_engine(LocalTtsEngineKind::ViPocketV1, root).unwrap();
        assert_ne!(v2_model, v1_model);
        assert_eq!(
            vipocket_model_path_for_engine(LocalTtsEngineKind::VieNeuV3Turbo, root),
            None
        );

        assert!(can_reuse_vipocket_session(
            LocalTtsEngineKind::ViPocketV2,
            &v2_model,
            4,
            LocalTtsEngineKind::ViPocketV2,
            &v2_model,
            4,
        ));
        assert!(!can_reuse_vipocket_session(
            LocalTtsEngineKind::ViPocketV2,
            &v2_model,
            4,
            LocalTtsEngineKind::ViPocketV2,
            &v2_model,
            8,
        ));
        assert!(!can_reuse_vipocket_session(
            LocalTtsEngineKind::ViPocketV2,
            &v2_model,
            4,
            LocalTtsEngineKind::ViPocketV2,
            Path::new("other/models/vipocket_tts_v2_fp32.onnx"),
            4,
        ));
        assert!(!can_reuse_vipocket_session(
            LocalTtsEngineKind::ViPocketV1,
            &v1_model,
            4,
            LocalTtsEngineKind::ViPocketV1,
            &v1_model,
            4,
        ));
        assert!(!can_reuse_vipocket_session(
            LocalTtsEngineKind::ViPocketV2,
            &v2_model,
            4,
            LocalTtsEngineKind::ViPocketV1,
            &v1_model,
            4,
        ));

        let (sid, ls, voice) =
            resolve_vipocket_voice(LocalTtsEngineKind::ViPocketV2, "ngoc_huyen").unwrap();
        assert_eq!((sid, ls, voice), (Some(0), 1.0, "ngoc_huyen"));
        let (sid, ls, voice) =
            resolve_vipocket_voice(LocalTtsEngineKind::ViPocketV2, "thien_tam_duc").unwrap();
        assert_eq!((sid, ls, voice), (Some(1), 0.85, "thien_tam_duc"));
    }

    fn empty_sea_dictionary() -> SeaDictionary {
        let mut bytes = vec![0u8; 48];
        bytes[0..4].copy_from_slice(b"SEAP");
        bytes[4..8].copy_from_slice(&2u32.to_le_bytes());
        SeaDictionary::from_bytes(bytes).expect("minimal SEAP v2 dictionary")
    }

    #[test]
    #[ignore = "requires downloaded models/vipocket_tts_v1_fp16.onnx, g2p/sea_g2p.bin, and onnxruntime.dll"]
    fn vipocket_v1_real_model_smoke_test() {
        let asset_root = default_asset_root();
        let mgr = EngineManager::new();
        let status = mgr
            .init_engine_with_options(
                asset_root,
                4,
                ComputeBackendPreference::Cpu,
                LocalTtsEngineKind::ViPocketV1,
                "vipocket_v1".to_string(),
            )
            .expect("init ViPocketV1 engine");
        assert_eq!(status.phase, EnginePhase::Ready);
        assert_eq!(status.sample_rate, 24_000);
        assert_eq!(status.active_engine, LocalTtsEngineKind::ViPocketV1);

        let text = "Hôm nay trời Hà Nội mát mẻ, bạn cần kiểm tra lại API key trong phần settings.".to_string();
        let out_wav = std::env::temp_dir().join("onas_vipocket_smoke.wav");
        let res = mgr
            .synthesize_to_wav(text, out_wav.display().to_string(), 150)
            .expect("synthesize ViPocketV1")
            .expect("non-empty wav");
        assert!(res.duration_ms > 500);
        assert!(res.size_bytes > 4096);
        let _ = std::fs::remove_file(out_wav);
    }

    fn read_wav_mono_i16(path: &Path) -> Vec<i16> {
        let bytes = fs::read(path).expect("read wav");
        let mut pos = 12usize;
        while pos + 8 <= bytes.len() {
            let id = &bytes[pos..pos + 4];
            let size = u32::from_le_bytes([
                bytes[pos + 4],
                bytes[pos + 5],
                bytes[pos + 6],
                bytes[pos + 7],
            ]) as usize;
            let data_start = pos + 8;
            if id == b"data" {
                let end = (data_start + size).min(bytes.len());
                return bytes[data_start..end]
                    .chunks_exact(2)
                    .map(|c| i16::from_le_bytes([c[0], c[1]]))
                    .collect();
            }
            pos = data_start + size + (size % 2);
        }
        panic!("WAV data chunk not found in {}", path.display());
    }

    fn estimate_f0_hz(samples: &[i16], sample_rate: f32) -> f32 {
        if samples.is_empty() {
            return 0.0;
        }
        let signal: Vec<f32> = samples.iter().map(|&s| s as f32 / 32768.0).collect();
        let win = ((sample_rate * 0.04) as usize).min(signal.len());
        if win < 512 {
            return 0.0;
        }
        let hop = (win / 2).max(1);
        let min_start = (sample_rate * 0.05) as usize;
        let max_start = ((sample_rate * 2.0) as usize).min(signal.len().saturating_sub(win));
        let mut windows: Vec<(f32, usize)> = Vec::new();
        let mut s = min_start;
        while s <= max_start {
            let energy: f32 = signal[s..s + win].iter().map(|v| v * v).sum();
            if energy > 0.0 {
                windows.push((energy, s));
            }
            s += hop;
        }
        let max_energy = windows.iter().map(|w| w.0).fold(0.0f32, f32::max);
        if max_energy <= 1e-7 {
            return 0.0;
        }
        let energy_threshold = max_energy * 0.25;
        let min_lag = (sample_rate / 400.0).max(1.0) as usize;
        let max_lag = ((sample_rate / 70.0) as usize).min(win / 2);
        if max_lag <= min_lag {
            return 0.0;
        }
        let mut f0s: Vec<f32> = Vec::new();
        for &(energy, start) in &windows {
            if energy < energy_threshold {
                continue;
            }
            let frame = &signal[start..start + win];
            let mut corrs = vec![0.0f32; max_lag + 1];
            for lag in min_lag..=max_lag {
                let n = win - lag;
                let mut num = 0.0f32;
                let mut da = 0.0f32;
                let mut db = 0.0f32;
                for i in 0..n {
                    let a = frame[i];
                    let b = frame[i + lag];
                    num += a * b;
                    da += a * a;
                    db += b * b;
                }
                corrs[lag] = num / (da.sqrt() * db.sqrt()).max(1e-9);
            }
            let max_corr = corrs[min_lag..=max_lag]
                .iter()
                .cloned()
                .fold(f32::MIN, f32::max);
            if max_corr <= 0.2 {
                continue;
            }
            let threshold = max_corr * 0.85;
            for lag in min_lag..=max_lag {
                let prev = if lag > min_lag {
                    corrs[lag - 1]
                } else {
                    f32::MIN
                };
                let next = if lag < max_lag {
                    corrs[lag + 1]
                } else {
                    f32::MIN
                };
                if corrs[lag] >= threshold && corrs[lag] >= prev && corrs[lag] >= next {
                    let f0 = sample_rate / lag as f32;
                    if (70.0..=400.0).contains(&f0) {
                        f0s.push(f0);
                    }
                    break;
                }
            }
        }
        if f0s.is_empty() {
            return 0.0;
        }
        f0s.sort_by(|a, b| a.partial_cmp(b).unwrap());
        f0s[f0s.len() / 2]
    }

    #[test]
    #[ignore = "requires vipocket_tts_v1_fp32.onnx, vipocket_tts_v2_fp32.onnx, g2p/sea_g2p.bin, and onnxruntime.dll"]
    fn vipocket_real_model_voice_switching_and_router_smoke_test() {
        let asset_root = std::env::var_os("ONAS_VIPOCKET_VERIFY_ROOT")
            .map(PathBuf::from)
            .unwrap_or_else(default_asset_root);
        let temp_dir = std::env::temp_dir()
            .join(format!("onas_vipocket_verify_{}", std::process::id()));
        let _ = fs::remove_dir_all(&temp_dir);
        fs::create_dir_all(&temp_dir).expect("create verify temp dir");

        let text = "Xin chào mọi người, hôm nay trời Hà Nội mát mẻ và tỉ lệ đạt 68,5% kế hoạch năm 2026.";
        let dict_path = resolve_sea_g2p_path(&asset_root).expect("sea_g2p.bin present");
        let dict = SeaDictionary::from_file(&dict_path).expect("load sea_g2p.bin");
        let vocab = VocabConfig::default_vipocket_v1().expect("default vocab");
        let router = embedded_vipocket_router().expect("embedded VPRT v1 router");
        let (_router_out, route) =
            phonemize_chunks_with_router(text, &dict, &vocab, Some(router))
                .expect("router-guided phonemization");
        let route = route.expect("route result");
        assert!(!route.is_fast_path(), "expected non-fast-path route for candidate text");
        assert!(route.num_candidates > 0, "expected router candidates");

        let mgr = EngineManager::new();
        let latest_metrics: Arc<Mutex<Option<StreamingMetricsEvent>>> =
            Arc::new(Mutex::new(None));
        let capture = Arc::clone(&latest_metrics);
        mgr.set_metrics_callback(Arc::new(move |event| {
            if event.phase == "completed" {
                *capture.lock().unwrap() = Some(event);
            }
        }));

        let v1_wav = temp_dir.join("v1.wav");
        let v1_status = mgr
            .init_engine_with_options(
                asset_root.clone(),
                4,
                ComputeBackendPreference::Cpu,
                LocalTtsEngineKind::ViPocketV1,
                "vipocket_v1".to_string(),
            )
            .expect("init ViPocketV1");
        assert_eq!(v1_status.phase, EnginePhase::Ready);
        assert_eq!(v1_status.active_engine, LocalTtsEngineKind::ViPocketV1);
        assert_eq!(v1_status.active_voice, "vipocket_v1");
        let v1_res = mgr
            .synthesize_to_wav(
                text.to_string(),
                v1_wav.display().to_string(),
                0,
            )
            .expect("synthesize ViPocketV1")
            .expect("non-empty ViPocketV1 wav");
        assert!(v1_res.duration_ms > 500);

        let v2_load_start = Instant::now();
        let ngoc_status = mgr
            .init_engine_with_options(
                asset_root.clone(),
                4,
                ComputeBackendPreference::Cpu,
                LocalTtsEngineKind::ViPocketV2,
                "ngoc_huyen".to_string(),
            )
            .expect("init ViPocketV2 ngoc_huyen");
        let v2_load_ms = v2_load_start.elapsed().as_secs_f64() * 1000.0;
        assert_eq!(ngoc_status.phase, EnginePhase::Ready);
        assert_eq!(ngoc_status.active_engine, LocalTtsEngineKind::ViPocketV2);
        assert_eq!(ngoc_status.active_voice, "ngoc_huyen");
        assert_eq!(ngoc_status.sample_rate, 24_000);
        let ngoc_wav = temp_dir.join("v2_ngoc_huyen.wav");
        let ngoc_res = mgr
            .synthesize_to_wav(
                text.to_string(),
                ngoc_wav.display().to_string(),
                0,
            )
            .expect("synthesize ViPocketV2 ngoc_huyen")
            .expect("non-empty ngoc_huyen wav");
        assert!(ngoc_res.duration_ms > 500);
        let ngoc_phonemes = latest_metrics
            .lock()
            .unwrap()
            .as_ref()
            .and_then(|e| e.phonemes_preview.clone())
            .expect("router phonemes preview");
        assert!(!ngoc_phonemes.is_empty());

        let reuse_start = Instant::now();
        let thien_status = mgr
            .init_engine_with_options(
                asset_root.clone(),
                4,
                ComputeBackendPreference::Cpu,
                LocalTtsEngineKind::ViPocketV2,
                "thien_tam_duc".to_string(),
            )
            .expect("init ViPocketV2 thien_tam_duc");
        let thien_switch_ms = reuse_start.elapsed().as_secs_f64() * 1000.0;
        assert_eq!(thien_status.phase, EnginePhase::Ready);
        assert_eq!(thien_status.active_engine, LocalTtsEngineKind::ViPocketV2);
        assert_eq!(thien_status.active_voice, "thien_tam_duc");
        let thien_wav = temp_dir.join("v2_thien_tam_duc.wav");
        let thien_res = mgr
            .synthesize_to_wav(
                text.to_string(),
                thien_wav.display().to_string(),
                0,
            )
            .expect("synthesize ViPocketV2 thien_tam_duc")
            .expect("non-empty thien_tam_duc wav");
        assert!(thien_res.duration_ms > 500);

        let back_start = Instant::now();
        let back_status = mgr
            .init_engine_with_options(
                asset_root,
                4,
                ComputeBackendPreference::Cpu,
                LocalTtsEngineKind::ViPocketV2,
                "ngoc_huyen".to_string(),
            )
            .expect("init ViPocketV2 ngoc_huyen back");
        let back_switch_ms = back_start.elapsed().as_secs_f64() * 1000.0;
        assert_eq!(back_status.active_voice, "ngoc_huyen");

        let v1_f0 = estimate_f0_hz(&read_wav_mono_i16(&v1_wav), 24_000.0);
        let ngoc_f0 = estimate_f0_hz(&read_wav_mono_i16(&ngoc_wav), 24_000.0);
        let thien_f0 = estimate_f0_hz(&read_wav_mono_i16(&thien_wav), 24_000.0);
        eprintln!(
            "vipocket verify: v1_f0={v1_f0:.1}Hz v2_load={v2_load_ms:.1}ms \
             ngoc_f0={ngoc_f0:.1}Hz thien_switch={thien_switch_ms:.3}ms \
             thien_f0={thien_f0:.1}Hz back_switch={back_switch_ms:.3}ms \
             route_candidates={}",
            route.num_candidates
        );

        assert!(
            v1_f0 > 170.0,
            "expected ViPocketV1 female F0 > 170 Hz, got {v1_f0:.1}"
        );
        assert!(
            ngoc_f0 > 170.0,
            "expected female Ngoc Huyen F0 > 170 Hz, got {ngoc_f0:.1}"
        );
        assert!(
            thien_f0 > 80.0 && thien_f0 < 190.0,
            "expected male Thien Tam Duc F0 in 80..190 Hz, got {thien_f0:.1}"
        );
        assert!(
            ngoc_f0 > thien_f0 * 1.15 && ngoc_f0 - thien_f0 > 20.0,
            "expected distinct female/male voices: {ngoc_f0:.1} vs {thien_f0:.1}"
        );
        assert!(
            thien_switch_ms < 250.0,
            "expected in-place speaker switch < 250 ms, got {thien_switch_ms:.3} ms (cold load {v2_load_ms:.1} ms)"
        );
        assert!(
            back_switch_ms < 250.0,
            "expected in-place speaker switch back < 250 ms, got {back_switch_ms:.3} ms"
        );

        let _ = fs::remove_dir_all(&temp_dir);
    }

    #[test]
    #[ignore = "requires vipocket_tts_v2_fp32.onnx, g2p/sea_g2p.bin, and onnxruntime.dll"]
    fn vipocket_v2_router_telemetry_real_model_smoke_test() {
        let asset_root = std::env::var_os("ONAS_VIPOCKET_VERIFY_ROOT")
            .map(PathBuf::from)
            .unwrap_or_else(default_asset_root);
        let temp_dir = std::env::temp_dir().join(format!(
            "onas_router_telemetry_verify_{}",
            std::process::id()
        ));
        let _ = fs::remove_dir_all(&temp_dir);
        fs::create_dir_all(&temp_dir).expect("create temp dir");

        let mgr = EngineManager::new();
        let captured: Arc<Mutex<Vec<String>>> = Arc::new(Mutex::new(Vec::new()));
        let capture = Arc::clone(&captured);
        mgr.set_router_telemetry_callback(Arc::new(move |line| {
            capture.lock().unwrap().push(line);
        }));
        mgr.set_router_telemetry_enabled(true, false);

        let status = mgr
            .init_engine_with_options(
                asset_root,
                4,
                ComputeBackendPreference::Cpu,
                LocalTtsEngineKind::ViPocketV2,
                "ngoc_huyen".to_string(),
            )
            .expect("init ViPocketV2");
        assert_eq!(status.phase, EnginePhase::Ready);

        let fast_text = "Bác sĩ bảo mẫu mã này khá bền.";
        let fast_wav = temp_dir.join("fast.wav");
        mgr.synthesize_to_wav(
            fast_text.to_string(),
            fast_wav.display().to_string(),
            0,
        )
        .expect("synthesize fast-path")
        .expect("non-empty fast-path wav");
        assert!(
            captured.lock().unwrap().is_empty(),
            "fast-path utterance must emit no trace record"
        );

        let routed_text =
            "Xin chào mọi người, hôm nay trời Hà Nội mát mẻ và tỉ lệ đạt 68,5% kế hoạch năm 2026.";
        let routed_wav = temp_dir.join("routed.wav");
        mgr.synthesize_to_wav(
            routed_text.to_string(),
            routed_wav.display().to_string(),
            0,
        )
        .expect("synthesize routed")
        .expect("non-empty routed wav");

        let lines = captured.lock().unwrap().clone();
        assert_eq!(lines.len(), 1, "expected exactly one routed trace record");
        let record: serde_json::Value =
            serde_json::from_str(&lines[0]).expect("trace line is valid JSON");
        assert_eq!(record["v"], 1);
        assert_eq!(record["kind"], "trace");
        assert!(record.get("ts").is_none(), "producer must omit ts");
        assert_eq!(record["text"], routed_text);
        assert!(
            record["decisions"]
                .as_array()
                .is_some_and(|decisions| !decisions.is_empty()),
            "routed trace must include router decisions"
        );
        assert!(
            record["min_conf"].as_f64().is_some(),
            "routed trace must include min_conf"
        );
        assert!(
            lines[0].contains("68,5%"),
            "numeric spans must be preserved in telemetry"
        );

        let _ = fs::remove_dir_all(&temp_dir);
    }
}
