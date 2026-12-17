# Spec Delta: audio-player-controls-ux

## MODIFIED Requirements

### Requirement: Enhanced MiniPlayerBar Feedback and Quick Rewind
`MiniPlayerBar` SHALL render a top hairline progress indicator showing current position and buffered headroom against actual chapter duration, display book cover artwork with fallback, provide a `>= 48dp` `-15s` quick-rewind button, show a loading indicator on Play/Pause while buffering, and navigate to the Reader workspace when tapped.

#### Scenario: Quick rewind and buffering feedback in MiniPlayerBar
- **WHEN** a book is active in `MiniPlayerBar`
- **THEN** tapping the `-15s` quick-rewind button seeks backward immediately, and while `isInitializingEngine` or `isBuffering` is true the Play/Pause button displays a circular loading indicator without shifting layout

#### Scenario: Book cover artwork fallback in MiniPlayerBar
- **WHEN** an active book has a valid `coverImagePath` or lacks cover artwork
- **THEN** `MiniPlayerBar` displays that image thumbnail, falling back to `book.coverColor` with the book icon when absent or unreadable

#### Scenario: MiniPlayerBar progress fills full width as actual audio completes
- **WHEN** the active chapter's synthesized or archived audio duration differs from the initial EPUB estimate
- **THEN** `MiniPlayerBar` scales its progress bar against the resolved actual duration so reaching the end of the chapter fills the bar to `100%`

#### Scenario: Tapping MiniPlayerBar opens Reader & Listen
- **WHEN** a book is loaded and the user taps the Mini-Player body outside its Play/Pause and `-15s` buttons
- **THEN** the shell switches directly to the Reader & Listen workspace without opening a modal Full Player

### Requirement: Action Dock with Bottom Sheets and Live Sleep Countdown
The side Audio Dock (`EreaderAudioDock`) SHALL provide a 3-button pill dock (`Speed`, `Sleep Timer`, `Offline Pin`) that opens bottom sheets and shows live `MM:SS` sleep countdown without a voice selector; on Compact Reader layouts, `EreaderCompactAudioFooter` SHALL provide interactive Speed (`Tốc độ`) and Sleep Timer (`Hẹn giờ`) pills beside elapsed/remaining timers.

#### Scenario: Opening speed and sleep-timer bottom sheets from Action Dock
- **WHEN** the user taps the Speed or Sleep Timer pill in the Audio Dock or `EreaderCompactAudioFooter`
- **THEN** a modal bottom sheet opens with preset speed chips + fine slider (`0.8x–2.0x`) or sleep duration options including `"Hết chương hiện tại"`, and the active countdown displays live on the Sleep Timer pill without horizontal overflow

## REMOVED Requirements

### Requirement: Debounced Buffered Scrubber and Audiobook Transport Row
**Reason**: The standalone `FullPlayerView` modal player is retired; all playback controls now live directly inside the Reader workspace (`EreaderAudioDock` and `EreaderInlineAudioBar`).
**Migration**: Users tap `MiniPlayerBar` to jump straight to the Reader workspace.

### Requirement: Inline Playback Error Banner and Reduced-Motion Accessibility
**Reason**: Consolidated into `EreaderAudioDock` inside the Reader workspace rather than a separate `FullPlayerView` modal.
**Migration**: `EreaderAudioDock` renders the inline playback error banner (`"Thử lại"`), reduced-motion spinners, and WCAG 2.1 AA touch targets/semantics.
