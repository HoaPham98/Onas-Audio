mod audio;
mod engine;
mod ffi;
mod g2p;

use engine::{AssetStatus, EngineManager, EngineStatus};
use std::path::PathBuf;
use tauri::{AppHandle, State};

#[tauri::command]
fn default_asset_root() -> String {
    engine::default_asset_root().display().to_string()
}

#[tauri::command]
fn check_assets(asset_root: String) -> AssetStatus {
    engine::check_assets(PathBuf::from(asset_root).as_path())
}

#[tauri::command]
fn init_engine(
    asset_root: String,
    threads: i32,
    state: State<'_, EngineManager>,
    app: AppHandle,
) -> Result<EngineStatus, String> {
    state.init_engine(PathBuf::from(asset_root), threads, app)
}

#[tauri::command]
fn speak(
    text: String,
    state: State<'_, EngineManager>,
    app: AppHandle,
) -> Result<(), String> {
    state.speak(text, app)
}

#[tauri::command]
fn stop(state: State<'_, EngineManager>, app: AppHandle) -> EngineStatus {
    state.stop(&app)
}

#[tauri::command]
fn get_status(state: State<'_, EngineManager>) -> EngineStatus {
    state.get_status()
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .manage(EngineManager::new())
        .invoke_handler(tauri::generate_handler![
            default_asset_root,
            check_assets,
            init_engine,
            speak,
            stop,
            get_status
        ])
        .run(tauri::generate_context!())
        .expect("error while running tauri application");
}
