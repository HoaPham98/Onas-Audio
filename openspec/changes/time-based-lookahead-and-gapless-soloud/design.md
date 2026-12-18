# Design: Time-Based Lookahead & Gapless SoLoud Transitions

## Decisions

### 1. 40s Time-Based Lookahead Without `maxUtterances` Cap
- Set `PrefetchBudget.localNormal` `targetRealSeconds: 40` (`targetRealMs = 40000`) and `minUtterances: 2`.
- In `_findNextUncachedLookaheadTarget`, remove the `if (speakableSeen >= budget.maxUtterances) return null;` guard so short-utterance sequences always fill the full `40s * speed` audio budget.

### 2. Cross-Chapter 40s Prefetch
- When `_findNextUncachedLookaheadTarget` reaches the end of `_activeUtterances` with `effectiveRealMs < budget.targetRealMs`, pass the remaining deficit (`deficitRealMs = budget.targetRealMs - effectiveRealMs`) into `_warmupNextChapterUtterances(...)`.
- `_warmupNextChapterUtterances` loads the next chapter's packed utterances and synthesizes/caches leading speakable utterances until `accumulatedNextAudioMs / speed >= deficitRealMs` (or the next chapter ends), respecting `shouldPrefetchNextChapter` and generation cancellation tokens.

### 3. Next-Segment `AudioSource` Pre-load in `SoLoudPlayerBackend`
- Keep `25ms` poll interval and start `_startIndex(nextIdx)` before `unawaited(_disposeSourceAt(finishedIndex))` in `_onVoiceEndedNaturally`.

### 4. Persist Rendered Chapter Duration to DB & Library
- Add `updateChapterDurationSeconds(String chapterId, int durationSeconds)` to `AudiobookRepository` updating `Chapters.totalDurationSeconds`.
- Call it when `PreRenderQueueController` completes a chapter render (and when `ChapterPlaybackCoordinator` assembles an archive), then notify `LibraryController` to update the in-memory chapter duration so Library and TOC stay in sync with Player.
