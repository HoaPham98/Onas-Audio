## MODIFIED Requirements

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
