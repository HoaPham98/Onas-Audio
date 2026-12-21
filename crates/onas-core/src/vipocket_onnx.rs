use crate::wav_cache::{AtomicWavWriter, WavWriteResult};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use vipocket_phonemizer::FrontendChunk;

pub const VIPOCKET_SAMPLE_RATE: u32 = 24_000;
pub const VIPOCKET_CROSSFADE_SAMPLES: usize = 1_200; // 50 ms at 24 kHz

pub const DEFAULT_VIPOCKET_NOISE_SCALE: f32 = 0.667;
pub const DEFAULT_VIPOCKET_LENGTH_SCALE: f32 = 1.0;
pub const DEFAULT_VIPOCKET_NOISE_SCALE_W: f32 = 0.45;

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct ViPocketScales {
    pub noise_scale: f32,
    pub length_scale: f32,
    pub noise_scale_w: f32,
}

impl Default for ViPocketScales {
    fn default() -> Self {
        Self {
            noise_scale: DEFAULT_VIPOCKET_NOISE_SCALE,
            length_scale: DEFAULT_VIPOCKET_LENGTH_SCALE,
            noise_scale_w: DEFAULT_VIPOCKET_NOISE_SCALE_W,
        }
    }
}

impl ViPocketScales {
    pub fn validate(self) -> Result<Self, String> {
        if !self.noise_scale.is_finite()
            || !self.length_scale.is_finite()
            || !self.noise_scale_w.is_finite()
        {
            return Err("ViPocket scales must be finite numbers".to_string());
        }
        if !(0.0..=5.0).contains(&self.noise_scale) {
            return Err(format!(
                "Invalid noise_scale {}: expected 0.0..=5.0",
                self.noise_scale
            ));
        }
        if !(0.25..=4.0).contains(&self.length_scale) {
            return Err(format!(
                "Invalid length_scale {}: expected 0.25..=4.0",
                self.length_scale
            ));
        }
        if !(0.0..=5.0).contains(&self.noise_scale_w) {
            return Err(format!(
                "Invalid noise_scale_w {}: expected 0.0..=5.0",
                self.noise_scale_w
            ));
        }
        Ok(self)
    }

    pub fn to_array(self) -> [f32; 3] {
        [self.noise_scale, self.length_scale, self.noise_scale_w]
    }
}

pub fn crossfade_chunks(chunks: &[Vec<f32>], crossfade_samples: usize) -> Vec<f32> {
    let valid: Vec<&[f32]> = chunks
        .iter()
        .filter(|c| !c.is_empty())
        .map(Vec::as_slice)
        .collect();
    if valid.is_empty() {
        return Vec::new();
    }
    let mut merged = valid[0].to_vec();
    for &chunk in &valid[1..] {
        let overlap = crossfade_samples.min(merged.len()).min(chunk.len());
        if overlap == 0 {
            merged.extend_from_slice(chunk);
            continue;
        }
        let merge_start = merged.len() - overlap;
        for i in 0..overlap {
            let fade_out = ((overlap - i) as f32) / ((overlap + 1) as f32);
            let fade_in = 1.0 - fade_out;
            merged[merge_start + i] = merged[merge_start + i] * fade_out + chunk[i] * fade_in;
        }
        merged.extend_from_slice(&chunk[overlap..]);
    }
    merged
}

#[cfg(any(
    target_os = "windows",
    target_os = "linux",
    target_os = "macos",
    target_os = "android",
    target_os = "ios"
))]
mod platform {
    use super::*;
    use ort::environment::Environment;
    use ort::session::Session;
    use ort::value::Tensor;
    use std::sync::OnceLock;

    static ORT_ENV: OnceLock<Result<Environment, String>> = OnceLock::new();

    #[cfg(target_os = "android")]
    fn resolve_onnxruntime_dll_path() -> PathBuf {
        if let Some(env_path) = std::env::var_os("ORT_DYLIB_PATH") {
            let candidate = PathBuf::from(env_path);
            if candidate.is_file() {
                return candidate;
            }
        }
        PathBuf::from("libonnxruntime.so")
    }

    #[cfg(target_os = "windows")]
    fn resolve_onnxruntime_dll_path() -> PathBuf {
        if let Some(env_path) = std::env::var_os("ORT_DYLIB_PATH") {
            let candidate = PathBuf::from(env_path);
            if candidate.is_file() {
                return candidate;
            }
        }
        if let Ok(exe_path) = std::env::current_exe() {
            if let Some(exe_dir) = exe_path.parent() {
                let sibling = exe_dir.join("onnxruntime.dll");
                if sibling.is_file() {
                    return sibling;
                }
                for ancestor in exe_dir.ancestors().take(5) {
                    let repo_dll = ancestor
                        .join("third_party")
                        .join("onnxruntime")
                        .join("windows-x64")
                        .join("onnxruntime.dll");
                    if repo_dll.is_file() {
                        return repo_dll;
                    }
                }
            }
        }
        let manifest_dll = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .and_then(Path::parent)
            .map(|root| {
                root.join("third_party")
                    .join("onnxruntime")
                    .join("windows-x64")
                    .join("onnxruntime.dll")
            });
        if let Some(path) = manifest_dll {
            if path.is_file() {
                return path;
            }
        }
        if let Ok(cwd) = std::env::current_dir() {
            let cwd_dll = cwd
                .join("third_party")
                .join("onnxruntime")
                .join("windows-x64")
                .join("onnxruntime.dll");
            if cwd_dll.is_file() {
                return cwd_dll;
            }
        }
        PathBuf::from("onnxruntime.dll")
    }

