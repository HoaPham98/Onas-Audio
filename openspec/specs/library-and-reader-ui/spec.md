# library-and-reader-ui Specification

## Purpose

Defines the core Onas audiobook user interfaces inside the responsive shell: Library management, Synced Reader & Player (Mini-Player and Full Player), and Voices & Engine Manager.

## Requirements

### Requirement: Responsive Library workspace
The Library workspace SHALL display books in an adaptive grid (`2` columns on Compact, `3–4` columns on Medium, `4–6` columns on Expanded/Desktop) with search filtering, per-book reading progress, an EPUB import action, and playback resumption from each book's persisted chapter and sentence position when opened.

#### Scenario: Filtering books in Library
- **WHEN** the user enters a search query in the Library search field
- **THEN** the book grid filters to matching titles or authors while keeping the adaptive column count for the current viewport

#### Scenario: Opening a book from Library resumes persisted progress
- **WHEN** a book has persisted reading progress (such as chapter 50, sentence 12) and the user opens it from the Library grid
- **THEN** the Reader opens at that persisted chapter and sentence position and begins playback from there rather than resetting to chapter 1

#### Scenario: Tapping the currently active book in Library preserves live position
- **WHEN** the user taps the book that is already loaded as active in the player from the Library grid
- **THEN** the app switches to the Reader without resetting its live chapter/sentence position and resumes playback if it was paused

### Requirement: Reader with chapter table of contents and synced sentence highlight
The Reader workspace SHALL render chapter text in a calm, cardless editorial layout with user-selectable Book Page (continuous paragraph prose) and Focus (spacious synced lines) modes, highlight the currently playing sentence range, allow tapping any sentence to play from it, and provide access to the chapter table of contents (inline left pane on Expanded/Foldable TwoPane, modal/sheet on Compact).

#### Scenario: Active sentence highlight during playback
- **WHEN** playback advances to a sentence in the active chapter
- **THEN** the Reader visually highlights that sentence using the theme accent token without obscuring surrounding text

#### Scenario: Active sentence highlight in Editorial Book Page mode
- **WHEN** playback advances to a sentence range in Book Page mode
- **THEN** sentences belonging to the same paragraph flow continuously inside a centered reading column (`maxWidth <= 680dp`), headings and quotes follow semantic typography, the active sentence range is softly highlighted with the theme accent token, and tapping any sentence starts playback from that sentence

#### Scenario: Switching between Book Page and Focus reading modes with typography controls
- **WHEN** the user opens the Reader appearance control (`Aa`) and switches between Book Page and Focus mode or adjusts font size (`15–24sp`) and serif/sans font style
- **THEN** the Reader updates immediately without losing reading position, honors `MediaQuery.disableAnimationsOf(context)`, and persists the selected preferences across app restarts

#### Scenario: Auto-scrolling reliably on chapter change, resume, and off-screen jumps
- **WHEN** the user switches chapters, opens the Reader while playback is mid-chapter, or playback jumps to a sentence outside the currently mounted viewport while auto-scroll is active
- **THEN** the Reader automatically scrolls to bring the active sentence cleanly into view (mounting off-screen items via two-phase scroll when necessary) without inheriting the previous chapter's scroll offset, while still pausing auto-scroll on manual user drag and offering the resume-follow button

### Requirement: Persistent Mini-Player and Full Player controls
The shell SHALL display a persistent Mini-Player when a book is loaded, allowing expansion to a Full Player with Play/Pause, `-15s`/`+15s` seek, playback speed (`0.8x`–`2.0x`), offline chapter pin, and sleep timer controls without exposing a placeholder voice selector.

#### Scenario: Expanding Mini-Player to Full Player
- **WHEN** the user activates the persistent Mini-Player
- **THEN** the Full Player opens showing book cover, current chapter/sentence context, scrub bar, speed/sleep-timer/offline-pin controls, and tabular time readout

### Requirement: Voices and Engine Manager workspace
The Voices & Engine Manager workspace SHALL allow the user to configure local model assets, CPU thread count, theme mode, and test live on-device TTS synthesis with real-time latency telemetry (`TTFA`, `RTF`, `underruns`).

#### Scenario: Running live TTS verification from Voices & Engine Manager
- **WHEN** the user initializes the local TTS engine and submits text to synthesize
- **THEN** the workspace streams playback and displays live tabular telemetry metrics for the utterance
