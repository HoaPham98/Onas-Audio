# Proposal: Time-Based Lookahead Buffer & Gapless SoLoud Transitions

## Why
Users still hit buffering stalls (`_waitingForTailAppend`) between sentences and at chapter boundaries even when TTS synthesis is fast (`RTF < 0.1`), especially at elevated playback speeds (`1.2x`+):
1. **Insufficient buffer & `maxUtterances` cap**: `PrefetchBudget.localNormal` targets `20s` but caps lookahead at `maxUtterances = 6`. Six short dialogue utterances can total only a few seconds at `1.2x`, causing the queue to run dry before the next utterance is synthesized.
2. **Thin cross-chapter warmup**: `_warmupNextChapterFirstUtterance` only triggers when `< 2` utterances remain in the current chapter and only synthesizes a single utterance of the next chapter.
3. **`SoLoudPlayerBackend` transition overhead**: Polling at `80ms` and awaiting `disposeSource` before starting the next pre-loaded segment adds avoidable transition delay.

## What Changes
- **40s time-based lookahead without `maxUtterances` cap**: Update `PrefetchBudget.localNormal` to `targetRealSeconds: 40` and remove the `maxUtterances` cap so short-utterance sequences always buffer a full `40s` of real-time playback (`40,000ms * speed`, minimum `2` utterances).
- **40s cross-chapter prefetch**: When the remaining audio in the current chapter is `< 40s`, continue prefetching the leading utterances of the next chapter until the combined ahead buffer reaches `40s`.
- **Gapless `SoLoudPlayerBackend` handoff**: Reduce poll interval to `25ms` and start the next pre-loaded `AudioSource` before disposing the previous source.
- **Sync rendered chapter duration to DB & Library**: Persist actual rendered chapter `totalDurationSeconds` into Drift DB and refresh `LibraryController` so Library, TOC, and Player display identical durations.

## Impact
- `apps/onas_app/lib/services/engine_telemetry_tracker.dart`
- `apps/onas_app/lib/controllers/chapter_playback_coordinator.dart`
- `apps/onas_app/lib/services/soloud_player_backend.dart`
- `apps/onas_app/test/chapter_playback_coordinator_test.dart`
- `apps/onas_app/test/audio_player_backend_test.dart`
