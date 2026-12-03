# Proposal

## Why

We want to validate local, low-latency streaming Vietnamese/English text-to-speech on-device using `audio.cpp`'s newly added `vieneu_v3_turbo` streaming support inside a cross-platform Tauri 2 application architecture (Windows-first PoC, structured so Android and iOS can later reuse the exact same in-process Rust + C ABI core). Specifically, the PoC targets the mobile-friendly Q8_0 GGUF model (`vieneu-v3-turbo-q8_0.gguf`, 188 MB) and the updated Ngọc Huyền preset voice from VieNeu-TTS PR #234 (which recalculates `speaker.emb` to fix short-sentence repetition reported in issue #219), while verifying real-time Time-To-First-Audio (TTFA) and playback smoothness.

## What Changes

- **Extend `audio.cpp` C ABI for real-time TTS streaming callbacks**: Add `audiocpp_stream_set_event_callback` to `include/audiocpp.h`, `src/capi/audiocpp.cpp`, `src/capi/audiocpp.map`, and `src/capi/audiocpp.symbols` so synchronous `StreamingTtsSessionBase` families (`vieneu_v3_turbo`) deliver 80 ms stereo 48 kHz PCM frames (and pause padding) incrementally over FFI while `audiocpp_stream_start` executes, instead of buffering until utterance completion.
- **Create a Windows-first Tauri 2 PoC application in `onas-audio`**:
  - Embed `libaudiocpp` (`-DAUDIOCPP_MODELS=vieneu_v3_turbo -DAUDIOCPP_BUILD_C_API=ON`) in-process via Rust FFI rather than spawning an HTTP sidecar process, keeping the session warm and maintaining architectural parity with future iOS/Android targets.
  - Integrate the `sea-g2p` Rust crate directly in the Tauri Rust backend (with `sea_g2p.bin`) to convert raw Vietnamese/English text into SEA-G2P phonemes before invoking `audio.cpp`.
  - Stream emitted 80 ms PCM frames through a lock-free ring buffer directly into native Rust audio output (`cpal`) with live telemetry (TTFA, RTF, frame count, audio duration, underrun count).
- **Local asset setup & verification for Q8_0 + Ngọc Huyền (PR #234)**: Provide a deterministic asset layout and helper script/check for `vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, and `voices/ngoc_huyen/{ref_codes.txt,speaker.emb.txt}` reflecting the PR #234 fix.
- **Minimal PoC desktop UI**: Provide controls to configure/verify local assets, input text or run built-in presets (including PR #234 / issue #219 short-sentence regression cases like `"Hành lý."` and multi-sentence paragraphs), trigger Speak/Stop, and inspect live streaming metrics.

## Capabilities

### New Capabilities

- `audiocpp-stream-capi`: Exposes a C ABI stream event callback (`audiocpp_stream_set_event_callback`) on `audiocpp_session` so synchronous `StreamingTtsSessionBase` models emit real-time audio frame events across FFI without modifying existing pull-based callers.
- `local-tts-streaming`: Provides in-process Rust TTS orchestration combining `sea-g2p` phonemization, warm `vieneu_v3_turbo` Q8_0 GGUF streaming over `audiocpp` FFI, lock-free ring-buffer playback via `cpal`, stop/flush handling, and streaming latency/RTF telemetry.
- `poc-desktop-ui`: Provides a Windows PoC interface for local asset configuration/verification, free-text and PR #234 preset synthesis, playback controls, and live streaming metrics display.

### Modified Capabilities

<!-- None: onas-audio is a greenfield repository with no existing OpenSpec capabilities. -->

## Impact

- **`D:\projects\audio.cpp`**: Minor additive change to the C ABI (`include/audiocpp.h`, `src/capi/audiocpp.cpp`, `src/capi/audiocpp.map`, `src/capi/audiocpp.symbols`, and C API tests) plus building `audiocpp.dll` / `audiocpp.lib` with `AUDIOCPP_MODELS=vieneu_v3_turbo` and `AUDIOCPP_BUILD_C_API=ON`.
- **`D:\projects\onas-audio`**: New Tauri 2 + Vite TypeScript desktop PoC (`src-tauri/`, `src/`, `scripts/`) depending on Rust crates (`tauri`, `cpal`, `ringbuf`, `sea-g2p`, `serde`, `thiserror`) and local model/voice/dictionary assets (~238 MB total).
- **Non-Goals for this PoC**: Android NDK and iOS/Xcode cross-compilation toolchains, on-device voice enrollment UI (CAM++ speaker encoder), and production installer/auto-updater packaging are explicitly deferred; however, the in-process FFI + native Rust audio design avoids desktop-only assumptions (such as sidecar child processes or WebView audio worklets) so mobile targets can adopt it later.
