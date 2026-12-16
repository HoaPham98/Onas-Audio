# Design

## Context

See [proposal.md](proposal.md) for motivation and scope. Currently, `onas-audio` integrates two experimental Vietnamese Kokoro ONNX models (`KokoroViWeb` and `KokoroViLite`) on Windows and Android using `ort` (`load-dynamic`), custom Rust G2P (`kokoro_g2p.rs`), and manual staging (`scripts/stage_kokoro_local.py`). This design replaces both Kokoro variants with `mahpaoh/ViPocket-TTS-v1` (`vipocket_tts_v1_fp16.onnx`), reuses the existing ONNX Runtime native bundling (`onnxruntime.dll` and `onnxruntime-android:1.22.0`) and `sea_g2p.bin` dictionary, and adds automatic download + UI-configurable `scales`.

Architectural alignment:
- Follows `knowledge/architecture/monorepo-flutter-rust.md`: `onas-core` remains a stateless 1x synthesis & WAV utility engine on a single `SynthWorker` thread; `apps/onas_app` owns Drift `AppSettings`, HTTP downloads (`TtsAssetManager`), and file-based playback/caching.
- Follows `knowledge/devops/cicd-native-assets.md`: `third_party/audio.cpp` and `apps/onas_app/hook/build.dart` native bundling remain unchanged (`VieNeu-TTS v3 Turbo` is untouched).

## Goals / Non-Goals

**Goals:**
- Replace `KokoroViWeb` and `KokoroViLite` cleanly with a single `ViPocketV1` engine (`vipocket_tts_v1_fp16.onnx`, 24,000 Hz mono).
- Use the upstream `vipocket-phonemizer` Rust crate with the shared `sea_g2p.bin` (`v0.11.0`) dictionary so Vietnamese, English, and bilingual G2P match the model's exact 84-token IPA vocabulary.
- Support automatic resumable SHA-256-verified download of `vipocket_tts_v1_fp16.onnx` via `TtsAssetManager` (Windows WinHTTP + Android/standard HTTP), sharing `sea_g2p.bin` with `VieNeuV3Turbo`.
- Expose `noise_scale` (default `0.667`), `length_scale` (default `1.0`), and `noise_scale_w` (default `0.45`) in `VoicesEngineScreen` and persist them in `AppSettings`.
- Maintain collision-free `AudioCacheManager` keys and safe migration from legacy `kokoroViWeb`/`kokoroViLite` persisted settings.

**Non-Goals:**
- Supporting `vipocket_tts_v1_int8_fp16.onnx` or `vipocket_tts_v1_fp32.onnx` (only `fp16` is included).
- Adding ONNX Runtime bundling for iOS or macOS (remains Windows + Android only for `ViPocketV1`, matching the existing `ort` target matrix).
- Modifying `third_party/audio.cpp` or the `audio.cpp` C ABI.

## Decisions

### 1. Rust Engine & Phonemizer (`crates/onas-core`)
- **Decision**: Add `vipocket-phonemizer = { git = "https://github.com/HoaPham98/vipocket-phonemizer" }` in `crates/onas-core/Cargo.toml` and replace `kokoro_g2p.rs` + `kokoro_onnx.rs` with `vipocket_onnx.rs`.
- **Rationale**: `vipocket-phonemizer` is the official 1:1 Rust frontend (`66/66` golden parity) for `mahpaoh/ViPocket-TTS-v1` and reads the exact `sea_g2p.bin` (`v0.11.0`) file already downloaded for `VieNeu-TTS v3 Turbo`.
- **ONNX Contract**: `vipocket_onnx.rs` loads `vipocket_tts_v1_fp16.onnx` via `ort` (`load-dynamic`), iterates over chunks from `vipocket_phonemizer::phonemize_chunks`, runs inference with:
  - `input`: `int64` `[1, T]`
  - `input_lengths`: `int64` `[1]`
  - `scales`: `float32` `[3]` = `[noise_scale, length_scale, noise_scale_w]`
  - `output`: `float32` 24 kHz mono samples
  and crossfades multi-chunk outputs (`50 ms` = `1,200` samples at `24,000 Hz`) before atomic WAV writing.
