# Delta Spec: Audio Playback Buffering & Transitions

## ADDED Requirements

### Requirement: Time-based lookahead buffering scaled by playback speed
`ChapterPlaybackCoordinator` SHALL maintain a lookahead prefetch buffer based on remaining buffered audio duration rather than a fixed 2-chunk count alone, ensuring at least `15,000ms * speed` of ahead audio (with a minimum of 2 queued utterances and a bounded maximum chunk cap) whenever speakable utterances remain in the chapter.

#### Scenario: Short utterances at 1.2x speed buffer beyond 2 chunks
- **WHEN** playback is active at `1.2x` speed and the next two queued utterances total less than `18,000ms`
- **THEN** the prefetch loop continues synthesizing/appending contiguous utterances until `bufferedAheadMs >= 18,000ms` or the chapter/cap is reached, preventing `_waitingForTailAppend` stalls

### Requirement: Pre-loaded segment transitions in SoLoudPlayerBackend
`SoLoudPlayerBackend` SHALL pre-load the next queued segment's `AudioSource` while the current segment is playing and dispose unused pre-loaded sources on stop, seek, or queue reset, eliminating disk `loadFile()` latency during utterance transitions.

#### Scenario: Advancing to pre-loaded next utterance
- **WHEN** the current utterance finishes playing and `idx + 1` is already in the queue
- **THEN** `SoLoudPlayerBackend` starts playback from the pre-loaded `AudioSource` without waiting for a fresh `loadFile()` call
