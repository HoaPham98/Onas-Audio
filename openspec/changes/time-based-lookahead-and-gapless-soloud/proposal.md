# Proposal: Time-Based Lookahead Buffer & Gapless SoLoud Transitions

## Why
Users experience brief audio stutters/pauses between sentences even when TTS synthesis is fast (`RTF < 0.1`), especially at elevated playback speeds (`1.2x`+):
1. **Chunk-count lookahead (`N = 2`)** is blind to utterance duration. Two short utterances (~1.5s each) provide only ~3s of buffer (even less at `1.2x`), causing the queue to hit `_waitingForTailAppend` before the next utterance finishes synthesizing and appending.
2. **`SoLoudPlayerBackend` transitions reactively**: it polls `getIsValidVoiceHandle` every `80ms` and only calls `loadFile()` for segment `idx + 1` *after* segment `idx` has already ended, adding up to 80ms + disk/WAV decode latency between every two utterances.

## What Changes
- **Time-based lookahead in `ChapterPlaybackCoordinator`**: Replace pure `N = 2` chunk counting with a time-budgeted lookahead target (`bufferedAheadMs >= targetBufferMs * speed`, e.g., `15,000ms` scaled by speed, with a minimum of `2` utterances and a safety cap such as `maxLookaheadChunks = 8`).
- **Pre-load next `AudioSource` in `SoLoudPlayerBackend`**: Pre-load the next segment (`idx + 1`) into a cached `AudioSource` while segment `idx` is playing, and tighten end-of-voice transition scheduling/polling so playback advances immediately from RAM without disk I/O delay.

## Impact
- `apps/onas_app/lib/controllers/chapter_playback_coordinator.dart`
- `apps/onas_app/lib/services/soloud_player_backend.dart`
- `apps/onas_app/test/chapter_playback_coordinator_test.dart`
- `apps/onas_app/test/audio_player_backend_test.dart`
