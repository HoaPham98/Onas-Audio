# Design

## Context

See `proposal.md` for motivation and scope.

Inspection of `https://huggingface.co/mahpaoh/ViPocket-TTS-v2` (`README.md`, `config.json`, `vocab.json`, `tree/main/onnx`) confirmed:
- The acoustic model (**Matcha-TTS**, 4-step OT-CFM 1D U-Net with speaker-conditioned encoder) and vocoder (**Vocos-512**, 24 kHz) are **fused into a single end-to-end ONNX graph** (Opset 17, 0 forbidden ops).
- Exact ONNX inputs: `input` (`int64[batch, phonemes]`), `input_lengths` (`int64[batch]`), `sid` (`int64[batch]`), `scales` (`float32[3]`).
- Exact ONNX output: `output` (`float32[batch, 1, samples]`) at `24,000 Hz` mono.
- Frontend/vocab matches v1 exactly: `vipocket-phonemizer v0.4.0` (already pinned in `crates/onas-core/Cargo.toml`) and shared `sea_g2p.bin`.
- Two embedded speakers: `sid = 0` (`ngoc_huyen`, default `length_scale = 1.00`), `sid = 1` (`thien_tam_duc`, default `length_scale = 0.85`).
- Alignment with `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/devops/cicd-native-assets.md`: no changes to `audio.cpp`, C ABI, or `hook/build.dart`.

## Goals / Non-Goals

**Goals:**
- Support `ViPocketV1` and `ViPocketV2` side-by-side for A/B verification on both desktop and mobile.
- Reuse `ViPocketOnnxSession`, `vipocket-phonemizer`, `sea_g2p.bin`, crossfade, and `AtomicWavWriter` with minimal diff.
- Lock `length_scale` per engine/voice (`v1 = 1.0`, `v2/ngoc_huyen = 1.0`, `v2/thien_tam_duc = 0.85`) while keeping `noise_scale` and `noise_scale_w` adjustable.
- Keep desktop on FP32 and mobile on FP16 for `ViPocketV2` (matching `ViPocketV1`).

**Non-Goals:**
- Removing or deprecating `ViPocketV1` or `VieNeuV3Turbo`.
- Adding runtime `n_timesteps` configuration (4-step OT-CFM is fixed in the exported ONNX graph).
- Changing `audio.cpp`, C ABI, or `hook/build.dart`.

## Decisions

### 1. Add `LocalTtsEngineKind::ViPocketV2` enum variant (vs overloading `ViPocketV1`)
- **Decision:** Add a dedicated `ViPocketV2` variant to `LocalTtsEngineKind` in `crates/onas-core/src/engine.rs` and regenerate FRB v2 Dart bindings.
- **Rationale:** Asset checking, platform model filename selection, cache keying, and UI chips all dispatch cleanly on `LocalTtsEngineKind`. Keeping v1 and v2 distinct avoids muddling model identity with voice identity and guarantees zero regression to v1.
- **Alternative considered:** Folding v2 voices into `ViPocketV1` and mapping `voice_id` to different ONNX files. Rejected because it complicates `TtsAssetManager` readiness gating and confuses engine vs voice semantics in UI/cache.

### 2. Optional `sid: Option<i64>` on `ViPocketOnnxSession`
- **Decision:** Store `speaker_id: Option<i64>` on `ActiveBackend::ViPocket` (or pass `sid: Option<i64>` into `ViPocketOnnxSession::synthesize_chunks_to_wav`). When `Some(sid)`, attach `"sid" => Tensor::from_array(([1usize], vec![sid]))` to `ort::inputs!`. When `None` (v1), pass the original 3-input map.
- **Rationale:** Both v1 and v2 share identical tokenization, `scales`, `output` extraction, crossfade, and WAV writing. A single conditional input keeps `vipocket_onnx.rs` concise without duplicating the session wrapper.

### 3. Locked `length_scale` enforced in both Flutter UI/controller and Rust backend
- **Decision:**
  - Define a pure helper mapping `(LocalTtsEngineKind, voice_id)` to `(Option<i64> sid, f32 fixed_length_scale)`:
    - `(ViPocketV1, _)` -> `(None, 1.0)`
    - `(ViPocketV2, "ngoc_huyen")` -> `(Some(0), 1.0)`
    - `(ViPocketV2, "thien_tam_duc")` -> `(Some(1), 0.85)`
  - In `TtsController`, always compute the effective `length_scale` from this mapping (ignoring any legacy persisted `lengthScale` preference) and remove the `length_scale` slider from `VoicesEngineScreen`.
  - In `crates/onas-core/src/engine.rs`, override `scales.length_scale` with the engine/voice's fixed value right before calling `synthesize_chunks_to_wav`.
- **Rationale:** Enforcing in both layers guarantees that even direct FRB calls or legacy saved preferences cannot silently skew A/B comparisons or break Thiền Tâm Đức's natural pitch/cadence (`length_scale = 0.85`).

### 4. Platform-selected ONNX variant for v2 (Desktop FP32, Mobile FP16)
- **Decision:**
  - `windows` / `linux` / `macos`: `models/vipocket_tts_v2_fp32.onnx` from `https://huggingface.co/mahpaoh/ViPocket-TTS-v2/resolve/main/onnx/vipocket_tts_v2_fp32.onnx`.
  - `android` / `ios`: `models/vipocket_tts_v2_fp16.onnx` from `https://huggingface.co/mahpaoh/ViPocket-TTS-v2/resolve/main/onnx/vipocket_tts_v2_fp16.onnx`.
- **Rationale:** Matches the user's explicit requirement and keeps symmetry with `ViPocketV1`'s existing `vipocket_model_filename_for_os` helper.

### 5. Cache key format
- **Decision:** Update `effectiveLocalCacheVoiceId` in `TtsController`:
  - `ViPocketV1`: `'vipocket_v1:n${n}_l1.000_w${w}'`
  - `ViPocketV2`: `'vipocket_v2:${_localVoice}:n${n}_l${l}_w${w}'`
- **Rationale:** Keeps v1 cache keys backwards-compatible while fully isolating v2 voices and scale settings.

## Risks / Trade-offs

- **[Risk] Exact byte counts and SHA-256 hashes for `vipocket_tts_v2_fp16.onnx` and `vipocket_tts_v2_fp32.onnx` are not yet computed locally.** -> **Mitigation:** Include an explicit task in `tasks.md` to download/inspect the exact `expectedBytes` and `sha256` from Hugging Face before finalizing `TtsAssetManifest`.
- **[Risk] Mobile engine switching adds `ViPocketV2` chip and may trigger model download if not yet cached.** -> **Mitigation:** Preserve existing missing-asset gating and download prompt in `VoicesEngineScreen` so switching to an undownloaded engine prompts cleanly instead of crashing.
- **[Risk] Legacy persisted `viPocketLengthScale` in Drift settings.** -> **Mitigation:** Leave the DB schema untouched for zero-migration safety, and simply ignore the stored `lengthScale` in `TtsController` when constructing effective scales.
