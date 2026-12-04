# prefetch-tts-pipeline Specification

## Purpose
Decouples on-device TTS synthesis from audio output so upcoming utterances are synthesized ahead of playback to eliminate inter-utterance TTFA gaps while preserving low initial latency.

## Requirements

### Requirement: Decoupled Synthesis and Playback Workers
The Rust engine SHALL isolate TTS inference and audio output onto separate worker threads (`SynthWorker` and `PlaybackWorker`) with independent command queues so lookahead WAV synthesis runs concurrently with active `cpal` playback.

#### Scenario: First uncached utterance streams with low TTFA while playback runs on PlaybackWorker
- **WHEN** playback starts on an uncached speakable utterance
- **THEN** `SynthWorker` streams synthesized PCM frames to `PlaybackWorker` for immediate audible output while simultaneously writing the mono WAV cache atomically

#### Scenario: Concurrent lookahead synthesis during active playback
- **WHEN** `PlaybackWorker` is actively draining an utterance out of its audio buffer
- **THEN** `SynthWorker` accepts background `synthesize_to_wav` requests without clearing or interrupting `PlaybackWorker` audio output

### Requirement: Independent Cancellation Flags
The engine SHALL maintain separate `playback_stop_flag` and `prefetch_stop_flag` cancellation signals so stopping prefetch leaves active audio playing and stopping playback cleanly aborts unfinalized `.tmp` WAV writes.

#### Scenario: Cancelling lookahead prefetch preserves active playback
- **WHEN** `cancel_prefetch` is called while `PlaybackWorker` is speaking
- **THEN** any in-flight `synthesize_to_wav` task stops and cleans up its unfinalized `.tmp` file without interrupting `PlaybackWorker`

#### Scenario: Stopping playback halts both audio output and active stream
- **WHEN** `stop` is called during active synthesis or WAV playback
- **THEN** `PlaybackWorker` drains/mutes the output stream immediately and unfinalized `.tmp` cache files are discarded

### Requirement: Bounded Lookahead Window and Next-Chapter Warmup
The coordinator SHALL prefetch up to `N = 2` upcoming speakable utterances in the active chapter ahead of playback, and prefetch utterance `0` of the following chapter when nearing the chapter end unless `"Hết chương hiện tại"` sleep timer is active.

#### Scenario: Replay prefers prefetched WAV with zero synthesis delay
- **WHEN** playback finishes utterance `i` and lookahead prefetch has already cached utterance `i + 1`
- **THEN** `ChapterPlaybackCoordinator` invokes `play_wav_file` on the cached WAV with zero TTS inference latency

#### Scenario: Next chapter utterance-0 skipped under end-of-chapter sleep timer
- **WHEN** playback reaches the final two utterances of a chapter while the sleep timer is set to `"Hết chương hiện tại"`
- **THEN** the coordinator does not schedule prefetch for utterance `0` of the next chapter

### Requirement: Reactive Buffering and Buffered Progress State
`PlayerController` SHALL expose `isInitializingEngine`, `isBuffering`, and `bufferedSecondsInChapter` updated from coordinator and cache state so the UI reflects initialization waits, TTFA buffering, and cached/prefetched headroom.

#### Scenario: Buffering transitions from active wait to playing state
- **WHEN** playback begins on an uncached utterance while the engine initializes or awaits the first synthesized PCM frame
- **THEN** `isBuffering` is `true` until audio playback starts, and `bufferedSecondsInChapter` increases as lookahead WAV entries are recorded
