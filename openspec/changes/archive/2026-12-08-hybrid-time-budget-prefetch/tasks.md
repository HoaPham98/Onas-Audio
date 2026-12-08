# Tasks

## 1. Hybrid Prefetch Budget in `EngineTelemetryTracker`

- [x] 1.1 Add immutable `PrefetchBudget` (`targetRealSeconds`, `minUtterances`, `maxUtterances`) and `PrefetchBudget effectivePrefetchBudget({required bool isRemoteMode})` in `apps/onas_app/lib/services/engine_telemetry_tracker.dart` returning `(18s, 2, 6)` for remote mode, `(20s, 2, 6)` for normal/alwaysStream local mode, and `(40s, 4, 8)` for `Auto` deep-buffer (`0.85 <= avgRTF < 1.30`), while keeping `effectiveLookaheadCount` mapped to `effectivePrefetchBudget(isRemoteMode: false).minUtterances`; verify with `dart analyze` and unit tests in `1.2`.
- [x] 1.2 Add unit tests in the `EngineTelemetryTracker` group of `apps/onas_app/test/audiobook_repository_test.dart` verifying `effectivePrefetchBudget` values across remote mode, normal local mode, `alwaysStream`, and deep-buffer `avgRTF`, and verify with `cd apps/onas_app; dart analyze; $env:ONAS_SKIP_NATIVE_BUILD='1'; flutter test test/audiobook_repository_test.dart` (`BypassSandbox: true`).

## 2. Speed-Aware Time-Budgeted Lookahead in `ChapterPlaybackCoordinator`

- [x] 2.1 Update `ChapterPlaybackCoordinator` in `apps/onas_app/lib/controllers/chapter_playback_coordinator.dart` (`effectivePrefetchBudget`, `_findNextUncachedLookaheadTarget`, `_remainingSpeakableCountAfter`, and `_onPlayerPosition` archive warmup) to accumulate cached speech and pause durations (`accumulatedAudioMs / _speed`), expand speakable lookahead past `minUtterances` up to `maxUtterances` until `targetRealSeconds` is reached, stop once `targetRealSeconds` or `maxUtterances` is met, and wake `_triggerPrefetchPump` inside `setSpeed` whenever speed increases during active streaming playback; verify with `dart analyze` and tests in `2.2`–`2.3`.
- [x] 2.2 Add unit tests in `apps/onas_app/test/chapter_playback_coordinator_test.dart` covering: (a) short-dialogue utterances (`~2s`) expanding past 2 up to `maxUtterances = 6` to hit `20s`, (b) long-prose utterances (`>= 10s`) stopping after `minUtterances = 2`, (c) `setSpeed` increase (`1.0x -> 1.8x`) waking prefetch for extra utterances, and (d) deep-buffer `avgRTF` (`[0.85, 1.30)`) widening budget to `(40s, 4, 8)` while still respecting `"Hết chương hiện tại"` sleep timer warmup suppression; verify with `cd apps/onas_app; $env:ONAS_SKIP_NATIVE_BUILD='1'; flutter test test/chapter_playback_coordinator_test.dart` (`BypassSandbox: true`).
- [x] 2.3 Add a unit test in `apps/onas_app/test/remote_playback_coordinator_test.dart` verifying remote OpenAI mode uses `(18s, 2, 6)` budget (expanding short remote utterances past 2 up to `maxUtterances = 6`), and verify with `cd apps/onas_app; dart analyze; $env:ONAS_SKIP_NATIVE_BUILD='1'; flutter test test/remote_playback_coordinator_test.dart` (`BypassSandbox: true`).

## 3. Full Verification & Knowledge Log

- [x] 3.1 Run full static analysis and test verification across Flutter and Rust (`cd apps/onas_app; dart analyze; $env:ONAS_SKIP_NATIVE_BUILD='1'; flutter test` with `BypassSandbox: true`, plus `cd crates/onas-core; cargo test`) and confirm zero errors/warnings and 100% test pass rate.
- [x] 3.2 Append a concise verified entry for `hybrid-time-budget-prefetch` in `knowledge/log.md` summarizing the hybrid budget constants and test results; verify `openspec validate "hybrid-time-budget-prefetch" --strict` passes.
