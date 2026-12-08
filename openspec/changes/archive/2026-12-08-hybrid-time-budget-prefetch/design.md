# Design

## Context

See `proposal.md` for motivation and `specs/` for the normative requirements.

In `apps/onas_app`, lookahead decisions are currently driven solely by an integer utterance count (`ChapterPlaybackCoordinator.effectiveLookaheadCount`, backed by `EngineTelemetryTracker.effectiveLookaheadCount` returning `2` or `4`). Meanwhile:
- `AudioCacheManager.lookupUtteranceCache` already returns exact `durationMs` for cached utterances, and `ChapterPlaybackCoordinator._activeUtterances` carries `pauseMs` for non-speakable segments plus `_speed` (`0.8`–`2.0`).
- Per `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/devops/cicd-native-assets.md`, all playback queue orchestration, lookahead heuristics, and speed tracking live cleanly in the Flutter/Dart layer; Rust (`crates/onas-core`), `audio.cpp` C ABI, and `hook/build.dart` (which must not compile `audio.cpp` from source) remain completely untouched.

## Goals / Non-Goals

**Goals:**
- Ensure consistent real-time audio buffer headroom (`targetRealSeconds`) across variable-length utterances (short dialogue vs. long prose) and playback speeds (`0.8x`–`2.0x`).
- Prevent request bursts on consecutive micro-utterances or excessive over-fetching on long prose by enforcing `[minUtterances, maxUtterances]` bounds.
- Preserve existing `Auto` / `alwaysStream` / `alwaysPrerender` RTF policy thresholds (`< 0.85`, `[0.85, 1.30)`, `>= 1.30`) and deterministic mockable testing.

**Non-Goals:**
- Exposing user-configurable lookahead seconds or utterance bounds in `AppSettings` or Settings UI.
- Changing `UtterancePacker` chunking thresholds (`minChars = 40`, `maxClauseChars = 220`).
- Modifying Rust (`crates/onas-core`), `audio.cpp` C ABI, `hook/build.dart`, or Drift SQLite tables.

## Decisions

### Decision 1: `PrefetchBudget` data type and mode/RTF resolution
- **Choice**: Introduce an immutable `PrefetchBudget` value object (`targetRealSeconds`, `minUtterances`, `maxUtterances`) in `lib/services/engine_telemetry_tracker.dart`, and expose `PrefetchBudget effectivePrefetchBudget({required bool isRemoteMode})`:
  - Remote OpenAI mode (`isRemoteMode == true`): `PrefetchBudget(targetRealSeconds: 18, minUtterances: 2, maxUtterances: 6)`.
  - Local Offline mode (normal or `alwaysStream`): `PrefetchBudget(targetRealSeconds: 20, minUtterances: 2, maxUtterances: 6)`.
  - Local Offline mode (deep-buffer when `policy == auto` and `0.85 <= avgRTF < 1.30`): `PrefetchBudget(targetRealSeconds: 40, minUtterances: 4, maxUtterances: 8)`.
- **Backward compatibility**: Retain `int get effectiveLookaheadCount` on `EngineTelemetryTracker` (returning `effectivePrefetchBudget(isRemoteMode: false).minUtterances`) so existing callers and telemetry unit tests stay intact without breaking changes.
- **Alternative considered**: Pure time-only lookahead without `min`/`max` caps. Rejected because micro-utterances (e.g., 0.5s–1.0s interjections) would trigger 20+ HTTP/inference requests upfront, and ultra-long clauses could reduce lookahead to 1 utterance (leaving zero overlap margin for the next synthesis).

### Decision 2: Speed-scaled time accumulation in `_findNextUncachedLookaheadTarget`
- **Choice**: Scan forward from `idx = _activeUtteranceIndex + 1`:
  - Track `speakableSeen` and `accumulatedAudioMs` (initialized at `0`).
  - For `!u.isSpeakable` segments before any uncached speakable target, add `(u.pauseMs > 0 ? u.pauseMs : 500)` to `accumulatedAudioMs`.
  - For speakable segments:
    - If `speakableSeen >= budget.maxUtterances`, stop (`return null`).
    - Look up cache for `u`; if cached, increment `speakableSeen`, update `_utteranceDurationsMs[idx] = cached.durationMs`, add `cached.durationMs` to `accumulatedAudioMs`, and continue.
    - If uncached: compute `effectiveRealMs = accumulatedAudioMs / _speed`. If `speakableSeen < budget.minUtterances || effectiveRealMs < budget.targetRealSeconds * 1000`, return `idx`; otherwise stop (`return null`).
- **Why only check budget at the first uncached speakable segment**: If `u[active + 1]` is uncached, `speakableSeen == 0 < minUtterances` always returns it immediately. If `u[active + 1]` and `u[active + 2]` are cached, we already know their exact real WAV durations from SQLite (`cached.durationMs`), so no text-to-duration estimation heuristic is needed.
- **Alternative considered**: Estimating duration of uncached segments from character count. Rejected as unnecessary complexity because we decide whether to *start synthesizing the next uncached segment* based strictly on the verified cached duration already buffered ahead of it.

### Decision 3: Wake prefetch loop on `setSpeed` increases
- **Choice**: In `ChapterPlaybackCoordinator.setSpeed(double speed)`, record `prevSpeed = _speed`, update `_speed = speed.clamp(0.8, 2.0)`, apply speed to `_audioPlayer`, and if `_isRunning && !_isPaused && !_isArchiveMode && _speed > prevSpeed`, call `_triggerPrefetchPump(...)` with active book/chapter/generation context.
- **Rationale**: Raising playback speed from `1.0x` to `2.0x` halves the wall-clock duration of cached utterances already sitting in the queue; waking the prefetch loop immediately prevents waiting until the next utterance boundary to replenish headroom.

### Decision 4: Next-chapter warmup threshold
- **Choice**: Use `budget.minUtterances` (2 normal / 4 deep-buffer) in `_remainingSpeakableCountAfter(...)` and next-chapter warmup checks across both playlist and archive modes (`_isRunning` streaming path, `_runPrefetchLoop`, and `_onPlayerPosition` archive mode).
- **Rationale**: Next-chapter warmup exists specifically to cover transition latency across the chapter boundary (`utterance 0` of chapter `k + 1`); tying it to `minUtterances` ensures it triggers cleanly near the end of the chapter even when final utterances are short or long.

## Risks / Trade-offs

- **Slightly higher memory/cache churn on rapid dialogue chapters**: Expanding from `2` to up to `6` cached utterances on short dialogue increases active chapter WAV files in `audio_cache`, though total disk size remains virtually identical (e.g. `6 x 2s` ≈ `12s` PCM vs. `2 x 10s` ≈ `20s` PCM). → *Mitigation*: `AudioCacheManager` already protects the active chapter during playback and cleans up/assembles fragments cleanly on chapter completion.
- **Speed boost during offline local synthesis**: Increasing speed from `1.0x` to `1.8x` triggers extra lookahead synthesis immediately. → *Mitigation*: Synthesis remains strictly serialized through `SynthesisScheduler` so it never collides with foreground playback, and `maxUtterances` (`6` or `8`) bounds total queued work.
