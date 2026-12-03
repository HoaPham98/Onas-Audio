use crate::audio::{AudioPlayer, StopHandle};
use crate::ffi;
use crate::g2p::G2pFrontend;
use std::ffi::CStr;
use std::fs;
use std::os::raw::{c_int, c_void};
use std::path::{Path, PathBuf};
use std::ptr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{mpsc, Arc, Mutex};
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
    Speaking,
    Stopping,
    Error,
}

#[derive(Debug, Clone)]
pub struct EngineStatus {
    pub phase: EnginePhase,
    pub asset_root: Option<String>,
    pub threads: i32,
    pub audio_device: Option<String>,
    pub audio_sample_rate: Option<u32>,
    pub audio_channels: Option<u16>,
    pub build_version: String,
    pub last_error: Option<String>,
}

#[derive(Debug, Clone)]
pub struct StreamingMetricsEvent {
    pub phase: String,
    pub ttfa_ms: Option<f64>,
    pub frames: u64,
    pub audio_duration_s: f64,
    pub elapsed_s: f64,
    pub rtf: Option<f64>,
    pub underruns: u64,
    pub phonemes_preview: Option<String>,
    pub error: Option<String>,
}

pub type StatusCallback = Arc<dyn Fn(EngineStatus) + Send + Sync>;
pub type MetricsCallback = Arc<dyn Fn(StreamingMetricsEvent) + Send + Sync>;

#[derive(Clone, Default)]
pub struct EventSinks {
    status: Arc<Mutex<Option<StatusCallback>>>,
    metrics: Arc<Mutex<Option<MetricsCallback>>>,
}

impl EventSinks {
    pub fn set_status_callback(&self, cb: StatusCallback) {
        *self.status.lock().unwrap() = Some(cb);
    }

