use crate::engine::{self, EngineManager};
use std::path::PathBuf;
use std::sync::{Arc, OnceLock};

pub use crate::engine::{
    AssetFileStatus, AssetStatus, EnginePhase, EngineStatus, StreamingMetricsEvent,
};

static ENGINE: OnceLock<EngineManager> = OnceLock::new();

fn engine() -> &'static EngineManager {
    ENGINE.get_or_init(EngineManager::new)
}

pub fn default_asset_root() -> String {
    engine::default_asset_root().display().to_string()
}

pub fn check_assets(asset_root: String) -> AssetStatus {
    engine::check_assets(PathBuf::from(asset_root).as_path())
}

pub fn get_status() -> EngineStatus {
    engine().get_status()
}

pub fn init_engine(asset_root: String, threads: i32) -> Result<EngineStatus, String> {
    engine().init_engine(PathBuf::from(asset_root), threads)
}

pub fn speak(text: String) -> Result<(), String> {
    engine().speak(text)
}

pub fn stop() -> EngineStatus {
    engine().stop()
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
