---
type: Engine Integration
title: VieNeu-TTS v3 Turbo & audio.cpp C ABI Integration
description: In-process C ABI streaming contract, SEA-G2P Rust integration, Q8_0 model, and Ngoc Huyen PR #234 voice configuration.
tags: [audio.cpp, vieneu, capi, sea-g2p, gguf, q8_0, ngoc-huyen]
timestamp: 2026-12-03T08:46:00+07:00
status: stable
resource: https://huggingface.co/pnnbao-ump/VieNeu-TTS-v3-Turbo/blob/main/gguf/vieneu-v3-turbo-q8_0.gguf
---

# VieNeu-TTS v3 Turbo & `audio.cpp` C ABI Integration

## Why In-Process C ABI (`libaudiocpp`)
- iOS forbids spawning child processes (so `audiocpp_server` sidecar cannot be used on iOS).
- Embedding `libaudiocpp` in-process keeps `audiocpp_model`, `audiocpp_session`, and `voice_prompt_cache` warm in memory across consecutive requests.
- Build `audio.cpp` minimally with `-DAUDIOCPP_MODELS=vieneu_v3_turbo` and `-DAUDIOCPP_BUILD_C_API=ON` (or `-DAUDIOCPP_BUILD_C_API_STATIC=ON` for iOS).

## Push-Based Streaming Callback (ABI `0.5.0`)
- `VieNeuTTSSession` inherits `StreamingTtsSessionBase`, which executes `generate_stream()` synchronously inside `start_stream()` and emits each 80 ms frame (3,840 stereo `f32` samples at 48 kHz) via `stream_event_sink()`.
- `audiocpp.h` (`0.5.0`) exposes:
  - `audiocpp_stream_set_event_callback(session, callback, user_data)`
- Contract:
  - Pass non-NULL callback before `audiocpp_stream_start(session, req)` to receive incremental frames in real time; pass `NULL` to clear.
  - Rejects `NULL` session (`AUDIOCPP_ERR_INVALID_ARGUMENT`) and offline sessions (`AUDIOCPP_ERR_NOT_AVAILABLE`).
  - The `audiocpp_event *` passed to the callback is **borrowed** for the duration of the callback invocation; copy PCM samples immediately and do not call `audiocpp_event_free()`.
  - `audiocpp_stream_finish(session, &result)` still works after `audiocpp_stream_start` returns.

## SEA-G2P Phonemization in Rust
- Instead of building/loading `sea_g2p_rs.dll` dynamically from C++, `onas-core` links `sea-g2p-rs` (`v0.11.0`, `default-features = false` to drop PyO3) directly in Cargo.
- Pipeline matching `audio.cpp`'s `TextFrontend`:
  1. `Normalizer::new("vi", Some(dict_path)).normalize(input, true)`
  2. `G2PEngine::new(dict_path).phonemize(&normalized)`
  3. Pass the resulting phoneme string to `audiocpp_request_set_text(req, phonemes, NULL)` so `audio.cpp`'s `split_phoneme_chunks()` and `StreamingPauseTracker` continue to operate identically.

## Model & Voice Assets (~239 MB total, fetched at runtime)
1. **Model**: `vieneu-v3-turbo-q8_0.gguf` (179.2 MB) — Q8_0 matmuls, bf16 norms/embeddings, f16 MOSS-Audio-Tokenizer-Nano codec.
2. **G2P Dictionary**: `sea_g2p.bin` (59.9 MB) from `pnnbao97/sea-g2p` releases (`v0.11.0`).
3. **Ngọc Huyền Voice (PR #234)**:
   - `ref_codes.txt`: 63 frames × 16 integers.
   - `speaker.emb.txt`: 192 comma-separated finite floats from `pnnbao97/VieNeu-TTS` PR #234 (`34b1d4495aace58fd5caed6ca36146396129ec2d`) fixing short-sentence repetition (issue #219).
   - Bound on every request via `reference_codes_file` and `speaker_embedding_file`.

## Related
- [[monorepo-flutter-rust]]
- [[cicd-native-assets]]
