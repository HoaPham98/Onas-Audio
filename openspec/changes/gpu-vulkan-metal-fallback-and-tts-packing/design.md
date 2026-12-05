# Design

## Context

See `proposal.md` (`Why`). `audio.cpp` (`src/capi/audiocpp.cpp` and `src/framework/core/backend.cpp`) already accepts `"best"` (`BackendType::BestAvailable` -> `ggml_backend_init_best()`), which selects Vulkan on Windows/Linux/Android and Metal on macOS/iOS and falls back to CPU when no GPU device is available. `crates/onas-core/src/engine.rs` currently hard-codes `"cpu"`.

## Goals / Non-Goals

**Goals:**
- Use `"best"` with explicit `"cpu"` fallback in `crates/onas-core/src/engine.rs` so GPU acceleration works automatically when the bundled `audiocpp` binary and host driver support it, while never failing startup on CPU-only devices.
- Update `apps/onas_app/hook/build.dart` for Windows, Linux, Android (`android-29`), macOS, and iOS prebuilt `audiocpp` resolution (preferring GPU-enabled build directories, falling back to CPU build directories, and honoring `AUDIOCPP_BIN_DIR`).
- Set `minSdk = 29` in `apps/onas_app/android/app/build.gradle.kts` to match `build-vieneu-android-arm64-vulkan`.
- Increase `UtterancePackingConfig` defaults to `minSyllables = 10`, `minChars = 40` (signature `-v3`) and strip outer matching quotes from `speechText` in `SpeechTextConditioner.condition`.

**Non-Goals:**
- Installing Vulkan SDK or compiling `audio.cpp` from source inside `hook/build.dart`.
- Modifying `crates/onas-core` <-> `audio.cpp` C ABI (`>= 0.5.0`).

## Decisions

1. **Two-tier GPU -> CPU fallback (`"best"` then `"cpu"`) in `crates/onas-core/src/engine.rs`**
   - *Rationale*: Even though `ggml_backend_init_best()` picks CPU when no Vulkan/Metal device is registered, an initialized GPU driver can still fail later during `audiocpp_session_create` (e.g., shader compilation or VRAM limits). Extracting `create_session_with_backend(model, backend, threads)` and retrying `"cpu"` if `"best"` returns an error guarantees resilience.

2. **Multi-OS candidate directory resolution in `apps/onas_app/hook/build.dart`**
   - *Rationale*: Check `AUDIOCPP_BIN_DIR` first; otherwise probe OS-specific GPU candidate dirs (`build-vieneu-vulkan`, `build-vieneu-android-arm64-vulkan`, `build-vieneu-linux-vulkan`, `build-vieneu-macos-metal`, `build-vieneu-ios-metal`) before CPU fallbacks (`build-vieneu`, `build-vieneu-android-arm64`, etc.).

3. **Outer quote unwrapping in `SpeechTextConditioner.condition` + signature `-v3`**
   - *Rationale*: Unwrapping matching outer quote pairs (`"..."`, `'...'`, `“...”`, `‘...’`, `«...»`) in `speechText` (looping in case of nested outer quotes) leaves `displayText` untouched for the Reader while preventing TTS prosody glitches. Bumping `UtterancePackingConfig.signature` to `-v3` ensures existing Drift-cached books automatically re-pack with the new `minSyllables = 10` / `minChars = 40` and quote-free `speechText`.

## Risks / Trade-offs

- **[Risk] Windows host currently lacks Vulkan SDK, so Windows `build-vieneu/bin/audiocpp.dll` remains CPU-only until rebuilt with `-DENGINE_ENABLE_VULKAN=ON`** → `hook/build.dart` falls back cleanly to `build-vieneu/bin`, and `onas-core` `"best"` falls back cleanly to CPU on that DLL.
- **[Risk] Existing tests in `utterance_packer_test.dart` or `speech_text_conditioner_test.dart` assert old `minSyllables = 5` / `minChars = 20` / quoted `speechText`** → Update/add unit tests to match the new defaults and quote-unwrapping behavior.