    pub fn set_metrics_callback(&self, cb: MetricsCallback) {
        *self.metrics.lock().unwrap() = Some(cb);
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

pub fn check_assets(root: &Path) -> AssetStatus {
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

struct LoadedSession {
    registry: *mut ffi::audiocpp_registry,
    model: *mut ffi::audiocpp_model,
    session: *mut ffi::audiocpp_session,
    ref_codes_path: String,
    speaker_emb_path: String,
}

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

enum WorkerCmd {
    Init {
        asset_root: PathBuf,
        threads: i32,
        reply: mpsc::Sender<Result<EngineStatus, String>>,
    },
    Speak {
        text: String,
    },
}

pub struct EngineManager {
    tx: mpsc::Sender<WorkerCmd>,
    status: Arc<Mutex<EngineStatus>>,
    sinks: EventSinks,
    busy: Arc<AtomicBool>,
    stop_flag: Arc<AtomicBool>,
    stop_handle: Arc<Mutex<Option<StopHandle>>>,
}

impl EngineManager {
    pub fn new() -> Self {
        let build_version = unsafe {
            let ptr = ffi::audiocpp_build_version();
            if ptr.is_null() {
                "unknown".to_string()
            } else {
                CStr::from_ptr(ptr).to_str().unwrap_or("unknown").to_string()
            }
        };

        let status = Arc::new(Mutex::new(EngineStatus {
            phase: EnginePhase::Uninitialized,
            asset_root: None,
            threads: 4,
            audio_device: None,
            audio_sample_rate: None,
            audio_channels: None,
            build_version,
            last_error: None,
        }));

        let sinks = EventSinks::default();
        let (tx, rx) = mpsc::channel::<WorkerCmd>();
        let busy = Arc::new(AtomicBool::new(false));
        let stop_flag = Arc::new(AtomicBool::new(false));
        let stop_handle = Arc::new(Mutex::new(None));

        let worker_status = Arc::clone(&status);
        let worker_sinks = sinks.clone();
        let worker_busy = Arc::clone(&busy);
        let worker_stop_flag = Arc::clone(&stop_flag);
        let worker_stop_handle = Arc::clone(&stop_handle);

        thread::Builder::new()
            .name("audiocpp-tts-worker".to_string())
            .spawn(move || {
                run_worker(
                    rx,
                    worker_status,
                    worker_sinks,
                    worker_busy,
                    worker_stop_flag,
                    worker_stop_handle,
                );
            })
            .expect("failed to spawn TTS worker thread");

        Self {
            tx,
            status,
            sinks,
            busy,
            stop_flag,
            stop_handle,
        }
    }

    pub fn set_status_callback(&self, cb: StatusCallback) {
        self.sinks.set_status_callback(cb);
        let current = self.get_status();
        self.sinks.emit_status(&current);
    }

    pub fn set_metrics_callback(&self, cb: MetricsCallback) {
        self.sinks.set_metrics_callback(cb);
    }

    pub fn get_status(&self) -> EngineStatus {
        self.status.lock().unwrap().clone()
    }

    pub fn init_engine(&self, asset_root: PathBuf, threads: i32) -> Result<EngineStatus, String> {
        if self
            .busy
            .compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire)
            .is_err()
        {
            return Err("Engine is currently busy; wait or stop first".to_string());
        }

        let (reply_tx, reply_rx) = mpsc::channel();
        if self
            .tx
            .send(WorkerCmd::Init {
                asset_root,
                threads: threads.max(1),
                reply: reply_tx,
            })
            .is_err()
        {
            self.busy.store(false, Ordering::Release);
            return Err("Engine worker thread stopped unexpectedly".to_string());
        }

        reply_rx
            .recv()
            .map_err(|_| "Engine initialization channel closed".to_string())?
    }

    pub fn speak(&self, text: String) -> Result<(), String> {
        if text.trim().is_empty() {
            return Err("Input text must not be empty".to_string());
        }

        let current_phase = self.get_status().phase;
        if current_phase != EnginePhase::Ready {
            return Err(format!(
                "Engine is not ready (current phase: {current_phase:?})"
            ));
        }

        if self
            .busy
            .compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire)
            .is_err()
        {
            return Err("Synthesis already in progress".to_string());
        }

        self.stop_flag.store(false, Ordering::Release);
        if self.tx.send(WorkerCmd::Speak { text }).is_err() {
            self.busy.store(false, Ordering::Release);
            return Err("Engine worker thread stopped unexpectedly".to_string());
        }
        Ok(())
    }

    pub fn stop(&self) -> EngineStatus {
        self.stop_flag.store(true, Ordering::Release);
        if let Some(handle) = self.stop_handle.lock().unwrap().as_ref() {
            handle.trigger();
        }
        let mut guard = self.status.lock().unwrap();
        if guard.phase == EnginePhase::Speaking {
            guard.phase = EnginePhase::Stopping;
        }
        let snapshot = guard.clone();
        drop(guard);
        self.sinks.emit_status(&snapshot);
        snapshot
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

fn run_worker(
    rx: mpsc::Receiver<WorkerCmd>,
    status: Arc<Mutex<EngineStatus>>,
    sinks: EventSinks,
    busy: Arc<AtomicBool>,
    stop_flag: Arc<AtomicBool>,
    stop_handle_slot: Arc<Mutex<Option<StopHandle>>>,
) {
    let mut loaded: Option<LoadedSession> = None;
    let mut g2p: Option<G2pFrontend> = None;
    let mut player: Option<AudioPlayer> = None;

    while let Ok(cmd) = rx.recv() {
        match cmd {
            WorkerCmd::Init {
                asset_root,
                threads,
                reply,
            } => {
                update_status(&status, &sinks, |s| {
                    s.phase = EnginePhase::Initializing;
                    s.last_error = None;
                });

                let res = init_session_on_worker(
                    &asset_root,
                    threads,
                    &mut loaded,
                    &mut g2p,
                    &mut player,
                    &stop_handle_slot,
                );

                let final_status = match res {
                    Ok(info) => update_status(&status, &sinks, |s| {
                        s.phase = EnginePhase::Ready;
                        s.asset_root = Some(asset_root.display().to_string());
                        s.threads = threads;
                        s.audio_device = Some(info.device_name);
                        s.audio_sample_rate = Some(info.sample_rate);
                        s.audio_channels = Some(info.channels);
                        s.last_error = None;
                    }),
                    Err(err) => {
                        loaded = None;
                        g2p = None;
                        update_status(&status, &sinks, |s| {
                            s.phase = EnginePhase::Error;
                            s.last_error = Some(err.clone());
                        });
                        busy.store(false, Ordering::Release);
                        let _ = reply.send(Err(err));
                        continue;
                    }
                };

                busy.store(false, Ordering::Release);
                let _ = reply.send(Ok(final_status));
            }
            WorkerCmd::Speak { text } => {
                update_status(&status, &sinks, |s| {
                    s.phase = EnginePhase::Speaking;
                    s.last_error = None;
                });

                let outcome = match (loaded.as_ref(), g2p.as_ref(), player.as_mut()) {
                    (Some(sess), Some(g2p_fe), Some(audio)) => {
                        run_speak(sess, g2p_fe, audio, &text, &sinks, &stop_flag)
                    }
                    _ => Err("Engine is not initialized".to_string()),
                };

                match outcome {
                    Ok(metrics) => {
                        sinks.emit_metrics(&metrics);
                        update_status(&status, &sinks, |s| {
                            s.phase = EnginePhase::Ready;
                            s.last_error = None;
                        });
                    }
                    Err(err) => {
                        let err_metrics = StreamingMetricsEvent {
                            phase: "error".to_string(),
                            ttfa_ms: None,
                            frames: 0,
                            audio_duration_s: 0.0,
                            elapsed_s: 0.0,
                            rtf: None,
                            underruns: 0,
                            phonemes_preview: None,
                            error: Some(err.clone()),
                        };
                        sinks.emit_metrics(&err_metrics);
                        update_status(&status, &sinks, |s| {
                            s.phase = EnginePhase::Ready;
                            s.last_error = Some(err);
                        });
                    }
                }

                busy.store(false, Ordering::Release);
            }
        }
    }
}

fn init_session_on_worker(
    asset_root: &Path,
    threads: i32,
    loaded: &mut Option<LoadedSession>,
    g2p: &mut Option<G2pFrontend>,
    player: &mut Option<AudioPlayer>,
    stop_handle_slot: &Arc<Mutex<Option<StopHandle>>>,
) -> Result<crate::audio::AudioOutputInfo, String> {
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

    if player.is_none() {
        let opened = AudioPlayer::open_default()?;
        *stop_handle_slot.lock().unwrap() = Some(opened.stop_handle());
        *player = Some(opened);
    }
    let audio_info = player.as_ref().unwrap().info();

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

    *loaded = None;

    let c_model_path = ffi::c_string(
        model_path
            .to_str()
            .ok_or_else(|| "Invalid UTF-8 model path".to_string())?,
    )?;
    let c_family = ffi::c_string("vieneu_v3_turbo")?;
    let c_task = ffi::c_string("tts")?;
    let c_mode = ffi::c_string("streaming")?;
    let c_backend = ffi::c_string("cpu")?;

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

        let backend_cfg = ffi::audiocpp_backend_config {
            backend: c_backend.as_ptr(),
            device: 0,
            threads,
        };
        let mut session: *mut ffi::audiocpp_session = ptr::null_mut();
        let st = ffi::audiocpp_session_create(
            model,
            c_task.as_ptr(),
            c_mode.as_ptr(),
            &backend_cfg,
            ptr::null(),
            &mut session,
        );
        if st != ffi::AUDIOCPP_OK {
            ffi::audiocpp_model_free(model);
            ffi::audiocpp_registry_free(registry);
            return Err(ffi::last_error_string(st));
        }

        *loaded = Some(LoadedSession {
            registry,
            model,
            session,
            ref_codes_path: ref_codes_path.display().to_string(),
            speaker_emb_path: speaker_emb_path.display().to_string(),
        });
    }

    *g2p = Some(g2p_frontend);
    Ok(audio_info)
}

struct StreamCallbackCtx<'a> {
    start: Instant,
    first_frame_ms: Option<f64>,
    frames: u64,
    total_samples_per_ch: u64,
    sample_rate: u32,
    phonemes_preview: String,
    audio: &'a mut AudioPlayer,
    sinks: &'a EventSinks,
    stop_flag: &'a AtomicBool,
}

unsafe extern "C" fn on_stream_event(event: *const ffi::audiocpp_event, user_data: *mut c_void) {
    if event.is_null() || user_data.is_null() {
        return;
    }
    let ctx = &mut *(user_data as *mut StreamCallbackCtx<'_>);
    if ctx.stop_flag.load(Ordering::Acquire) {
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
    ctx.audio.push_interleaved(slice, rate as u32, channels as u16);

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
        phase: "streaming".to_string(),
        ttfa_ms: ctx.first_frame_ms,
        frames: ctx.frames,
        audio_duration_s,
        elapsed_s,
        rtf,
        underruns: ctx.audio.underrun_count(),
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
const DEFAULT_TEXT_CHUNK_SIZE: &str = "360";
const DEFAULT_SAMPLING_TEMPERATURE: &str = "0.35";
const DEFAULT_SAMPLING_TOP_K: &str = "10";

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

fn run_speak(
    loaded: &LoadedSession,
    g2p: &G2pFrontend,
    audio: &mut AudioPlayer,
    raw_text: &str,
    sinks: &EventSinks,
    stop_flag: &AtomicBool,
) -> Result<StreamingMetricsEvent, String> {
    let phonemes = g2p.phonemize(raw_text);
    if phonemes.is_empty() {
        return Err("Input text produced empty phonemes".to_string());
    }

    let c_phonemes = ffi::c_string(&phonemes)?;
    let options = build_tts_request_options(&loaded.ref_codes_path, &loaded.speaker_emb_path);

    audio.begin_utterance();

    let mut ctx = StreamCallbackCtx {
        start: Instant::now(),
        first_frame_ms: None,
        frames: 0,
        total_samples_per_ch: 0,
        sample_rate: 48_000,
        phonemes_preview: phonemes,
        audio,
        sinks,
        stop_flag,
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
            ctx.audio.end_generation();
            return Err(err);
        }

        let st = ffi::audiocpp_stream_set_event_callback(
            loaded.session,
            Some(on_stream_event),
            (&mut ctx as *mut StreamCallbackCtx<'_>).cast::<c_void>(),
        );
        if st != ffi::AUDIOCPP_OK {
            ffi::audiocpp_request_free(req);
            ctx.audio.end_generation();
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
                ctx.audio.end_generation();
                return Err(ffi::last_error_string(finish_status));
            }
        } else {
            let _ = ffi::audiocpp_stream_reset(loaded.session);
            ffi::audiocpp_request_free(req);
            ctx.audio.end_generation();
            return Err(ffi::last_error_string(start_status));
        }

        ffi::audiocpp_request_free(req);
    }

    ctx.audio.end_generation();
    let elapsed_s = ctx.start.elapsed().as_secs_f64();
    let audio_duration_s = ctx.total_samples_per_ch as f64 / (ctx.sample_rate.max(1) as f64);
    let rtf = if audio_duration_s > 0.0 {
        Some(elapsed_s / audio_duration_s)
    } else {
        None
    };

    Ok(StreamingMetricsEvent {
        phase: if stop_flag.load(Ordering::Acquire) {
            "stopped".to_string()
        } else {
            "completed".to_string()
        },
        ttfa_ms: ctx.first_frame_ms,
        frames: ctx.frames,
        audio_duration_s,
        elapsed_s,
        rtf,
        underruns: ctx.audio.underrun_count(),
        phonemes_preview: Some(ctx.phonemes_preview),
        error: None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    struct BenchCtx {
        start: Instant,
        ttfa_ms: Option<f64>,
        frames: u64,
        samples_per_ch: u64,
        sample_rate: u32,
    }

    unsafe extern "C" fn bench_cb(event: *const ffi::audiocpp_event, user_data: *mut c_void) {
        let ctx = &mut *(user_data as *mut BenchCtx);
        let view = ffi::audiocpp_event_as_result(event);
        if view.is_null() {
            return;
        }
        let mut ptr_s: *const f32 = ptr::null();
        let mut frames: usize = 0;
        let mut rate: c_int = 0;
        let mut ch: c_int = 0;
        if ffi::audiocpp_result_audio(view, &mut ptr_s, &mut frames, &mut rate, &mut ch)
            == ffi::AUDIOCPP_OK
            && frames > 0
        {
            if ctx.ttfa_ms.is_none() {
                ctx.ttfa_ms = Some(ctx.start.elapsed().as_secs_f64() * 1000.0);
            }
            ctx.frames += 1;
            ctx.sample_rate = rate as u32;
            ctx.samples_per_ch += frames as u64;
        }
    }

    #[test]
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
    #[ignore = "requires downloaded Q8_0 model, sea_g2p.bin, and Ngoc Huyen assets"]
    fn e2e_streaming_ngoc_huyen_pr234_benchmark() {
        let root = default_asset_root();
        let assets = check_assets(&root);
        assert!(assets.all_ready, "assets not ready: {assets:?}");

        let g2p = G2pFrontend::new(&root.join("g2p").join("sea_g2p.bin")).unwrap();
        let model_path = ffi::c_string(
            root.join("models")
                .join("vieneu-v3-turbo-q8_0.gguf")
                .to_str()
                .unwrap(),
        )
        .unwrap();
        let ref_codes = ffi::c_string(
            root.join("voices")
                .join("ngoc_huyen")
                .join("ref_codes.txt")
                .to_str()
                .unwrap(),
        )
        .unwrap();
        let spk_emb = ffi::c_string(
            root.join("voices")
                .join("ngoc_huyen")
                .join("speaker.emb.txt")
                .to_str()
                .unwrap(),
        )
        .unwrap();

        let c_family = ffi::c_string("vieneu_v3_turbo").unwrap();
        let c_task = ffi::c_string("tts").unwrap();
        let c_mode = ffi::c_string("streaming").unwrap();
        let c_backend = ffi::c_string("cpu").unwrap();
        let c_ref_key = ffi::c_string("reference_codes_file").unwrap();
        let c_emb_key = ffi::c_string("speaker_embedding_file").unwrap();

        unsafe {
            let mut reg = ptr::null_mut();
            assert_eq!(ffi::audiocpp_registry_create(ptr::null(), &mut reg), ffi::AUDIOCPP_OK);
            let mcfg = ffi::audiocpp_model_config {
                family_hint: c_family.as_ptr(),
                config_id: ptr::null(),
                weight_id: ptr::null(),
                model_spec_override: ptr::null(),
            };
            let mut model = ptr::null_mut();
            assert_eq!(
                ffi::audiocpp_model_load(reg, model_path.as_ptr(), &mcfg, ptr::null(), &mut model),
                ffi::AUDIOCPP_OK
            );
            let bcfg = ffi::audiocpp_backend_config {
                backend: c_backend.as_ptr(),
                device: 0,
                threads: 4,
            };
            let mut sess = ptr::null_mut();
            assert_eq!(
                ffi::audiocpp_session_create(
                    model,
                    c_task.as_ptr(),
                    c_mode.as_ptr(),
                    &bcfg,
                    ptr::null(),
                    &mut sess
                ),
                ffi::AUDIOCPP_OK
            );

            for (label, text) in [
                ("short_hanh_ly", "Hành lý."),
                ("long_para", "Xin chào mọi người. Đây là bản thử nghiệm VieNeu TTS v3 Turbo chạy trực tiếp trên thiết bị với giọng Ngọc Huyền."),
            ] {
                let phonemes = g2p.phonemize(text);
                let c_ph = ffi::c_string(&phonemes).unwrap();
                let req = ffi::audiocpp_request_create();
                assert_eq!(ffi::audiocpp_request_set_text(req, c_ph.as_ptr(), ptr::null()), ffi::AUDIOCPP_OK);
                assert_eq!(ffi::audiocpp_request_set_option(req, c_ref_key.as_ptr(), ref_codes.as_ptr()), ffi::AUDIOCPP_OK);
                assert_eq!(ffi::audiocpp_request_set_option(req, c_emb_key.as_ptr(), spk_emb.as_ptr()), ffi::AUDIOCPP_OK);

                let mut ctx = BenchCtx {
                    start: Instant::now(),
                    ttfa_ms: None,
                    frames: 0,
                    samples_per_ch: 0,
                    sample_rate: 48_000,
                };
                assert_eq!(
                    ffi::audiocpp_stream_set_event_callback(sess, Some(bench_cb), (&mut ctx as *mut BenchCtx).cast()),
                    ffi::AUDIOCPP_OK
                );
                assert_eq!(ffi::audiocpp_stream_start(sess, req), ffi::AUDIOCPP_OK);
                let mut res = ptr::null_mut();
                assert_eq!(ffi::audiocpp_stream_finish(sess, &mut res), ffi::AUDIOCPP_OK);
                ffi::audiocpp_result_free(res);
                ffi::audiocpp_request_free(req);

                let elapsed = ctx.start.elapsed().as_secs_f64();
                let dur = ctx.samples_per_ch as f64 / ctx.sample_rate as f64;
                let rtf = elapsed / dur;
                println!(
                    "[{label}] ttfa={:.1}ms frames={} dur={:.2}s elapsed={:.2}s rtf={:.3}",
                    ctx.ttfa_ms.unwrap_or(-1.0),
                    ctx.frames,
                    dur,
                    elapsed,
                    rtf
                );
                assert!(ctx.frames > 0);
                assert!(ctx.ttfa_ms.is_some());
            }

            ffi::audiocpp_session_free(sess);
            ffi::audiocpp_model_free(model);
            ffi::audiocpp_registry_free(reg);
        }
    }
}
