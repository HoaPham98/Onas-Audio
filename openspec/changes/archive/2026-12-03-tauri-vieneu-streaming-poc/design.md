# Design

## Context

See `proposal.md` for motivation and scope. Grounded in the current repositories:

- **`D:\projects\audio.cpp`**:
  - Already has a local `vieneu_v3_turbo` streaming implementation (`VieNeuTTSSession` inherits `StreamingTtsSessionBase` in `include/engine/framework/runtime/streaming_tts_session.h` and `src/community_models/vieneu_v3_turbo/session.cpp`).
  - `VieNeuTTSSession::generate_stream` decodes each 80 ms RVQ frame (3,840 stereo samples at 48 kHz) incrementally and emits `StreamEvent`s via `stream_event_sink()`, plus seam pause silence via `StreamingPauseTracker`.
  - However, `include/audiocpp.h` (currently ABI `0.4.0`) only exposes pull-based `audiocpp_stream_start` + `audiocpp_stream_next_event` and does **not** expose `set_stream_event_sink()`. Because `StreamingTtsSessionBase::start_stream()` runs synchronously and pushes frames through `stream_event_sink()`, calling `audiocpp_stream_start()` without a registered C callback blocks until the whole utterance finishes with no incremental output.
  - `D:\projects\audio.cpp\build-vieneu` currently builds CLI/tests with `AUDIOCPP_MODELS=vieneu_v3_turbo` and `AUDIOCPP_BUILD_C_API=OFF`.
- **`D:\projects\onas-audio`**:
  - Greenfield repository initialized with OpenSpec (`schema: spec-driven`).
  - Target platform for this PoC is Windows x64 first, while keeping the architecture compatible with Android/iOS (`Tauri 2` + in-process Rust FFI + native Rust audio).

## Goals / Non-Goals

**Goals:**
- Expose `audiocpp_stream_set_event_callback` in `audio.cpp`'s C ABI (ABI `0.5.0`) so `vieneu_v3_turbo` streams 80 ms stereo 48 kHz frames in real time across Rust FFI.
- Build a Windows Tauri 2 PoC app (`onas-audio`) that keeps a single `vieneu_v3_turbo` Q8_0 GGUF session warm in-process, phonemizes raw Vietnamese/English text in Rust via `sea-g2p`, and plays audio via `cpal` + lock-free ring buffer.
- Validate the updated Ngọc Huyền preset voice from VieNeu-TTS PR #234 (short-sentence regression cases from issue #219) and measure real-time TTFA, RTF, and buffer underruns.

**Non-Goals:**
- Android NDK / iOS Xcode build toolchains and mobile UI layouts (deferred until after Windows PoC metrics and voice quality are validated).
- Mid-utterance C++ talker cancellation inside `audio.cpp` (unless needed later as a follow-up; Stop immediately flushes/mutes the audio ring buffer).
- Voice cloning / CAM++ speaker encoder UI or production installer packaging.

## Architecture & Dataflow

```text
+-------------------------------------------------------------------+
|               Tauri 2 WebView (Vite + Vanilla TS)                 |
|  [Asset Root + Verify]  [Text / PR#234 Presets]  [Speak / Stop]   |
|  [Live Metrics: TTFA, RTF, Frames, Duration, Underruns]           |
+-----------------------------+-------------------------------------+
                              | Tauri IPC commands + events
                              v
+-------------------------------------------------------------------+
|                   Tauri 2 Backend (Rust: src-tauri)               |
|                                                                   |
|  1. Text Frontend: sea-g2p crate + sea_g2p.bin                    |
|     raw VI/EN text ---> SEA-G2P phonemes                          |
|                                                                   |
|  2. Single Dedicated Engine Worker Thread (owns audiocpp handles) |
|     - audiocpp_registry / audiocpp_model / audiocpp_session       |
|     - audiocpp_stream_set_event_callback(session, on_frame, ctx)  |
|     - audiocpp_stream_start(session, request)                     |
|           |                                                       |
|           +---> on_frame (every 80ms: 3,840 stereo f32 @ 48kHz)   |
|                    |                         |                    |
|                    v                         v                    |
|         [Lock-free ringbuf]        [Tauri Event: ttfa/progress]   |
|                    |                                              |
|                    v                                              |
|  3. Native Audio Output (cpal OutputStream, adaptive rate/ch)     |
|     drains ringbuf (or emits silence on stop/underrun) -> Speaker |
+-------------------------------------------------------------------+
```

