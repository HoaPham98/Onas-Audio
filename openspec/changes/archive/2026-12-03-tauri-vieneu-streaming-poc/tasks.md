# Tasks

## 1. `audio.cpp` C API Streaming Callback & Build

- [x] 1.1 Declare `audiocpp_stream_event_callback` and `audiocpp_stream_set_event_callback` in `D:\projects\audio.cpp\include\audiocpp.h` and bump `AUDIOCPP_ABI_VERSION_MINOR` to `5`; verify header compiles cleanly as C (`tests/capi/path_test.c`)
- [x] 1.2 Implement `audiocpp_stream_set_event_callback` in `D:\projects\audio.cpp\src\capi\audiocpp.cpp` (register/clear `session->streaming().set_stream_event_sink(...)`, reject NULL or non-streaming sessions with `AUDIOCPP_ERR_INVALID_ARGUMENT`) and add the symbol to `src/capi/audiocpp.map` and `src/capi/audiocpp.symbols`; verify `audiocpp_c_api_exports` and `audiocpp_c_api_path_test` pass
- [x] 1.3 Add a C API unit test in `D:\projects\audio.cpp` verifying `audiocpp_stream_set_event_callback` registration, NULL clearing, invalid-session error status, and incremental event callback delivery; verify the new C API test target passes
- [x] 1.4 Configure and build `D:\projects\audio.cpp\build-vieneu` in Release with `-DAUDIOCPP_MODELS=vieneu_v3_turbo -DAUDIOCPP_BUILD_C_API=ON`; verify `audiocpp.dll` and `audiocpp.lib` are produced and export `audiocpp_stream_set_event_callback`

## 2. Model, Dictionary & Ngọc Huyền (PR #234) Voice Assets

- [x] 2.1 Create an asset fetch/verification script in `D:\projects\onas-audio\scripts\` to download `vieneu-v3-turbo-q8_0.gguf` and `sea_g2p.bin` from HuggingFace (`pnnbao-ump/VieNeu-TTS-v3-Turbo` / `sea-g2p`) into the local asset root (`models/`, `g2p/`) and verify non-empty files exist
- [x] 2.2 Fetch and verify Ngọc Huyền's `ref_codes.txt` and PR #234 updated `speaker.emb.txt` under `voices/ngoc_huyen/` (checking PR #234 source vs HF `gguf/voices/` so the updated embedding is used); verify `speaker.emb.txt` parses as 192 valid finite floats and `ref_codes.txt` contains 16-column integer frames

## 3. Tauri 2 Project Scaffold & Rust Engine Core

- [x] 3.1 Initialize a Tauri 2 + Vite (Vanilla TypeScript) project in `D:\projects\onas-audio` (`package.json`, `vite.config.ts`, `src/`, `src-tauri/`) with `cpal`, `ringbuf`, `sea-g2p`, `serde`, `serde_json`, and `thiserror`; verify `cargo check` and `npm run build` succeed on the empty scaffold
- [x] 3.2 Add Rust FFI bindings and `src-tauri/build.rs` linkage/DLL copy rules pointing to `D:\projects\audio.cpp\include\audiocpp.h` and `D:\projects\audio.cpp\build-vieneu` (`audiocpp.lib` / `audiocpp.dll`); verify `cargo test` runs an ABI version smoke check (`audiocpp_abi_version()` major == 0, minor >= 5)
- [x] 3.3 Implement Rust `sea-g2p` frontend wrapper loading `sea_g2p.bin` and converting Vietnamese/English raw text to SEA-G2P phonemes; verify with a Rust unit test on Vietnamese text, numbers, and `"Hành lý."`
- [x] 3.4 Implement `cpal` + `ringbuf` native audio player supporting 48 kHz stereo `f32` playback, host sample-rate/channel adaptation when the Windows device differs from 48 kHz stereo, immediate `flush/silence` on stop, and underrun counting; verify `cargo test` covers ring-buffer push/drain/flush and resampler behavior
- [x] 3.5 Implement the dedicated single-worker TTS engine manager owning `audiocpp_registry`, `audiocpp_model`, and `audiocpp_session` (`vieneu_v3_turbo`, `"tts"`, `"streaming"`, CPU backend), registering `audiocpp_stream_set_event_callback` to push 80 ms PCM frames into the `cpal` ring buffer and emit live telemetry events (`ttfa_ms`, `frames`, `audio_duration_s`, `elapsed_s`, `rtf`, `underruns`)
- [x] 3.6 Expose Tauri IPC commands (`check_assets`, `init_engine`, `speak`, `stop`, `get_status`) and structured error reporting to the WebView; verify `cargo check` and `cargo test` pass with zero warnings/errors

## 4. Minimal PoC Frontend

- [x] 4.1 Build the local asset configuration & readiness panel in `src/` showing asset root input, per-file validation status (`vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, `ngoc_huyen` voice files), CPU thread selector, and `Initialize Engine` button; verify missing files disable `Speak` and display actionable status
- [x] 4.2 Build the synthesis panel with editable text input, `Speak` / `Stop` controls, and one-click presets including issue #219 / PR #234 short-sentence cases (e.g. `"Hành lý."`, `"Xin chào."`, `"Được."`) and a multi-sentence Vietnamese/English paragraph; verify presets populate input and trigger IPC commands cleanly
- [x] 4.3 Build the live metrics & log panel subscribing to backend Tauri events to render TTFA (ms), emitted 80 ms frame count, audio duration (s), elapsed time (s), RTF, underrun count, and engine status/errors; verify TypeScript compiles with `npm run build`

## 5. Windows End-to-End Verification

- [x] 5.1 Launch the Tauri 2 PoC on Windows (`tauri dev` or built binary), initialize `vieneu-v3-turbo-q8_0.gguf` with Ngọc Huyền (PR #234), and verify warm session reuse across consecutive requests without model reload
- [x] 5.2 Run the PR #234 short-sentence presets (including `"Hành lý."`) and verify audibly and via frame count / duration that short sentences do not repeat
- [x] 5.3 Run a multi-sentence paragraph test, record TTFA, RTF, frame count, and underruns, verify audible incremental streaming before generation finishes, and verify clicking `Stop` immediately silences playback
