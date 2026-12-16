# Tasks

## 1. Rust `onas-core` ViPocket-TTS v1 Engine & Kokoro Removal

- [x] 1.1 Update `crates/onas-core/Cargo.toml` to add `vipocket-phonemizer` (`https://github.com/HoaPham98/vipocket-phonemizer`, pinned to a verified commit `rev`) and verify `cargo check -p onas-core` resolves dependencies cleanly.
- [x] 1.2 Remove `crates/onas-core/src/kokoro_g2p.rs` and `crates/onas-core/src/kokoro_onnx.rs`, and add `crates/onas-core/src/vipocket_onnx.rs` implementing `ViPocketOnnxSession` (`vipocket_tts_v1_fp16.onnx`, 24,000 Hz mono PCM, `input`/`input_lengths`/`scales` tensors, 50 ms chunk crossfading, and unit tests for scales validation and crossfading); verify with `cargo test -p onas-core --lib vipocket_onnx`.
- [x] 1.3 Update `crates/onas-core/src/engine.rs`, `api.rs`, and `lib.rs` to replace `KokoroViWeb`/`KokoroViLite` with `LocalTtsEngineKind::ViPocketV1`, add `ViPocketScales` (`noise_scale = 0.667`, `length_scale = 1.0`, `noise_scale_w = 0.45`), update `check_assets_for_engine` to verify `models/vipocket_tts_v1_fp16.onnx` + shared `g2p/sea_g2p.bin`, and verify with `cargo test -p onas-core`.
- [x] 1.4 Regenerate FRB v2 Rust/Dart bindings (`flutter_rust_bridge_codegen generate`) and remove `scripts/stage_kokoro_local.py` + `.gitignore` Kokoro-only entries if obsolete; verify `cargo check -p onas-core` and `dart analyze` (outside sandbox) pass.

## 2. Automatic Asset Download & AppSettings Migration

- [x] 2.1 Update `apps/onas_app/lib/services/tts_asset_manager.dart` to define `ViPocketV1` manifest entry (`onnx/vipocket_tts_v1_fp16.onnx`, `21201948` bytes, SHA-256 `3842a6720ca1b8c25627ed8d0dc0d66bbdedc4c1658ac8fadda8429dca762cee`) sharing `g2p/sea_g2p.bin` in the same root, and support automatic resumable SHA-256-verified downloads for `ViPocketV1` on Windows and Android; verify with `flutter test test/tts_asset_manager_test.dart` (outside sandbox).
- [x] 2.2 Update `apps/onas_app/lib/data/audiobook_repository.dart` to migrate legacy persisted `kokoroViWeb`/`kokoroViLite` `localTtsEngine` values safely to `LocalTtsEngineKind.viPocketV1`, persist `viPocketNoiseScale`, `viPocketLengthScale`, and `viPocketNoiseScaleW` (defaulting to `0.667`, `1.0`, `0.45`), and verify with `flutter test test/audiobook_repository_remote_settings_test.dart` (outside sandbox).

## 3. Flutter Controllers, WAV Cache & `VoicesEngineScreen` UI

- [x] 3.1 Update `apps/onas_app/lib/services/speech_service.dart`, `synthesis_scheduler.dart`, `apps/onas_app/lib/controllers/{tts_controller.dart,chapter_playback_coordinator.dart}`, and `apps/onas_app/lib/main.dart` to wire `LocalTtsEngineKind.viPocketV1`, forward `ViPocketScales` to `onas-core`, namespace `AudioCacheManager` `voiceId` by engine and active `scales`, and pass `24000` Hz `sampleRate` for `ViPocketV1`; regenerate `mockito` mocks and verify with `flutter test test/tts_controller_test.dart` (outside sandbox).
- [x] 3.2 Update `apps/onas_app/lib/screens/voices_engine_screen.dart` to replace both Kokoro engine/voice controls with `ViPocket-TTS v1` selection, automatic download/verify/delete controls, and `noise_scale` / `length_scale` / `noise_scale_w` sliders with a Reset to Recommended Defaults button; run `flutter_a11y_agent` audit and `dart analyze` + `flutter test` (outside sandbox).

## 4. End-to-End Integration & Build Verification

- [x] 4.1 Run full Rust and Flutter test suites (`cargo test -p onas-core`, `dart analyze`, `flutter test` outside sandbox) and verify Windows/Android release build compatibility (`flutter build windows --release` or `flutter build apk --release --target-platform android-arm64`).
- [x] 4.2 Update `knowledge/log.md` with the `ViPocket-TTS-v1` replacement summary and verified benchmark/build metrics.

## Workflow follow-up

- Archive the change after implementation and review requirements are satisfied (`openspec archive replace-kokoro-with-vipocket-tts-v1`).