## Decisions

### 1. In-process `libaudiocpp` FFI over HTTP sidecar (`audiocpp_server`)
- **Decision**: Embed `audiocpp.dll` / `libaudiocpp` in-process via Rust FFI (`extern "C"` bindings to `include/audiocpp.h`), built minimally with `-DAUDIOCPP_MODELS=vieneu_v3_turbo -DAUDIOCPP_BUILD_C_API=ON`.
- **Rationale**: iOS forbids spawning child processes (sidecars), and Android/iOS benefit from avoiding local HTTP/SSE serialization overhead while keeping a single warm `audiocpp_session` and `voice_prompt_cache` in memory.
- **Alternatives considered**: Running `audiocpp_server.exe` as a Tauri sidecar and consuming `/v1/audio/speech` SSE. Rejected because it does not translate to iOS and adds HTTP framing/process-supervision complexity.

### 2. Add `audiocpp_stream_set_event_callback` to `audio.cpp` C ABI (ABI `0.5.0`)
- **Decision**: Add `typedef void (*audiocpp_stream_event_callback)(const audiocpp_event * event, void * user_data);` and `audiocpp_stream_set_event_callback(audiocpp_session * session, audiocpp_stream_event_callback callback, void * user_data)` in `include/audiocpp.h` and `src/capi/audiocpp.cpp`, mirroring the existing `audiocpp_log_set` callback pattern, and export it in `src/capi/audiocpp.map` and `src/capi/audiocpp.symbols`. Bump `AUDIOCPP_ABI_VERSION_MINOR` from `4` to `5`.
- **Rationale**: `StreamingTtsSessionBase` pushes frames synchronously through `stream_event_sink()` during `start_stream()`. Exposing `set_stream_event_sink` via C ABI delivers each 80 ms frame directly to Rust without polling or buffering the whole utterance, while keeping all existing pull-based functions unchanged.
- **Alternatives considered**: Converting `VieNeuTTSSession` into an async producer thread inside C++ that queues into `next_stream_event()`. Rejected as far more invasive to `audio.cpp` runtime lifetime/locking than exposing the sink already designed for `StreamingTtsSessionBase`.

### 3. Direct Rust `sea-g2p` crate integration instead of dynamic `sea_g2p_rs.dll`
- **Decision**: Add `sea-g2p` directly as a Cargo dependency in `src-tauri/Cargo.toml`, load `sea_g2p.bin` in Rust, and pass the resulting phoneme string to `audiocpp_request_set_text(req, phonemes, NULL)` (leaving `vieneu_v3_turbo.g2p_dict_file` unset).
- **Rationale**: Since Tauri's backend is already Rust, linking `sea-g2p` natively eliminates building/distributing a second C-ABI DLL (`sea_g2p_rs.dll`) across Windows/Android/iOS. As verified in `src/community_models/vieneu_v3_turbo/session.cpp`, `split_phoneme_chunks()` and `StreamingPauseTracker` operate on the phoneme string passed in `text_input->text`, so passing Rust-phonemized text preserves `audio.cpp`'s chunking and pause logic unchanged.
- **Alternatives considered**: Building `sea_g2p_rs.dll` from `pnnbao97/sea-g2p` with `--features capi` and letting C++ load it via `vieneu_v3_turbo.g2p_dict_file`. Rejected to avoid duplicate cross-platform shared-library packaging.

