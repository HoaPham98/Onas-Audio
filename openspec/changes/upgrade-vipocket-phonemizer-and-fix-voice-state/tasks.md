# Tasks

## 1. Rust Core: `vipocket-phonemizer v0.5.1`, VPRT v1 Router & In-Place Voice Switching (`crates/onas-core`)

- [x] 1.1 Bump `vipocket-phonemizer` from `tag = "v0.4.0"` to `tag = "v0.5.1"` in `crates/onas-core/Cargo.toml` (refreshing `Cargo.lock`) and verify the crate resolves and compiles cleanly with `cargo check --manifest-path crates/onas-core/Cargo.toml`.
- [x] 1.2 Initialize `MicroRouter::from_embedded()` once (via `OnceLock` if `Send + Sync`, otherwise on the synth worker thread) in `crates/onas-core/src/engine.rs` and replace `phonemize_chunks(...)` with `phonemize_chunks_with_router(raw_text, dict, vocab, Some(router))` in `run_vipocket_synthesize_to_wav`. Verify with a Rust unit test that the embedded router loads and handles zero-candidate fast-path and override inputs cleanly.
- [x] 1.3 Track `engine`, `model_path`, and `threads` on `ActiveBackend::ViPocket` in `crates/onas-core/src/engine.rs` so `init_session_on_worker` updates `speaker_id` and `fixed_length_scale` in place when switching `ViPocketV2` voices (`ngoc_huyen <-> thien_tam_duc`) with matching `(engine, model_path, threads)`, while reloading cleanly when any of those differ. Add unit tests for the in-place-reuse predicate and speaker mapping.
- [x] 1.4 Run `cargo test --manifest-path crates/onas-core/Cargo.toml` and confirm all Rust unit tests pass (keeping real-model smoke checks behind `#[ignore]`).

## 2. Dart Scheduler & Controller: Engine/Voice Readiness Parity & `:f3:` Cache Keys (`apps/onas_app`)

- [x] 2.1 Replace the single `_engineKnownReady` boolean in `apps/onas_app/lib/services/synthesis_scheduler.dart` with loaded session state (`engine`, `voiceId`, `assetRoot`, `threads`) plus `invalidateEngineReady()`, so `ensureEngineReady()` and `_runInitJob()` verify `status.activeEngine` and `status.activeVoice` against the requested target and automatically re-initialize on mismatch (and fail cleanly when target assets are missing).
- [x] 2.2 Add unit tests in `apps/onas_app/test/synthesis_scheduler_test.dart` covering mismatched `(engine, voice)` re-initialization, warm reuse when matched, and missing-asset failure after switching engines; verify with `flutter test --no-pub test/synthesis_scheduler_test.dart`.
- [x] 2.3 Update `apps/onas_app/lib/controllers/tts_controller.dart` to:
  - Include `:f3:` in `effectiveLocalCacheVoiceId` for `ViPocketV1` (`vipocket_v1:f3:n..._l..._w...`) and `ViPocketV2` (`vipocket_v2:<voice>:f3:n..._l..._w...`) while leaving `VieNeuV3Turbo` as `'ngoc_huyen'`.
  - Call `initializeEngine(_assetRoot, forceReinit: true)` after `downloadAssets()` succeeds with `allReady == true`.
  - Trigger re-initialization on `setLocalEngine` / `setLocalVoice` whenever target assets are ready even if the prior phase was `synthesizing` or `stopping`, and call `invalidateEngineReady()` when target assets are not ready.
  - Gate `speak()` through `ensureEngineReady()` matching `_localEngine` and `_localVoice` before calling `synthesizeToWav`.
- [x] 2.4 Update/add unit tests in `apps/onas_app/test/tts_controller_test.dart` covering `:f3:` cache keys, auto-init after `downloadAssets()`, re-init when switching voice during `synthesizing`/`stopping`, readiness invalidation when assets are missing, and `speak()` ensuring matching engine/voice; verify with `flutter test --no-pub test/tts_controller_test.dart`.

## 3. Asset Manager: Platform-Scoped Deletion & Verification (`apps/onas_app`)

- [x] 3.1 Update `deleteDownloadedAssets` in `apps/onas_app/lib/services/tts_asset_manager.dart` to delete only the platform-specific model file for `ViPocketV1` (`viPocketModelEntryForPlatform`) and `ViPocketV2` (`viPocketV2ModelEntryForPlatform`), preserving shared `g2p/sea_g2p.bin` and other engines' models (with optional `isMobile` parameter for testing). Also update `downloadMissingAssets` post-download verification to pass an engine-valid `voiceId` (`'ngoc_huyen'` for `ViPocketV2`, `'vipocket_v1'` for `ViPocketV1`).
- [x] 3.2 Add unit tests in `apps/onas_app/test/tts_asset_manager_test.dart` verifying desktop `ViPocketV1` deletion removes only `vipocket_tts_v1_fp32.onnx`, desktop/mobile `ViPocketV2` deletion removes only `vipocket_tts_v2_*.onnx` while preserving `v1` and `sea_g2p.bin`, and `ViPocketV2` post-download validation passes `'ngoc_huyen'`; verify with `flutter test --no-pub test/tts_asset_manager_test.dart`.

## 4. End-to-End Verification & Knowledge Log

- [x] 4.1 Run full static and test verification: `cargo test --manifest-path crates/onas-core/Cargo.toml`, `dart analyze` (in `apps/onas_app`), and `flutter test --no-pub -j 2` (with `ONAS_SKIP_NATIVE_BUILD=1` if native binaries are not prebuilt), confirming zero errors/warnings and all tests pass.
- [x] 4.2 Run a real-model verification check on desktop (`vipocket_tts_v2_fp32.onnx` + `sea_g2p.bin`) or mobile (`vipocket_tts_v2_fp16.onnx`) confirming switching `ViPocketV1` -> `ViPocketV2 / Ngọc Huyền` -> `ViPocketV2 / Thiền Tâm Đức` produces distinct female vs male voices, reuses the ONNX session on v2 speaker toggles, and exercises the `v0.5.1` VPRT v1 router; record findings and updated `NATIVE_HASH` in `knowledge/log.md`.

## Workflow follow-up

- Archive the change with `/opsx-archive` after review and verification (and verify `knowledge/log.md` reflects the completed change).
