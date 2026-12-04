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
