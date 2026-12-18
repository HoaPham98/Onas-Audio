# Tasks

## 1. Time-Based Lookahead in `ChapterPlaybackCoordinator`
- [x] 1.1 Add `bufferedAheadMs` calculation and speed-scaled `targetAheadMs` (`15000 * speed`, bounded by `minUtterances` and `maxUtterances = 8`) in `apps/onas_app/lib/controllers/chapter_playback_coordinator.dart`
- [x] 1.2 Add/update unit tests in `apps/onas_app/test/chapter_playback_coordinator_test.dart` verifying short utterances at `1.2x` buffer beyond 2 chunks without hitting `_waitingForTailAppend`

## 2. Pre-Loaded Next Segment in `SoLoudPlayerBackend`
- [x] 2.1 Implement single-slot next-segment `AudioSource` pre-loading (`_preloadedIndex` / `_preloadedSource`), direct handoff on `_onVoiceEndedNaturally`, and cleanup on `stop`/`seek`/`setQueue`/`dispose` in `apps/onas_app/lib/services/soloud_player_backend.dart`
- [x] 2.2 Tighten end-of-voice detection latency (reduce poll interval from `80ms` to `25ms`) and verify with `apps/onas_app/test/audio_player_backend_test.dart`

## 3. Verification
- [x] 3.1 Run `dart analyze` and `flutter test --no-pub -j 2` (`ONAS_SKIP_NATIVE_BUILD=1`), plus `openspec validate time-based-lookahead-and-gapless-soloud`
