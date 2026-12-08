# Spec Delta

## MODIFIED Requirements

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
