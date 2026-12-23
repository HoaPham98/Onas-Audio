# Design

## Context

See `proposal.md` for motivation and scope. Grounded in existing code and the following verified findings:
- Direct ONNX verification on `assets/vieneu/models/vipocket_tts_v2_fp32.onnx` confirmed the model itself is healthy (`sid = 0, ls = 1.0` -> `est_f0 = 226.4 Hz` female; `sid = 1, ls = 0.85` -> `est_f0 = 144.6 Hz` male).
- Rust `crates/onas-core/src/engine.rs` (`resolve_vipocket_voice`) and `vipocket_onnx.rs` already pass `sid = [1]` (`int64[1]`) and `length_scale = 0.85` for `thien_tam_duc`.
- In `apps/onas_app/lib/services/synthesis_scheduler.dart`, `_engineKnownReady` is a bare `bool` and `_runInitJob` returns early whenever `status.phase == ready || synthesizing` without verifying `status.activeEngine` / `status.activeVoice`.
- In `apps/onas_app/lib/controllers/tts_controller.dart`, `downloadAssets()` does not initialize the downloaded engine, `setLocalEngine()` / `setLocalVoice()` skip re-init if `phase != EnginePhase.ready` (such as during `synthesizing` or `stopping`) or when assets are missing without invalidating readiness, and `speak()` does not ensure engine/voice parity before synthesizing.
- In `crates/onas-core/Cargo.toml`, `vipocket-phonemizer` is pinned to `tag = "v0.4.0"`. Upstream `v0.5.1` adds pure-Rust **VPRT v1 `MicroRouter`** with embedded `assets/router_v1.bin` (`1,452,827` bytes, zero new crate dependencies), but keeps `phonemize_chunks(...)` on the rule-based fallback; callers must explicitly invoke `phonemize_chunks_with_router(..., Some(router))`.
- In `apps/onas_app/lib/services/tts_asset_manager.dart`, `deleteDownloadedAssets` hardcodes `vipocket_tts_v1_fp16.onnx` for `ViPocketV1` and falls through to wiping `models/`, `g2p/`, and `voices/` for `ViPocketV2`; `downloadMissingAssets` passes hardcoded `voiceId: 'vipocket_v1'` when verifying `ViPocketV2`.
- Alignment with `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/devops/cicd-native-assets.md`: no changes to `audio.cpp`, C ABI (`>= 0.5.0`), FRB signatures, or `apps/onas_app/hook/build.dart`.

## Goals / Non-Goals

**Goals:**
- Guarantee that synthesis, playback, and preview never execute on a stale `(engine, voice)` session and never poison the cache under the wrong voice ID.
- Activate `vipocket-phonemizer v0.5.1` embedded VPRT v1 `MicroRouter` (`frontend v3.0.0`) with single-time router initialization.
- Transparently invalidate pre-router `v0.4.0` and any poisoned female-voice `thien_tam_duc` cached WAV entries via versioned `:f3:` cache keys.
- Avoid full ONNX session reloads (~1.8s on SM-T505) when toggling between `ngoc_huyen` and `thien_tam_duc` on `ViPocketV2`.
- Keep per-engine asset deletion isolated per platform without disturbing shared `g2p/sea_g2p.bin` or other engines' models.

**Non-Goals:**
- Modifying `audio.cpp`, C ABI (`>= 0.5.0`), `hook/build.dart`, or Drift database schema.
- Adding an external downloadable `router_v1.bin` asset (uses the embedded binary in `vipocket-phonemizer v0.5.1`).
- Changing `VieNeuV3Turbo` G2P (`sea-g2p-rs`) or its cache key (`ngoc_huyen`).

## Decisions

