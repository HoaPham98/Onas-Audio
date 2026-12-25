# audio-player-controls-ux Specification

## Purpose
Enhances the persistent mini-player bar and full-screen audiobook player controls with buffered timeline scrubbing, quick skip and chapter navigation, bottom-sheet tool pickers, live sleep-timer feedback, inline error recovery, and accessible touch targets.

## Requirements

### Requirement: Enhanced MiniPlayerBar Feedback and Quick Rewind
`MiniPlayerBar` SHALL render a top hairline progress indicator showing current position and buffered headroom against actual chapter duration, display book cover artwork with fallback, provide a `>= 48dp` `-15s` quick-rewind button, and show a loading indicator on Play/Pause while initializing or buffering.

#### Scenario: Quick rewind and buffering feedback in MiniPlayerBar
- **WHEN** a book is active in `MiniPlayerBar`
- **THEN** tapping the `-15s` quick-rewind button seeks backward by 15 seconds, and when `isInitializingEngine` or `isBuffering` is `true` a compact progress ring appears around the Play/Pause control

#### Scenario: Book cover artwork fallback in MiniPlayerBar
- **WHEN** the active book has a valid `coverImagePath` on disk
- **THEN** `MiniPlayerBar` displays that image thumbnail, falling back to `book.coverColor` with the book icon when absent or unreadable

#### Scenario: MiniPlayerBar progress fills full width as actual audio completes
- **WHEN** the active chapter's synthesized or archived audio duration differs from the initial EPUB estimate
- **THEN** `MiniPlayerBar` scales its progress bar against the resolved actual duration so reaching the end of the chapter fills the bar to `100%`

### Requirement: Debounced Buffered Scrubber and Audiobook Transport Row
`FullPlayerView` SHALL defer seek commits until drag completion (`onChangeEnd`) while displaying live drag preview timestamps, actual chapter duration, and cached/prefetched `secondaryTrackValue`, paired with a horizontally centered 5-button transport row (`Prev Chapter`, `-15s`, `Play/Pause`, `+15s`, `Next Chapter`) whose circular buttons and `-15`/`+15` badge labels remain concentrically aligned whether idle or buffering, and a width-responsive pre-render progress indicator.

#### Scenario: Smooth scrubbing without mid-drag audio restarts
- **WHEN** the user drags the progress `Slider` inside `FullPlayerView`
- **THEN** the elapsed timestamp updates locally during drag and `seekBySeconds` is dispatched only once on `onChangeEnd`

#### Scenario: Chapter navigation buttons respect chapter boundaries
- **WHEN** the user is on chapter `0` or the final chapter
- **THEN** `Prev Chapter` or `Next Chapter` respectively exposes a disabled state while the remaining `4` transport buttons stay active

#### Scenario: Circular transport buttons stay centered during loading and idle states
- **WHEN** `FullPlayerView` renders the 5-button transport row while `isBusy` toggles between `false` and `true`
- **THEN** the center `Play/Pause` button reserves fixed `72x72dp` bounds for its loading ring without shifting adjacent buttons, and the `-15`/`+15` badge numerals remain centered inside their circular icons without clipping the button border

#### Scenario: Pre-render progress bar adapts to available width
- **WHEN** `FullPlayerView` displays the chapter pre-render progress indicator
- **THEN** the indicator spans the available bounded width (`maxWidth: 320`) cleanly instead of clipping or remaining narrow on wide screens

### Requirement: Action Dock with Bottom Sheets and Live Sleep Countdown
`FullPlayerView` and the E.reader playback docks SHALL provide Action Dock controls (`Speed`, `Sleep Timer`, `Offline Pin`, and `Background Music / Nhạc nền`) that open dedicated bottom sheets and surface current speed, live `MM:SS` sleep countdown, chapter pin/cache status, and active BGM state without exposing a placeholder voice-picker tile.

#### Scenario: Opening speed and sleep-timer bottom sheets from Action Dock
- **WHEN** the user taps the Speed or Sleep Timer tile in the Action Dock
- **THEN** a modal bottom sheet opens with preset speed chips + fine slider (`0.8x–2.0x`) or sleep duration options including `"Hết chương hiện tại"`, and the active countdown displays live on the Sleep Timer tile

#### Scenario: Opening background music bottom sheet from expanded dock
- **WHEN** the user taps the `"Nhạc nền"` pill inside `EreaderAudioDock`
- **THEN** a modal bottom sheet opens displaying the Off option, imported local `.ogg`/`.mp3` tracks with delete buttons (or an empty-library guidance hint if none have been imported), a `"+ Thêm nhạc nền"` import action, and an independent volume slider (`0%–100%`)

#### Scenario: Opening background music bottom sheet on compact mobile footer
- **WHEN** the user views `EreaderCompactAudioFooter` on a narrow mobile viewport (`<= 360dp`)
- **THEN** a `>= 48x48dp` background music icon button (`music_note` when active, `music_off` when off) is accessible without truncating the Speed, Sleep Timer, or elapsed/remaining labels, and tapping it opens the same background music bottom sheet

### Requirement: Inline Playback Error Banner and Reduced-Motion Accessibility
`FullPlayerView` SHALL display an inline error banner with a `"Thử lại"` action whenever `playbackError` is non-null, honor system Reduced Motion settings, and provide WCAG 2.1 AA touch targets (`>= 48x48dp`) and semantics across all player controls.

#### Scenario: Inline error recovery without modal interruption
- **WHEN** engine initialization or synthesis fails and sets `playbackError`
- **THEN** an inline banner renders above the transport controls with the error description and a `"Thử lại"` button that clears the error and retries playback
