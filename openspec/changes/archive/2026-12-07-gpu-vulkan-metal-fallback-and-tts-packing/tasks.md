# Tasks

## 1. Rust Core GPU (`"best"`) + CPU Fallback & Multi-OS Native Assets

- [x] 1.1 Update `crates/onas-core/src/engine.rs` to initialize `audiocpp_session_create` with backend `"best"` (`BackendType::BestAvailable`, selecting Vulkan on Windows/Linux/Android and Metal on macOS/iOS) and automatically fall back to `"cpu"` if `"best"` fails; add unit tests covering backend selection/fallback order and verify with `cargo test --manifest-path crates/onas-core/Cargo.toml` (`BypassSandbox: false`).
- [x] 1.2 Update `apps/onas_app/android/app/build.gradle.kts` (`minSdk = 29` for `android-29` Vulkan alignment) and `apps/onas_app/hook/build.dart` to resolve OS-specific GPU (`vulkan`/`metal`) and CPU prebuilt `audiocpp` directories across Windows, Linux, Android, macOS, and iOS; verify with `flutter build apk --debug --target-platform android-arm64` and `flutter build windows --release` (`BypassSandbox: true`).

## 2. TTS Utterance Packing Thresholds & Outer Quote Stripping

- [x] 2.1 Update `SpeechTextConditioner.condition` (`apps/onas_app/lib/epub/speech_text_conditioner.dart`) to unwrap matching outer quotation marks (`"..."`, `'...'`, `“...”`, `‘...’`, `«...»`) from `speechText` while preserving `displayText`, and raise `UtterancePackingConfig` defaults in `apps/onas_app/lib/epub/utterance_packer.dart` to `minSyllables = 10`, `minChars = 40` (bumping signature to `-v3`).
- [x] 2.2 Update/add unit tests in `apps/onas_app/test/epub_import_test.dart` (or `utterance_packer_test.dart` / `audiobook_repository_test.dart`) covering outer quote stripping and `minSyllables = 10` / `minChars = 40` packing; verify with `dart analyze` and `flutter test` (`BypassSandbox: true`).

## 3. Full Verification & Knowledge Log

- [x] 3.1 Run `cargo test --manifest-path crates/onas-core/Cargo.toml` (`BypassSandbox: false`), `dart analyze`, `flutter test`, `flutter build apk --debug --target-platform android-arm64`, and `flutter build windows --release` (`BypassSandbox: true`), and record the GPU fallback & packing update in `knowledge/log.md`.
