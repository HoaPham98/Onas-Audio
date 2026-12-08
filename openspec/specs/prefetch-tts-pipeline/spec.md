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
The coordinator SHALL prefetch upcoming speakable utterances in the active chapter using a hybrid time budget (`targetRealSeconds` scaled by active playback speed, clamped between `minUtterances` and `maxUtterances` — defaulting to `18s / [2, 6]` in remote mode and `20s / [2, 6]` in normal local mode), and prefetch utterance `0` of the following chapter when remaining speakable utterances fall below `minUtterances` unless `"Hết chương hiện tại"` sleep timer is active.

#### Scenario: Short dialogue utterances expand lookahead up to maxUtterances
- **WHEN** upcoming speakable utterances have short cached durations (e.g. `2s` each) at `1.0x` speed
- **THEN** the coordinator continues prefetching past `minUtterances` (`2`) until accumulated real-time headroom (`audioMs / speed`) reaches `targetRealSeconds` or queued speakable lookahead reaches `maxUtterances` (`6`)

#### Scenario: Long prose utterances stop early once time budget is satisfied
- **WHEN** at least `minUtterances` (`2`) upcoming speakable utterances are already cached and their combined real-time duration (`audioMs / speed`) meets or exceeds `targetRealSeconds`
- **THEN** the coordinator stops scheduling additional active-chapter lookahead synthesis for that window

#### Scenario: Increasing playback speed triggers lookahead re-evaluation
- **WHEN** playback speed increases during active streaming (e.g. from `1.0x` to `1.8x`) so existing cached headroom drops below `targetRealSeconds`
- **THEN** the coordinator wakes the prefetch loop to synthesize additional utterances within `[minUtterances, maxUtterances]`

#### Scenario: Replay prefers prefetched WAV with zero synthesis delay
- **WHEN** playback finishes utterance `i` and lookahead prefetch has already cached utterance `i + 1`
- **THEN** playback advances immediately to the cached WAV for utterance `i + 1` with zero TTS inference latency

#### Scenario: Next chapter utterance-0 skipped under end-of-chapter sleep timer
- **WHEN** remaining speakable utterances in the active chapter fall below `minUtterances` while the sleep timer is set to `"Hết chương hiện tại"`
- **THEN** the coordinator does not schedule prefetch for utterance `0` of the next chapter

### Requirement: Reactive Buffering and Buffered Progress State
`PlayerController` SHALL expose `isInitializingEngine`, `isBuffering`, and `bufferedSecondsInChapter` updated from coordinator and cache state so the UI reflects initialization waits, TTFA buffering, and cached/prefetched headroom.

#### Scenario: Buffering transitions from active wait to playing state
- **WHEN** playback begins on an uncached utterance while the engine initializes or awaits the first synthesized PCM frame
- **THEN** `isBuffering` is `true` until audio playback starts, and `bufferedSecondsInChapter` increases as lookahead WAV entries are recorded
