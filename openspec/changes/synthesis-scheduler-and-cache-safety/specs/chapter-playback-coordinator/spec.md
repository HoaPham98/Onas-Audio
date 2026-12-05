# Spec Delta: chapter-playback-coordinator

## ADDED Requirements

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