    #[cfg(any(target_os = "linux", target_os = "macos"))]
    fn resolve_onnxruntime_dll_path() -> PathBuf {
        if let Some(env_path) = std::env::var_os("ORT_DYLIB_PATH") {
            let candidate = PathBuf::from(env_path);
            if candidate.is_file() {
                return candidate;
            }
        }
        #[cfg(target_os = "linux")]
        let (lib_name, target_dir) = ("libonnxruntime.so", "linux-x64");
        #[cfg(target_os = "macos")]
        let (lib_name, target_dir) = ("libonnxruntime.dylib", "macos-arm64");

        if let Ok(exe_path) = std::env::current_exe() {
            if let Some(exe_dir) = exe_path.parent() {
                for candidate in [
                    exe_dir.join(lib_name),
                    exe_dir.join("lib").join(lib_name),
                    exe_dir.join("..").join("Frameworks").join(lib_name),
                ] {
                    if candidate.is_file() {
                        return candidate;
                    }
                }
                for ancestor in exe_dir.ancestors().take(5) {
                    let repo_lib = ancestor
                        .join("third_party")
                        .join("onnxruntime")
                        .join(target_dir)
                        .join(lib_name);
                    if repo_lib.is_file() {
                        return repo_lib;
                    }
                }
            }
        }
        let manifest_lib = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .and_then(Path::parent)
            .map(|root| {
                root.join("third_party")
                    .join("onnxruntime")
                    .join(target_dir)
                    .join(lib_name)
            });
        if let Some(path) = manifest_lib {
            if path.is_file() {
                return path;
            }
        }
        if let Ok(cwd) = std::env::current_dir() {
            let cwd_lib = cwd
                .join("third_party")
                .join("onnxruntime")
                .join(target_dir)
                .join(lib_name);
            if cwd_lib.is_file() {
                return cwd_lib;
            }
        }
        PathBuf::from(lib_name)
    }

