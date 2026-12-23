use crate::engine::{self, EngineManager};
use std::path::PathBuf;
use std::sync::{Arc, OnceLock};

pub use crate::engine::{
    AssetFileStatus, AssetStatus, ComputeBackendPreference, EnginePhase, EngineStatus,
    LocalTtsEngineKind, StreamingMetricsEvent,
};
pub use crate::vipocket_onnx::ViPocketScales;

static ENGINE: OnceLock<EngineManager> = OnceLock::new();

fn engine() -> &'static EngineManager {
    ENGINE.get_or_init(EngineManager::new)
}

pub fn default_asset_root() -> String {
    engine::default_asset_root().display().to_string()
}

pub fn set_vipocket_scales(scales: ViPocketScales) -> Result<(), String> {
    engine().set_vipocket_scales(scales)
}

pub fn check_assets(asset_root: String) -> AssetStatus {
    engine::check_assets(PathBuf::from(asset_root).as_path())
}

pub fn check_assets_for_engine(
    asset_root: String,
    engine_kind: LocalTtsEngineKind,
    voice_id: String,
) -> AssetStatus {
    engine::check_assets_for_engine(PathBuf::from(asset_root).as_path(), engine_kind, &voice_id)
}

pub fn get_status() -> EngineStatus {
    engine().get_status()
}

pub fn init_engine(
    asset_root: String,
    threads: i32,
    backend: ComputeBackendPreference,
) -> Result<EngineStatus, String> {
    engine().init_engine(PathBuf::from(asset_root), threads, backend)
}

pub fn init_engine_with_options(
    asset_root: String,
    threads: i32,
    backend: ComputeBackendPreference,
    engine_kind: LocalTtsEngineKind,
    voice_id: String,
) -> Result<EngineStatus, String> {
    engine().init_engine_with_options(
        PathBuf::from(asset_root),
        threads,
        backend,
        engine_kind,
        voice_id,
    )
}

pub fn subscribe_status(sink: crate::frb_generated::StreamSink<EngineStatus>) -> Result<(), String> {
    engine().set_status_callback(Arc::new(move |status| {
        let _ = sink.add(status);
    }));
    Ok(())
}

pub fn subscribe_metrics(
    sink: crate::frb_generated::StreamSink<StreamingMetricsEvent>,
) -> Result<(), String> {
    engine().set_metrics_callback(Arc::new(move |metrics| {
        let _ = sink.add(metrics);
    }));
    Ok(())
}

pub fn set_router_telemetry_enabled(enabled: bool, include_phonemes: bool) {
    engine().set_router_telemetry_enabled(enabled, include_phonemes);
}

pub fn subscribe_router_telemetry(
    sink: crate::frb_generated::StreamSink<String>,
) -> Result<(), String> {
    engine().set_router_telemetry_callback(Arc::new(move |line| {
        let _ = sink.add(line);
    }));
    Ok(())
}

#[derive(Debug, Clone)]
pub struct WavCacheInfo {
    pub file_path: String,
    pub duration_ms: u64,
    pub size_bytes: u64,
}

#[derive(Debug, Clone)]
pub struct MergeSegmentRequest {
    pub wav_path: Option<String>,
    pub pause_ms: u32,
}

#[derive(Debug, Clone)]
pub struct ChapterSegmentOffset {
    pub index: u32,
    pub start_ms: u64,
    pub end_ms: u64,
}

#[derive(Debug, Clone)]
pub struct MergedChapterInfo {
    pub file_path: String,
    pub duration_ms: u64,
    pub size_bytes: u64,
    pub segment_offsets: Vec<ChapterSegmentOffset>,
}

pub fn synthesize_to_wav(
    text: String,
    cache_wav_path: String,
    trailing_pause_ms: u32,
) -> Result<Option<WavCacheInfo>, String> {
    let res = engine().synthesize_to_wav(text, cache_wav_path, trailing_pause_ms)?;
    Ok(res.map(|w| WavCacheInfo {
        file_path: w.file_path,
        duration_ms: w.duration_ms,
        size_bytes: w.size_bytes,
    }))
}

pub fn cancel_synthesis() -> Result<(), String> {
    engine().cancel_synthesis()
}

pub fn write_silence_wav(
    output_path: String,
    duration_ms: u32,
    sample_rate: u32,
) -> Result<WavCacheInfo, String> {
    let res = crate::wav_cache::write_silence_wav(
        std::path::Path::new(&output_path),
        duration_ms,
        sample_rate,
    )?;
    Ok(WavCacheInfo {
        file_path: res.file_path,
        duration_ms: res.duration_ms,
        size_bytes: res.size_bytes,
    })
}

pub fn merge_chapter_wav(
    segments: Vec<MergeSegmentRequest>,
    output_path: String,
    default_sample_rate: u32,
) -> Result<MergedChapterInfo, String> {
    let inputs: Vec<crate::wav_cache::MergeSegmentInput> = segments
        .into_iter()
        .map(|s| crate::wav_cache::MergeSegmentInput {
            wav_path: s.wav_path,
            pause_ms: s.pause_ms,
        })
        .collect();
    let merged = crate::wav_cache::merge_chapter_wav(
        &inputs,
        std::path::Path::new(&output_path),
        default_sample_rate,
    )?;
    Ok(MergedChapterInfo {
        file_path: merged.file_path,
        duration_ms: merged.duration_ms,
        size_bytes: merged.size_bytes,
        segment_offsets: merged
            .segment_offsets
            .into_iter()
            .enumerate()
            .map(|(idx, o)| ChapterSegmentOffset {
                index: idx as u32,
                start_ms: o.start_ms,
                end_ms: o.end_ms,
            })
            .collect(),
    })
}
