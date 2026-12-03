# library-and-reader-ui Specification

## Purpose

Defines the core Onas audiobook user interfaces inside the responsive shell: Library management, Synced Reader & Player (Mini-Player and Full Player), and Voices & Engine Manager.

## Requirements

### Requirement: Responsive Library workspace
The Library workspace SHALL display books in an adaptive grid (`2` columns on Compact, `3–4` columns on Medium, `4–6` columns on Expanded/Desktop) with search filtering, per-book reading progress, and an EPUB import action.

#### Scenario: Filtering books in Library
- **WHEN** the user enters a search query in the Library search field
- **THEN** the book grid filters to matching titles or authors while keeping the adaptive column count for the current viewport

### Requirement: Reader with chapter table of contents and synced sentence highlight
The Reader workspace SHALL display chapter text segmented into sentences, highlight the currently playing sentence, and provide access to the chapter table of contents (inline left pane on Expanded/Foldable TwoPane, modal/sheet on Compact).

#### Scenario: Active sentence highlight during playback
- **WHEN** playback advances to a sentence in the active chapter
- **THEN** the Reader visually highlights that sentence using the theme accent token without obscuring surrounding text

### Requirement: Persistent Mini-Player and Full Player controls
The shell SHALL display a persistent Mini-Player when a book is loaded, allowing expansion to a Full Player with Play/Pause, `-15s`/`+15s` seek, playback speed (`0.8x`–`2.0x`), voice selector, and sleep timer controls.

#### Scenario: Expanding Mini-Player to Full Player
- **WHEN** the user activates the persistent Mini-Player
- **THEN** the Full Player opens showing book cover, current chapter/sentence context, scrub bar, speed/voice/sleep timer controls, and tabular time readout

### Requirement: Voices and Engine Manager workspace
The Voices & Engine Manager workspace SHALL allow the user to configure local model assets, CPU thread count, theme mode, and test live on-device TTS synthesis with real-time latency telemetry (`TTFA`, `RTF`, `underruns`).

#### Scenario: Running live TTS verification from Voices & Engine Manager
- **WHEN** the user initializes the local TTS engine and submits text to synthesize
- **THEN** the workspace streams playback and displays live tabular telemetry metrics for the utterance