    #[cfg(not(target_os = "ios"))]
    fn ort_env() -> Result<&'static Environment, String> {
        let res = ORT_ENV.get_or_init(|| {
            let dll_path = resolve_onnxruntime_dll_path();
            let builder = ort::init_from(&dll_path).map_err(|e| {
                format!(
                    "Failed to load ONNX Runtime library '{}': {e}",
                    dll_path.display()
                )
            })?;
            let env = builder
                .with_name("onas-vipocket")
                .build()
                .map_err(|e| format!("Failed to initialize ONNX Runtime environment: {e}"))?;
            Ok(env)
        });
        res.as_ref().map_err(Clone::clone)
    }

    #[cfg(target_os = "ios")]
    fn ort_env() -> Result<&'static Environment, String> {
        let res = ORT_ENV.get_or_init(|| {
            let env = ort::init()
                .with_name("onas-vipocket")
                .build()
                .map_err(|e| format!("Failed to initialize static ONNX Runtime environment: {e}"))?;
            Ok(env)
        });
        res.as_ref().map_err(Clone::clone)
    }

    pub struct ViPocketOnnxSession {
        session: Session,
    }

    impl ViPocketOnnxSession {
        pub fn load(model_path: &Path, threads: i32) -> Result<Self, String> {
            let env = ort_env()?;
            let mut builder = Session::builder(env)
                .map_err(|e| format!("Failed to create ORT SessionBuilder: {e}"))?
                .with_intra_threads(threads.max(1) as usize)
                .map_err(|e| format!("Failed to set ORT intra threads: {e}"))?;
            let session = builder
                .commit_from_file(model_path)
                .map_err(|e| format!("Failed to load ViPocket-TTS ONNX {}: {e}", model_path.display()))?;
            Ok(Self { session })
        }

        pub fn synthesize_chunks_to_wav(
            &mut self,
            chunks: &[FrontendChunk],
            scales: ViPocketScales,
            speaker_id: Option<i64>,
            cache_wav_path: &Path,
            trailing_pause_ms: u32,
            cancel_flag: &AtomicBool,
        ) -> Result<Option<WavWriteResult>, String> {
            let scales = scales.validate()?;
            let mut audio_chunks: Vec<Vec<f32>> = Vec::with_capacity(chunks.len());

            for chunk in chunks {
                if cancel_flag.load(Ordering::Acquire) {
                    return Ok(None);
                }
                if chunk.tokens.is_empty() {
                    continue;
                }
                let input_tensor =
                    Tensor::from_array(([1usize, chunk.tokens.len()], chunk.tokens.clone()))
                        .map_err(|e| format!("Failed to build input tensor: {e}"))?;
                let length_tensor =
                    Tensor::from_array(([1usize], vec![chunk.tokens.len() as i64]))
                        .map_err(|e| format!("Failed to build input_lengths tensor: {e}"))?;
                let scales_tensor =
                    Tensor::from_array(([3usize], scales.to_array().to_vec()))
                        .map_err(|e| format!("Failed to build scales tensor: {e}"))?;

                let outputs = if let Some(sid) = speaker_id {
                    let sid_tensor = Tensor::from_array(([1usize], vec![sid]))
                        .map_err(|e| format!("Failed to build sid tensor: {e}"))?;
                    self.session
                        .run(ort::inputs![
                            "input" => input_tensor,
                            "input_lengths" => length_tensor,
                            "sid" => sid_tensor,
                            "scales" => scales_tensor,
                        ])
                        .map_err(|e| format!("ViPocket-TTS ONNX run failed: {e}"))?
                } else {
                    self.session
                        .run(ort::inputs![
                            "input" => input_tensor,
                            "input_lengths" => length_tensor,
                            "scales" => scales_tensor,
                        ])
                        .map_err(|e| format!("ViPocket-TTS ONNX run failed: {e}"))?
                };

                let (_shape, data) = outputs["output"]
                    .try_extract_tensor::<f32>()
                    .map_err(|e| format!("Failed to extract ViPocket-TTS output waveform: {e}"))?;
                if !data.is_empty() {
                    audio_chunks.push(data.to_vec());
                }
            }

            if cancel_flag.load(Ordering::Acquire) {
                return Ok(None);
            }

            let merged = crossfade_chunks(&audio_chunks, VIPOCKET_CROSSFADE_SAMPLES);
            if merged.is_empty() {
                return Ok(None);
            }

            let mut writer = AtomicWavWriter::create(cache_wav_path, VIPOCKET_SAMPLE_RATE)?;
            writer.push_interleaved(&merged, 1)?;
            if trailing_pause_ms > 0 {
                writer.push_silence_ms(trailing_pause_ms)?;
            }
            let res = writer.finalize()?;
            Ok(Some(res))
        }
    }
}

#[cfg(not(any(
    target_os = "windows",
    target_os = "linux",
    target_os = "macos",
    target_os = "android",
    target_os = "ios"
)))]
mod platform {
    use super::*;

    pub enum ViPocketOnnxSession {}

    impl ViPocketOnnxSession {
        pub fn load(_model_path: &Path, _threads: i32) -> Result<Self, String> {
            Err("ViPocket-TTS ONNX engine is not supported on this platform".to_string())
        }

        pub fn synthesize_chunks_to_wav(
            &mut self,
            _chunks: &[FrontendChunk],
            _scales: ViPocketScales,
            _speaker_id: Option<i64>,
            _cache_wav_path: &Path,
            _trailing_pause_ms: u32,
            _cancel_flag: &AtomicBool,
        ) -> Result<Option<WavWriteResult>, String> {
            match *self {}
        }
    }
}

pub use platform::ViPocketOnnxSession;

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn default_scales_match_recommended_values() {
        let s = ViPocketScales::default();
        assert!((s.noise_scale - 0.667).abs() < 1e-6);
        assert!((s.length_scale - 1.0).abs() < 1e-6);
        assert!((s.noise_scale_w - 0.45).abs() < 1e-6);
        assert!(s.validate().is_ok());
    }

    #[test]
    fn validate_scales_rejects_invalid_and_non_finite_values() {
        assert!(ViPocketScales {
            noise_scale: f32::NAN,
            ..Default::default()
        }
        .validate()
        .is_err());
        assert!(ViPocketScales {
            length_scale: 0.0,
            ..Default::default()
        }
        .validate()
        .is_err());
        assert!(ViPocketScales {
            noise_scale: -0.1,
            ..Default::default()
        }
        .validate()
        .is_err());
        assert!(ViPocketScales {
            noise_scale_w: 6.0,
            ..Default::default()
        }
        .validate()
        .is_err());
    }

    #[test]
    fn crossfade_chunks_blends_overlap_smoothly() {
        let a = vec![1.0_f32; 10];
        let b = vec![0.0_f32; 10];
        let merged = crossfade_chunks(&[a, b], 4);
        assert_eq!(merged.len(), 16);
        assert_eq!(merged[0..6], [1.0; 6]);
        assert!(merged[6] > merged[7] && merged[7] > merged[8] && merged[8] > merged[9]);
        assert_eq!(merged[10..16], [0.0; 6]);
    }
}
