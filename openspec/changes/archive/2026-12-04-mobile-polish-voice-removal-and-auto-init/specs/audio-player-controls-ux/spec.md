# Spec Delta: audio-player-controls-ux

## MODIFIED Requirements

### Requirement: Debounced Buffered Scrubber and Audiobook Transport Row
`FullPlayerView` SHALL defer seek commits until drag completion (`onChangeEnd`) while displaying live drag preview timestamps and cached/prefetched `secondaryTrackValue`, paired with a horizontally centered 5-button transport row (`Prev Chapter`, `-15s`, `Play/Pause`, `+15s`, `Next Chapter`) whose circular buttons and `-15`/`+15` badge labels remain concentrically aligned whether idle or buffering.

#### Scenario: Smooth scrubbing without mid-drag audio restarts
- **WHEN** the user drags the progress `Slider` inside `FullPlayerView`
- **THEN** the elapsed timestamp updates locally during drag and `seekBySeconds` is dispatched only once on `onChangeEnd`

#### Scenario: Chapter navigation buttons respect chapter boundaries
- **WHEN** the user is on chapter `0` or the final chapter
- **THEN** `Prev Chapter` or `Next Chapter` respectively exposes a disabled state while the remaining `4` transport buttons stay active

#### Scenario: Circular transport buttons stay centered during loading and idle states
- **WHEN** `FullPlayerView` renders the 5-button transport row while `isBusy` toggles between `false` and `true`
- **THEN** the center `Play/Pause` button reserves fixed `72x72dp` bounds for its loading ring without shifting adjacent buttons, and the `-15`/`+15` badge numerals remain centered inside their circular icons without clipping the button border

### Requirement: Action Dock with Bottom Sheets and Live Sleep Countdown
`FullPlayerView` SHALL provide a 3-button Action Dock (`Speed`, `Sleep Timer`, `Offline Pin`) that opens dedicated bottom sheets and surfaces current speed, live `MM:SS` sleep countdown, and chapter pin/cache status on the dock tiles without exposing a placeholder voice-picker tile.

#### Scenario: Opening speed and sleep-timer bottom sheets from Action Dock
- **WHEN** the user taps the Speed or Sleep Timer tile in the Action Dock
- **THEN** a modal bottom sheet opens with preset speed chips + fine slider (`0.8x–2.0x`) or sleep duration options including `"Hết chương hiện tại"`, and the active countdown displays live on the Sleep Timer tile