### 1. Wire `MicroRouter::from_embedded()` via a `OnceLock` and call `phonemize_chunks_with_router`
- **Decision:** Bump `vipocket-phonemizer` to `tag = "v0.5.1"` in `crates/onas-core/Cargo.toml`, add a `static VIPOCKET_ROUTER: OnceLock<Result<MicroRouter, String>>` helper returning `&'static MicroRouter`, and switch `run_vipocket_synthesize_to_wav` from `phonemize_chunks(...)` to `phonemize_chunks_with_router(raw_text, dict, vocab, Some(router))`.
- **Rationale:** Calling `phonemize_chunks` in `v0.5.1` silently keeps the rule-based fallback. `MicroRouter` holds immutable `Vec<u8>` bytes plus primitive dimensions, so initializing it once via `OnceLock` avoids re-parsing and re-verifying SHA-256 on the `1.45 MB` blob during engine switches. (During apply, confirm `MicroRouter: Send + Sync` via `cargo test`; if not, initialize per worker thread on `run_synth_worker`.)
- **Alternative considered:** Loading an external `router_v1.bin` asset from `assets/vieneu/`. Rejected because `v0.5.1` embeds it by default and externalizing adds download/manifest complexity for only `1.45 MB`.

### 2. In-place `ViPocketV2` speaker switch in `init_session_on_worker`
- **Decision:** Store `engine: LocalTtsEngineKind`, `model_path: PathBuf`, and `threads: i32` on `ActiveBackend::ViPocket`. At the start of `init_session_on_worker`, before setting `*active = None`, check if the active backend is `ActiveBackend::ViPocket` with the same `engine`, `model_path`, and `threads` (and `engine == LocalTtsEngineKind::ViPocketV2`). If matched, only validate `resolve_vipocket_voice(engine, voice_id)` and mutate `speaker_id` and `fixed_length_scale` in place, returning `("cpu", None, normalized_voice)`.
- **Rationale:** Switching `ngoc_huyen <-> thien_tam_duc` happens frequently during listening/A-B tests; reusing the loaded ONNX session drops switch latency from ~1.8s to sub-millisecond while preserving exact `EngineStatus` updates and FRB API compatibility.
- **Alternative considered:** Adding a new FRB API `set_vipocket_voice(String)`. Rejected to avoid regenerating FRB v2 bindings and complicating `SynthesisScheduler` serialization.

### 3. Track `(engine, voiceId)` readiness in `SynthesisScheduler` (no bare boolean)
- **Decision:** Replace `bool _engineKnownReady` in `SynthesisScheduler` with:
  - `_loadedEngine`, `_loadedVoice`, `_loadedAssetRoot`, `_loadedThreads` (plus an `invalidateEngineReady()` method).
  - Resolve `desiredEngine = job.engine ?? _localEngineProvider?.call() ?? ...` and `desiredVoice = job.voiceId ?? _localVoiceProvider?.call() ?? ...` (and optional `assetRoot` / `threads`).
  - `ensureEngineReady()` short-circuits **only** when the cached loaded tuple matches the desired tuple **and** `!forceReinit`.
  - Inside `_runInitJob()`, when `!job.forceReinit`, only skip calling `_speech.initEngine` if `status.phase == ready || synthesizing` **and** `status.activeEngine == desiredEngine && status.activeVoice == desiredVoice`. If `status.activeEngine` or `status.activeVoice` differs, force re-initialization (cancelling any stale active work first via `_drainPendingCancel()`).
  - In `synthesizeToWav` / `_runSynthJob`: if a job targets a mismatched loaded engine/voice? Callers (`speak`, `ChapterPlaybackCoordinator`, `PreRenderQueueController`) always gate via `ensureEngineReady()`, and `TtsController` calls `invalidateEngineReady()` whenever switching to an undownloaded engine or voice so stale ready state can never leak through.
- **Rationale:** Eliminates the exact state-drift bug across all three entry points (`downloadAssets`, `setLocalEngine`/`setLocalVoice` during active synthesis, and `speak` preview).

