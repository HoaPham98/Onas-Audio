# Tasks

## 1. 40s Time-Based Lookahead & Cross-Chapter Prefetch
- [x] 1.1 Update `PrefetchBudget.localNormal` (`targetRealSeconds: 40`) in `apps/onas_app/lib/services/engine_telemetry_tracker.dart` and remove the `maxUtterances` cap in `_findNextUncachedLookaheadTarget` in `apps/onas_app/lib/controllers/chapter_playback_coordinator.dart`
- [x] 1.2 Extend `ChapterPlaybackCoordinator` next-chapter warmup to prefetch leading utterances of the next chapter until combined ahead buffer reaches `40s` real-time
- [x] 1.3 Update unit tests in `apps/onas_app/test/chapter_playback_coordinator_test.dart` for 40s uncapped lookahead and cross-chapter 40s prefetch

## 2. Pre-Loaded Next Segment in `SoLoudPlayerBackend`
- [x] 2.1 Implement single-slot next-segment `AudioSource` pre-loading (`_preloadedIndex` / `_preloadedSource`), direct handoff on `_onVoiceEndedNaturally` before disposing finished source, and cleanup on `stop`/`seek`/`setQueue`/`dispose` in `apps/onas_app/lib/services/soloud_player_backend.dart`
- [x] 2.2 Tighten end-of-voice detection latency (reduce poll interval from `80ms` to `25ms`) and verify with `apps/onas_app/test/audio_player_backend_test.dart`

## 3. Verification
- [x] 3.1 Run `dart analyze` and `flutter test --no-pub -j 2` (`ONAS_SKIP_NATIVE_BUILD=1`), plus `openspec validate time-based-lookahead-and-gapless-soloud`

## 4. Sync Rendered Chapter Duration to DB & Library
- [x] 4.1 Add `updateChapterDurationSeconds` in `AudiobookRepository`, invoke on render completion in `PreRenderQueueController` / `ChapterPlaybackCoordinator`, and refresh `LibraryController`
- [x] 4.2 Add unit test verifying persisted chapter duration updates DB and `LibraryController`