- **Scales Passing**: Rather than requiring full session re-initialization whenever a user adjusts a slider, `ViPocketScales` can be passed on `synthesize_to_wav` (or `synthesize_to_wav_with_options` / stored in `EngineManager` via an atomic/mutex `ViPocketScales` updated from `set_vipocket_scales` or `init_engine_with_options`). Passing/updating scales without reloading the ONNX model keeps slider tuning instantaneous.

### 2. Asset Root & Shared `sea_g2p.bin` (`TtsAssetManager`)
- **Decision**: Store `vipocket_tts_v1_fp16.onnx` under `<root>/models/vipocket_tts_v1_fp16.onnx` in the existing `TtsAssetManager` root (`assets/vieneu` or `ApplicationSupportDirectory/vieneu`, or a unified `tts_assets` check that resolves `g2p/sea_g2p.bin` from the shared root).
- **Rationale**: `VieNeuV3Turbo` already stores `g2p/sea_g2p.bin` at `<root>/g2p/sea_g2p.bin`. Keeping `vipocket_tts_v1_fp16.onnx` in the same root (`<root>/models/vipocket_tts_v1_fp16.onnx`) avoids duplicating the 62.8 MB `sea_g2p.bin` file on disk and lets `TtsAssetManager.downloadAssetsForEngine(LocalTtsEngineKind.viPocketV1)` download only `vipocket_tts_v1_fp16.onnx` (20.22 MB) if `sea_g2p.bin` is already present.
- **Alternative Considered**: Keeping a separate `assets/kokoro` / `assets/vipocket` directory with its own copy of `sea_g2p.bin`. Rejected because duplicating 62.8 MB on mobile devices wastes storage and download bandwidth.

### 3. Flutter `AppSettings`, UI Sliders, and WAV Cache Isolation
- **Decision**:
  - Replace `LocalTtsEngineKind.kokoroViWeb` & `kokoroViLite` with `LocalTtsEngineKind.viPocketV1`.
  - In `AudiobookRepository` (`AppSettings`), map any legacy stored `'kokoroViWeb'` or `'kokoroViLite'` string to `LocalTtsEngineKind.viPocketV1` on read.
  - Persist `viPocketNoiseScale` (default `0.667`, range `0.0–1.5`), `viPocketLengthScale` (default `1.0`, range `0.5–2.0`), and `viPocketNoiseScaleW` (default `0.45`, range `0.0–1.5`) in `AppSettings`, with a "Reset to Recommended" button in `VoicesEngineScreen`.
  - Namespace `AudioCacheManager` `voiceId` as `vipocket_v1:n${noise}_l${length}_w${noiseW}` (formatted to 3 decimals, e.g. `vipocket_v1:n0.667_l1.000_w0.450`) so adjusting `scales` automatically avoids stale cached WAVs while preserving A/B comparison across `VieNeuV3Turbo` (`ngoc_huyen`) and `ViPocketV1`.

## Risks / Trade-offs

- **Git dependency on `vipocket-phonemizer`**: `Cargo.toml` pulls `vipocket-phonemizer` from GitHub. -> Mitigation: Pin a specific commit `rev` in `Cargo.toml` once verified so `Cargo.lock` and CI native-cache hashes (`scripts/native_hash.py`) remain deterministic.
- **FP16 ONNX model on older ARM64/x64 CPUs**: `vipocket_tts_v1_fp16.onnx` uses FP16 weights with FP32 compute. -> Mitigation: Model card explicitly validates ARM64/mobile safety and `ort` `1.22.0` handles FP16 weight dequantization cleanly on both Windows x64 and Android arm64.
- **Cache growth when tuning `scales`**: Including `scales` in `voiceId` creates separate cache entries per scale combination. -> Mitigation: Existing 500 MB LRU `AudioCacheManager` eviction already bounds disk usage.