### 4. Harden `TtsController` state transitions
- **Decision:**
  - In `setLocalEngine` / `setLocalVoice`:
    - Determine `shouldInit = (_assetStatus?.allReady ?? false) && (_engineStatus.phase != EnginePhase.uninitialized || wasInitialized)` — i.e., treat `ready`, `synthesizing`, `stopping`, and `initializing` as needing re-init (do not require `phase == EnginePhase.ready`).
    - When `allReady` is `false`, call `_synthesisScheduler.invalidateEngineReady()`.
    - When `allReady` is `true` and `shouldInit`, call `initializeEngine(_assetRoot, forceReinit: true)`.
  - In `downloadAssets()`: after `verifyAssets(target)` reports `allReady == true` and `ok == true`, automatically call `initializeEngine(_assetRoot, forceReinit: true)` so the newly downloaded engine/voice becomes active immediately.
  - In `speak()`: call `_synthesisScheduler.ensureEngineReady(...)` (matching `_localEngine` / `_localVoice`) before calling `synthesizeToWav`. If not ready, log and abort cleanly instead of playing the old voice.

### 5. Cache key versioning (`:f3:`)
- **Decision:** Update `TtsController.effectiveLocalCacheVoiceId`:
  - `VieNeuV3Turbo`: `'ngoc_huyen'` (unchanged)
  - `ViPocketV1`: `'vipocket_v1:f3:n${n}_l${l}_w${w}'`
  - `ViPocketV2`: `'vipocket_v2:$_localVoice:f3:n${n}_l${l}_w$w'`
- **Rationale:** Matches `vipocket-frontend-v3.0.0` (`vipocket-phonemizer v0.5.1`) and automatically bypasses both `v0.4.0` audio and any previously poisoned female-voice `thien_tam_duc` WAV cache entries without needing a Drift schema bump or destructive cache wipe.

### 6. Platform-scoped `deleteDownloadedAssets` and accurate verification `voiceId`
- **Decision:** In `TtsAssetManager`:
  - In `deleteDownloadedAssets`:
    - For `LocalTtsEngineKind.viPocketV1`: delete `p.joinAll([root, ...TtsAssetManifest.viPocketModelEntryForPlatform(isMobile: isMobile).relativePath.split('/')])`.
    - For `LocalTtsEngineKind.viPocketV2`: delete `p.joinAll([root, ...TtsAssetManifest.viPocketV2ModelEntryForPlatform(isMobile: isMobile).relativePath.split('/')])`.
    - Keep full subdir deletion only for `VieNeuV3Turbo` or `engine == null`.
    - Pass optional `bool? isMobile` override for deterministic desktop/mobile unit tests.
  - In `downloadMissingAssets`: resolve verification `voiceId` via `engine == LocalTtsEngineKind.viPocketV2 ? 'ngoc_huyen' : 'vipocket_v1'` (or an optional `voiceId` parameter when supplied).

## Risks / Trade-offs

- **[Risk] `NATIVE_HASH` changes and `onas_core` binary grows by `~1.45 MB` (`router_v1.bin`).** -> **Mitigation:** Tier 1 `native-bundle.yml` rebuilds all 5 targets automatically from `scripts/native_hash.py`; `audio.cpp` cache key (`AUDIOCPP_CACHE_KEY`) is unchanged so C++ rebuilds are skipped.
- **[Risk] Existing `ViPocket` cached chapters miss once after upgrading to `:f3:`.** -> **Mitigation:** Intended behavior — ensures both VPRT v1 pronunciation improvements and eviction of poisoned `thien_tam_duc` female audio. Old files age out naturally under the existing 500 MB LRU cache limit.
- **[Risk] Pre-existing `vipocket_v1` / `vipocket_v2` tests assert the old unversioned cache key strings.** -> **Mitigation:** Update `tts_controller_test.dart` and add explicit tests for `:f3:` cache isolation, scheduler mismatch re-init, `downloadAssets` auto-init, switching during `synthesizing`, and platform-scoped deletion.
- **[Risk] In-place speaker mutation on `ActiveBackend::ViPocket` must not trigger if `model_path` or `threads` changed.** -> **Mitigation:** Compare exact `(engine, model_path, threads)` before mutating in place, and cover with a Rust unit test or pure helper function.
- **[Risk] `MicroRouter` initialization or `phonemize_chunks_with_router` may emit minor phoneme differences vs `v0.4.0`.** -> **Mitigation:** Add a Rust test covering `MicroRouter::from_embedded()` loading and verify with `cargo test` (and optional ignored real-model smoke check when `sea_g2p.bin` is present).
