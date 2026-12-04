# audio-player-controls-ux Specification

## Purpose
Enhances the persistent mini-player bar and full-screen audiobook player controls with buffered timeline scrubbing, quick skip and chapter navigation, bottom-sheet tool pickers, live sleep-timer feedback, inline error recovery, and accessible touch targets.

## Requirements

### Requirement: Enhanced MiniPlayerBar Feedback and Quick Rewind
`MiniPlayerBar` SHALL render a top hairline progress indicator showing current position and buffered headroom, display book cover artwork with fallback, provide a `>= 48dp` `-15s` quick-rewind button, and show a loading indicator on Play/Pause while initializing or buffering.

#### Scenario: Quick rewind and buffering feedback in MiniPlayerBar
- **WHEN** a book is active in `MiniPlayerBar`
- **THEN** tapping the `-15s` quick-rewind button seeks backward by 15 seconds, and when `isInitializingEngine` or `isBuffering` is `true` a compact progress ring appears around the Play/Pause control

#### Scenario: Book cover artwork fallback in MiniPlayerBar
- **WHEN** the active book has a valid `coverImagePath` on disk
- **THEN** `MiniPlayerBar` displays that image thumbnail, falling back to `book.coverColor` with the book icon when absent or unreadable

### Requirement: Debounced Buffered Scrubber and Audiobook Transport Row
`FullPlayerView` SHALL defer seek commits until drag completion (`onChangeEnd`) while displaying live drag preview timestamps and cached/prefetched `secondaryTrackValue`, paired with a 5-button transport row (`Prev Chapter`, `-15s`, `Play/Pause`, `+15s`, `Next Chapter`).

#### Scenario: Smooth scrubbing without mid-drag audio restarts
- **WHEN** the user drags the progress `Slider` inside `FullPlayerView`
- **THEN** the elapsed timestamp updates locally during drag and `seekBySeconds` is dispatched only once on `onChangeEnd`

#### Scenario: Chapter navigation buttons respect chapter boundaries
- **WHEN** the user is on chapter `0` or the final chapter
- **THEN** `Prev Chapter` or `Next Chapter` respectively exposes a disabled state while the remaining `4` transport buttons stay active

### Requirement: Action Dock with Bottom Sheets and Live Sleep Countdown
`FullPlayerView` SHALL replace inline dropdown menus with a 4-button Action Dock (`Speed`, `Voice`, `Sleep Timer`, `Offline Pin`) that opens dedicated bottom sheets and surfaces current speed, live `MM:SS` sleep countdown, and chapter pin/cache status on the dock tiles.

#### Scenario: Opening speed and sleep-timer bottom sheets from Action Dock
- **WHEN** the user taps the Speed or Sleep Timer tile in the Action Dock
- **THEN** a modal bottom sheet opens with preset speed chips + fine slider (`0.8x–2.0x`) or sleep duration options including `"Hết chương hiện tại"`, and the active countdown displays live on the Sleep Timer tile

### Requirement: Inline Playback Error Banner and Reduced-Motion Accessibility
`FullPlayerView` SHALL display an inline error banner with a `"Thử lại"` action whenever `playbackError` is non-null, honor system Reduced Motion settings, and provide WCAG 2.1 AA touch targets (`>= 48x48dp`) and semantics across all player controls.

#### Scenario: Inline error recovery without modal interruption
- **WHEN** engine initialization or synthesis fails and sets `playbackError`
- **THEN** an inline banner renders above the transport controls with the error description and a `"Thử lại"` button that clears the error and retries playback
