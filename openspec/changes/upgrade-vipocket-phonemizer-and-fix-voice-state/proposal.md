# Proposal

## Why

Users switching to `ViPocket-TTS v2` and selecting the male voice **Thiền Tâm Đức** (`sid = 1`, `length_scale = 0.85`) can still hear a female voice because `TtsController` and `SynthesisScheduler` only gate engine readiness with a single boolean (`_engineKnownReady`) and skip re-initialization when assets are not yet downloaded or while playback is actively synthesizing — which can also poison the local WAV cache under the `thien_tam_duc` key with audio synthesized by the previously loaded female engine. At the same time, `crates/onas-core` still pins `vipocket-phonemizer v0.4.0` (rule-based frontend) instead of `v0.5.1` (embedded pure-Rust **VPRT v1 `MicroRouter`**, `frontend v3.0.0`), `ViPocketV2` reloads the entire 45–93 MB ONNX graph on every voice switch, and `TtsAssetManager.deleteDownloadedAssets` deletes the wrong file on desktop `ViPocketV1` or wipes shared directories on `ViPocketV2`.

## What Changes

- **Upgrade `vipocket-phonemizer` to `v0.5.1` with VPRT v1 `MicroRouter` (`crates/onas-core`)**:
  - Bump `vipocket-phonemizer` tag in `crates/onas-core/Cargo.toml` from `v0.4.0` to `v0.5.1` (updating `Cargo.lock`).
  - Initialize `MicroRouter::from_embedded()` once and replace `phonemize_chunks(...)` with `phonemize_chunks_with_router(..., Some(router))` in `crates/onas-core/src/engine.rs` so the embedded `1.45 MB` `router_v1.bin` (`frontend v3.0.0`) is actually active (calling `phonemize_chunks` in `v0.5.1` would silently remain on the rule-based fallback).
- **Eliminate `(engine, voice)` state drift and female-voice cache poisoning (`apps/onas_app`)**:
  - Update `SynthesisScheduler` to track loaded `(engine, voiceId, assetRoot, threads)` / verify `EngineStatus.{activeEngine, activeVoice}` instead of a single `_engineKnownReady` boolean, automatically re-initializing whenever the requested engine or voice differs from the currently loaded Rust session.
  - Update `TtsController` to:
    - Auto-initialize/re-initialize the active engine after `downloadAssets()` succeeds (`allReady == true`).
    - Invalidate scheduler readiness when switching to an engine whose assets are not yet downloaded, and always trigger re-initialization when switching engine/voice with ready assets even if the engine phase was `synthesizing` or `stopping` (not only `ready`).
    - Ensure `speak()` goes through engine/voice-matched `ensureEngineReady()` before calling `synthesizeToWav`.
- **Version ViPocket cache keys to invalidate stale `v0.4.0` and poisoned audio (`apps/onas_app`)**:
  - Include the frontend/phonemizer revision tag (`f3` for `vipocket-frontend-v3.0.0` / `v0.5.1`) in `TtsController.effectiveLocalCacheVoiceId` for `ViPocketV1` and `ViPocketV2` (e.g., `vipocket_v2:thien_tam_duc:f3:n0.667_l0.850_w0.450` and `vipocket_v1:f3:n0.667_l1.000_w0.450`). This transparently bypasses both pre-router `v0.4.0` audio and any previously poisoned female-voice `thien_tam_duc` WAV cache entries without requiring manual cache deletion or a Drift migration.
- **In-place speaker switching for `ViPocketV2` (`crates/onas-core`)**:
  - Track active `ViPocket` session metadata (`engine`, `model_path`, `threads`) on `ActiveBackend::ViPocket` so switching between `ngoc_huyen` (`sid = 0`, `length_scale = 1.0`) and `thien_tam_duc` (`sid = 1`, `length_scale = 0.85`) with the same model file and thread count updates `speaker_id`, `fixed_length_scale`, and `EngineStatus.active_voice` in place without reloading the 45–93 MB ONNX session.
- **Fix per-engine asset deletion and post-download check (`apps/onas_app`)**:
  - Update `TtsAssetManager.deleteDownloadedAssets` to delete only the active platform's ONNX model file for `ViPocketV1` (`viPocketModelEntryForPlatform()`) and `ViPocketV2` (`viPocketV2ModelEntryForPlatform()`), preserving shared `g2p/sea_g2p.bin` and other engines' model files.
  - Pass the appropriate engine voice ID (`ngoc_huyen` for `ViPocketV2`, `vipocket_v1` for `ViPocketV1`) during post-download `checkAssetsForEngine` validation instead of hardcoding `'vipocket_v1'`.

## Capabilities

### New Capabilities

_(None — all changes refine existing engine, scheduler, and asset management capabilities.)_

### Modified Capabilities

- `local-tts-streaming`: Activate `vipocket-phonemizer v0.5.1` embedded VPRT v1 `MicroRouter` (`frontend v3.0.0`), support in-place `ViPocketV2` speaker switching without ONNX reload, and version ViPocket cache keys (`f3`) to isolate router-enabled audio and discard stale/poisoned cache entries.
- `chapter-playback-coordinator`: Require `SynthesisScheduler` and `TtsController` to verify `(activeEngine, activeVoice)` parity before any synthesis, playback, or preview call, and re-initialize automatically after asset downloads or engine/voice changes regardless of prior `synthesizing`/`stopping` phase.
- `tts-asset-management`: Scope `deleteDownloadedAssets` per platform and engine for both `ViPocketV1` and `ViPocketV2` so deleting one engine's model leaves shared `sea_g2p.bin` and other engines' models intact, and pass accurate engine voice IDs during post-download verification.

## Impact

- **OKF References**: Aligns with [knowledge/architecture/monorepo-flutter-rust.md](../../../knowledge/architecture/monorepo-flutter-rust.md) and [knowledge/devops/cicd-native-assets.md](../../../knowledge/devops/cicd-native-assets.md). Note that `knowledge/log.md` will be updated after implementation and verification.
- **Architecture & C ABI Contracts**: **No** changes to `audio.cpp` C ABI (`>= 0.5.0`), `flutter_rust_bridge` API signatures, Drift DB schema, or `apps/onas_app/hook/build.dart`. The `NATIVE_HASH` computed by `scripts/native_hash.py` will change because `crates/onas-core/Cargo.toml`, `Cargo.lock`, and `crates/onas-core/src/engine.rs` change, triggering Tier 1 `native-bundle.yml` rebuilds (~`+1.45 MB` embedded `router_v1.bin` in `onas_core`).
- **Affected Code**:
  - `crates/onas-core/Cargo.toml`, `Cargo.lock`, `crates/onas-core/src/engine.rs`
  - `apps/onas_app/lib/services/synthesis_scheduler.dart`
  - `apps/onas_app/lib/controllers/tts_controller.dart`
  - `apps/onas_app/lib/services/tts_asset_manager.dart`
  - Unit/widget tests: `crates/onas-core/src/engine.rs`, `apps/onas_app/test/synthesis_scheduler_test.dart`, `apps/onas_app/test/tts_controller_test.dart`, `apps/onas_app/test/tts_asset_manager_test.dart`, `apps/onas_app/test/vipocket_voices_engine_ui_test.dart`
- **Relationship to In-Flight Change**: Builds directly on top of `openspec/changes/add-vipocket-tts-v2` (commit `379a520`, currently 11/12 tasks).
