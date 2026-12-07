# chapter-playback-coordinator Specification

## Purpose
Orchestrates sequential audiobook playback across chapters and pre-packed speech units, synchronizing Reader highlights, smart auto-scroll, millisecond seeking, and real sleep timers.

## Requirements

### Requirement: Automatic engine readiness and sequential chapter playback
The playback coordinator SHALL automatically initialize the local TTS engine when Play is triggered while uninitialized, play speakable chapter utterances in order, and advance automatically to the next chapter upon completion.

#### Scenario: Pressing Play from cold engine state
- **WHEN** the user activates Play on an unloaded TTS engine
- **THEN** the coordinator initializes the local engine using the active asset configuration and starts streaming the current sentence without requiring manual initialization

#### Scenario: Advancing automatically across chapter boundaries
- **WHEN** playback completes the final utterance of the current chapter and another chapter follows
- **THEN** playback loads the next chapter's utterances and continues seamlessly while updating saved reading progress

### Requirement: Timed pause segment playback without TTS invocation
When playback encounters a non-speakable segment such as punctuation-only lines or scene dividers, the coordinator SHALL highlight the corresponding sentence range, wait for the segment's pause duration, and advance without invoking TTS.

#### Scenario: Playing across a punctuation-only or scene-break line
- **WHEN** the active utterance is marked non-speakable with a `500 ms` or `800 ms` pause
- **THEN** the Reader highlights that line for the pause duration and advances cleanly to the next utterance without sending text to the speech engine

### Requirement: Reader sentence-range highlight and smart auto-scroll
The Reader SHALL highlight the active sentence range spanning merged short sentences, keep the active sentence scrolled into view automatically, and pause auto-scrolling when the user scrolls manually while surfacing a `"Quay lại câu đang phát"` action.

#### Scenario: User scrolls away during active playback
- **WHEN** the user manually scrolls the Reader list to inspect another passage while audio is playing
- **THEN** auto-scroll suspends and a floating `"Quay lại câu đang phát"` button appears to jump back and re-enable auto-scroll

### Requirement: Millisecond seek and real sleep timer including end of chapter
The player SHALL support `±15s` seeking and scrub-bar jumps across utterances (resolving cached audio immediately or jumping to the target utterance when uncached) and a countdown sleep timer supporting both fixed durations and `"Hết chương hiện tại"`.

#### Scenario: Sleep timer set to End of chapter
- **WHEN** the user selects `"Hết chương hiện tại"` on the sleep timer during active playback
- **THEN** playback stops automatically once the final utterance of the active chapter finishes instead of advancing to the next chapter

### Requirement: Adaptive streaming vs pre-render by weighted avgRTF
The coordinator SHALL record synthesis elapsed and audio durations into the shared telemetry tracker to compute weighted `avgRTF`, and under `Auto` synthesis policy SHALL stream with `N = 2` lookahead when `avgRTF < 0.85` (or unmeasured), deepen lookahead to `N = 4` when `0.85 <= avgRTF < 1.30`, and pre-render the chapter archive before starting playback when `avgRTF >= 1.30` unless the user overrides the policy.

#### Scenario: Deep-buffer and auto pre-render thresholds
- **WHEN** cumulative `avgRTF` rises into `[0.85, 1.30)` or `>= 1.30` under `Auto` policy for an uncached chapter
- **THEN** the coordinator switches lookahead to `4` utterances in `[0.85, 1.30)` and pre-renders the full chapter archive before starting playback when `avgRTF >= 1.30`

### Requirement: Pauseable multi-chapter pre-render queue
The system SHALL support queueing one or more chapters (e.g., next `N` chapters or an entire book) to render into pinned `chapter.wav` archives with per-chapter progress reporting, pause/resume/cancel controls, and persistence of completed chapters across app restarts.

#### Scenario: Queueing and pausing multi-chapter pre-render
- **WHEN** the user queues multiple chapters for offline pre-rendering and pauses or cancels mid-queue
- **THEN** already-completed chapters remain saved and pinned as `chapter.wav` archives while pending chapters can be resumed later without re-rendering finished chapters

### Requirement: Serial priority-queued TTS execution and owner-scoped cancellation
The system SHALL serialize all speech engine initialization and synthesis requests through a shared priority scheduler with foreground (`high`) and background (`low`) lanes, and cancelling an owner SHALL only cancel that owner's queued or exclusive active work without aborting unrelated tasks.

#### Scenario: Transitioning to a partially pre-rendered chapter during streaming playback
- **WHEN** chapter playback advances to a chapter where initial utterances are already cached and background pre-rendering is actively synthesizing a later utterance
- **THEN** playback immediately starts from the cached initial utterances without cancelling background pre-rendering and appends newly completed utterances as they become available

#### Scenario: Concurrent playback and voice preview requests never collide
- **WHEN** live playback, voice preview, and background offline pre-rendering are active within the same session
- **THEN** all synthesis calls execute one at a time on the native engine without triggering concurrent-busy errors

### Requirement: In-flight utterance deduplication and preemption retry
Duplicate synthesis requests sharing an utterance identity SHALL join the active request and promote its priority to `high` instead of re-synthesizing, whereas distinct `high` requests MAY preempt an active `low` request so background pre-rendering retries silently without failing.

#### Scenario: Playback reaches an utterance currently synthesizing in the background
- **WHEN** live playback lookahead requests an utterance that background offline pre-rendering is already synthesizing
- **THEN** the scheduler promotes that active request to `high` priority and returns the shared synthesis output to both callers without duplicate inference or failure

#### Scenario: Seeking to an uncached utterance preempts background work cleanly
- **WHEN** the user seeks to an uncached utterance while background pre-rendering is synthesizing a different utterance
- **THEN** the active `low` synthesis is interrupted to execute the `high` seek target first, and background pre-rendering automatically retries the interrupted utterance once the foreground queue drains

### Requirement: Pre-render archive reuse under slow-device policy
When slow-device pre-render mode is active (`avgRTF >= 1.30` under `Auto` or manual pre-render override), playback SHALL wait for complete chapter archive assembly before starting audio output while reusing all already-cached utterances and joining any in-flight background utterance for that chapter.

#### Scenario: Slow-device playback starts on a partially pre-rendered chapter
- **WHEN** playback begins in pre-render mode on a chapter with `14` utterances already cached and utterance `15` currently synthesizing in the background
- **THEN** pre-playback preparation begins progress at `14` completed utterances, joins utterance `15` at `high` priority via deduplication, synthesizes only remaining uncached utterances, and begins playback once the chapter archive finishes assembling
