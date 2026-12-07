# Proposal

## Why

`crates/onas-core` currently hard-codes `backend = "cpu"` when creating the `audiocpp` session even though `audio.cpp` (`neutts` / `vieneu_v3_turbo`) already supports `Vulkan` (Windows/Linux/Android), `Metal` (macOS/iOS), and `"best"` (`BackendType::BestAvailable`) with CPU fallback, and `apps/onas_app/hook/build.dart` only maps Windows CPU and Android arm64 paths. Additionally, `UtterancePackingConfig.minSyllables = 5` produces overly short utterances for dialogue, and sentences wrapped in outer quotes (`"..."`, `'...'`, `“...”`, `‘...’`) still pass quote characters into TTS synthesis.

## What Changes

- **GPU (`Vulkan` / `Metal`) + automatic CPU fallback in `onas-core`**: Update `crates/onas-core/src/engine.rs` to initialize the `audiocpp` streaming session with `"best"` (`BackendType::BestAvailable`) and automatically fall back to `"cpu"` if `"best"` session creation fails on an unsupported GPU/driver.
- **Multi-OS Native Assets bundling & `android-29` alignment**:
  - Update `apps/onas_app/hook/build.dart` to resolve prebuilt `audiocpp` directories per `targetOS` (`windows`, `linux`, `android`, `macos`, `ios`), preferring GPU-enabled (`vulkan` / `metal`) prebuilts when present and falling back to CPU prebuilts (with `AUDIOCPP_BIN_DIR` override).
  - Set `minSdk = 29` in `apps/onas_app/android/app/build.gradle.kts` to match the `android-29` Vulkan build (`build-vieneu-android-arm64-vulkan`).
- **Raise minimum utterance packing thresholds**: Increase `UtterancePackingConfig` defaults in `apps/onas_app/lib/epub/utterance_packer.dart` from `minSyllables = 5, minChars = 20` to `minSyllables = 10, minChars = 40` (keeping `maxClauseChars = 220` and bumping signature to `-v3` so existing books re-pack automatically).
- **Strip outer matching quotes from `speechText`**: Update `SpeechTextConditioner.condition` (`apps/onas_app/lib/epub/speech_text_conditioner.dart`) to unwrap outer matching quotes (`"..."`, `'...'`, `“...”`, `‘...’`, `«...»`) from `speechText` while keeping `displayText` intact for reading.

## Capabilities

### New Capabilities

(None)

### Modified Capabilities

- `local-tts-streaming`: Replace CPU-only session initialization with `"best"` (Vulkan/Metal GPU) plus automatic `"cpu"` fallback.
- `flutter-native-assets-bridge`: Extend prebuilt `audiocpp` resolution across Windows/Linux/Android (Vulkan) and macOS/iOS (Metal) with CPU prebuilt fallback and `android-29` alignment.
- `epub-import-and-parsing`: Raise `UtterancePackingConfig` defaults (`minSyllables = 10`, `minChars = 40`) and strip outer matching quotes from `speechText`.

## Impact

- **Affected code**: `crates/onas-core/src/engine.rs`, `apps/onas_app/hook/build.dart`, `apps/onas_app/android/app/build.gradle.kts`, `apps/onas_app/lib/epub/utterance_packer.dart`, `apps/onas_app/lib/epub/speech_text_conditioner.dart`, plus unit tests (`cargo test`, `flutter test`).
- **Architecture & C ABI**: Aligns with `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/devops/cicd-native-assets.md`. Preserves `audio.cpp` C ABI `>= 0.5.0` without modifying `audio.cpp` C ABI signatures or compiling `audio.cpp` from source inside `hook/build.dart`.