### 4. Native Rust audio playback via `cpal` + lock-free `ringbuf`
- **Decision**: Use `ringbuf` (single-producer/single-consumer lock-free ring buffer) fed by the C++ frame callback and drained by a `cpal` audio output stream. If the Windows WASAPI default device negotiates a sample rate != 48,000 Hz or channels != 2, adapt/resample in the producer or callback path.
- **Rationale**: Zero IPC audio serialization overhead, lowest possible TTFA, real-time-safe audio callback (no mutex locks or allocations on the audio thread), and direct portability to Android (Oboe/AAudio via `cpal`) and iOS (CoreAudio via `cpal`).
- **Alternatives considered**: Streaming PCM bytes to the WebView over Tauri `Channel` and playing via `AudioWorklet`. Rejected per user preference for Native Rust and because WebView audio does not behave well in mobile background playback.

### 5. Local asset layout and PR #234 Ngọc Huyền verification
- **Decision**: Standardize a configurable local asset root (defaulting to `<app_data_or_repo>/assets/vieneu/`) containing:
  - `models/vieneu-v3-turbo-q8_0.gguf`
  - `g2p/sea_g2p.bin`
  - `voices/ngoc_huyen/ref_codes.txt`
  - `voices/ngoc_huyen/speaker.emb.txt` (updated from PR #234)
  Provide a PowerShell/Python helper script in `scripts/` to download the Q8_0 GGUF and `sea_g2p.bin` from HuggingFace (`pnnbao-ump/VieNeu-TTS-v3-Turbo`), fetch Ngọc Huyền's updated `speaker.emb.txt` / `ref_codes.txt` (checking PR #234 / `pnnbao97/VieNeu-TTS` if HF `gguf/voices/` lags), and verify that `speaker.emb.txt` contains 192 valid floats.
- **Rationale**: Decouples ~238 MB of model/dict binaries from git while guaranteeing reproducible verification of the PR #234 fix.

### 6. Minimal Vite + Vanilla TypeScript frontend
- **Decision**: Scaffold the frontend with Vite + Vanilla TypeScript (no heavy UI framework).
- **Rationale**: The PoC only needs an asset checker, text input, PR #234 presets, Speak/Stop buttons, and a live metrics readout; Vanilla TS keeps build times and bundle footprint minimal.

## Risks / Trade-offs

- **`audiocpp_session` is not thread-safe** -> **Mitigation**: Own `audiocpp_registry`, `audiocpp_model`, and `audiocpp_session` on one dedicated long-lived Rust worker thread communicating over an MPSC command channel; serialize all `init_engine` and `speak` calls through that worker.
- **No mid-utterance abort in `audio.cpp` `talker`** -> **Mitigation**: `stop` sets an atomic `muted/cancelled` flag checked by the Rust `on_frame` callback and immediately flushes the `ringbuf` so speaker output stops instantaneously. The UI remains in `Stopping` until the current chunk finishes (or we can add a cooperative cancel check in `audio.cpp` as a clean follow-up if long-paragraph stops feel sluggish).
- **Windows audio device format mismatch (e.g., 44.1 kHz WASAPI shared mode)** -> **Mitigation**: Explicitly request 48 kHz stereo `f32` from `cpal` first; if the host device enforces another rate (e.g., 44.1 kHz) or channel count, apply a lightweight linear resampler / channel mapper when pushing samples into the ring buffer.
- **HF voice repo vs PR #234 sync lag** -> **Mitigation**: The asset script checks and documents the exact source for PR #234's updated `ngoc_huyen` `speaker.emb.txt` (and supports converting/verifying from `pnnbao97/VieNeu-TTS` PR #234 if `pnnbao-ump/VieNeu-TTS-v3-Turbo` `gguf/voices/` has not yet been updated).
- **Future mobile RAM constraints** -> **Mitigation**: Expose `vieneu_v3_turbo` session options (`mem_saver`, `talker_constant_context_mb`, `speech_decoder_constant_context_mb`, `threads`) in the Rust engine config struct with sensible desktop defaults and mobile-ready overrides.
