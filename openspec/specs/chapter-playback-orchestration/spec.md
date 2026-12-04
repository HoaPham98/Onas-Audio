# chapter-playback-orchestration Specification

## Purpose
Orchestrates sequential audiobook playback over file-based local WAV segments and merged chapter archives, coordinating bounded lookahead synthesis, next-chapter warmup, hybrid timeline seeking, true pause/resume state, redundant fragment cleanup, and diagnostic TTS previews.

## Requirements

### Requirement: Unified file-based playback and bounded lookahead prefetch
The coordinator SHALL play directly from an existing merged chapter archive when present, or else synthesize the starting utterance to WAV if uncached, enqueue it onto `AudioPlayerBackend`, and concurrently prefetch up to `N = 2` upcoming speakable utterances plus utterance `0` of the next chapter (unless end-of-chapter sleep timer is active), appending each completed WAV to the live playlist.

#### Scenario: Starting playback on an uncached chapter
- **WHEN** playback starts at an uncached utterance
- **THEN** the coordinator synthesizes that utterance to WAV with its trailing pause baked in, starts playlist playback, and concurrently prefetches up to two upcoming speakable utterances appending them to the live queue

#### Scenario: Replaying a chapter with a completed chapter archive
- **WHEN** playback starts on a chapter that already has a valid merged `chapter.wav` archive
- **THEN** the coordinator loads `chapter.wav` directly onto `AudioPlayerBackend` at the starting utterance offset without synthesizing or queuing individual utterance files

#### Scenario: Skipping next-chapter warmup when end-of-chapter sleep timer is active
- **WHEN** playback nears the end of a chapter while the sleep timer is set to end of chapter
- **THEN** the coordinator does not prefetch utterance `0` of the following chapter

#### Scenario: Sustaining multi-utterance playback across sliding lookahead window
- **WHEN** mid-chapter playback runs across six or more uncached utterances in a multi-chapter book
- **THEN** lookahead synthesis stays bounded to `activeIndex + 2`, advances continuously past segment 2 without stalling, and warms utterance `0` of the next chapter near chapter end without deadlocking the chapter transition

#### Scenario: Recovering cleanly when playback reaches tail before next utterance finishes
- **WHEN** the active queued segment completes while the next speakable utterance is still synthesizing or just finished caching, or when synthesis returns an error
- **THEN** playback resumes on that exact next utterance once ready without skipping it, and synthesis failures are diagnosed/handled rather than silently stalling the queue

### Requirement: Hybrid chapter timeline and accurate intra-utterance seeking
The coordinator SHALL maintain a chapter timeline combining actual WAV `durationMs` for cached utterances with syllable/word estimates for uncached utterances, compute `±15s` and scrubber seek targets from the player's real `(segmentId, positionMs)` clock, seek `O(1)` inside cached audio, or cancel stale synthesis and re-seed the playlist when jumping into uncached regions.

#### Scenario: Rewinding 15 seconds from mid-utterance into cached audio
- **WHEN** the user triggers `-15s` at a non-zero intra-utterance position and the target falls within cached audio
- **THEN** the coordinator computes the target from the real `(segmentId, positionMs)` clock and seeks directly to the resolved offset without re-synthesizing

#### Scenario: Seeking forward into an uncached utterance
- **WHEN** the user scrubs or seeks forward into an uncached utterance
- **THEN** the coordinator cancels stale prefetch synthesis, resets the playlist at the target utterance, synthesizes it to WAV, and resumes lookahead prefetch from the new position

### Requirement: True pause and resume preservation in PlayerController
`PlayerController` SHALL pause `AudioPlayerBackend` without discarding the active playlist or intra-utterance position, and resume playback from the exact paused millisecond offset when Play is toggled again.

#### Scenario: Pausing and resuming active chapter playback
- **WHEN** the user toggles Pause during an utterance and later toggles Play without changing chapter or sentence
- **THEN** `PlayerController` preserves the active chapter position and resumes from the exact paused millisecond offset

### Requirement: Chapter archive assembly with redundant fragment cleanup
Once 100% of a chapter's speakable utterances are cached and merged into `chapter.wav`, the cache manager SHALL remove redundant per-utterance WAV files and `utterance_audio_cache` rows while preserving chapter pin status and LRU byte accounting.

#### Scenario: Cleaning up utterance fragments after chapter archive merge
- **WHEN** `assembleChapterArchive` finishes writing and recording `chapter.wav`
- **THEN** individual utterance WAV files and their `utterance_audio_cache` rows for that chapter/voice/packing signature are deleted while `chapter_audio_archives` retains the chapter's pin state

### Requirement: Diagnostic TTS preview via file synthesis and Flutter player
`TtsController` SHALL synthesize diagnostic preview text to a temporary WAV file via `synthesizeToWav` and play or stop it through `AudioPlayerBackend` so PoC/diagnostic voice tests continue operating without Rust native audio output.

#### Scenario: Previewing a preset phrase in the engine diagnostics view
- **WHEN** the user triggers Speak in `TtsController`
- **THEN** it synthesizes the text to a temporary WAV file, emits synthesis metrics, and plays the generated WAV through `AudioPlayerBackend`
