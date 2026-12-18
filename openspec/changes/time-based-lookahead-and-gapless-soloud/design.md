# Design: Time-Based Lookahead & Gapless SoLoud Transitions

## Decisions

### 1. Time-Based Lookahead in `ChapterPlaybackCoordinator`
- Compute `bufferedAheadMs` from `_utteranceDurationsMs` for queued/prefetched utterances ahead of `_activeUtteranceIndex` (minus `_currentIntraUtteranceMs`).
- Target ahead duration: `targetAheadMs = (15000 * _speed).round()` (with `minUtterances = effectiveLookaheadCount` and `maxUtterances = 8` to bound memory/work on chapters with many tiny fragments).
- `_triggerPrefetchPump` / `_runPrefetchLoop` continues while `(queuedAhead < minUtterances || bufferedAheadMs < targetAheadMs) && queuedAhead < maxUtterances`.

### 2. Next-Segment `AudioSource` Pre-load in `SoLoudPlayerBackend`
- Keep a single pre-loaded slot (`_preloadedIndex`, `_preloadedSource`) for `currentIndex + 1`.
- Whenever `_playIndex(idx)` starts (or `appendQueueItem` appends `idx + 1`), trigger non-blocking `_preloadNext(idx + 1)` via `_soloud.loadFile(..., mode: LoadMode.memory)` (or `LoadMode.disk` matching current mode).
- In `_onVoiceEndedNaturally(idx, gen)`, if `_preloadedIndex == idx + 1` and `_preloadedSource != null`, consume it directly for `_soloud.play(...)` instead of calling `loadFile()`.
- Cleanly dispose `_preloadedSource` on `stop()`, `seek()`, `setQueue()`, and `dispose()`.
- Reduce poll interval from `80ms` to `25ms` (or schedule a one-shot timer near `duration - position`) to minimize end-of-utterance detection lag.
