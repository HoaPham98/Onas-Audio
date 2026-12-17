# Proposal

## Why

The app currently carries two parallel UI systems (`Warm Paper / Paperwhite Stone / Low-Glare Slate` vs `E.reader`), a separate modal `FullPlayerView` that duplicates the Reader's audio controls, and two compact-mobile UX gaps (no sleep-timer trigger in the mobile Reader footer, and the primary `"Đọc & Nghe tiếp"` CTA sits at the bottom of long multi-hundred-chapter TOCs). Consolidating exclusively on `E.reader` with a dedicated `E.reader` Dark Mode, routing mini-player taps straight to the Reader tab, adding sleep-timer access to the mobile footer, and pinning the book detail CTA eliminates dead UI complexity and fixes real navigation friction.

## What Changes

- **BREAKING** Remove legacy non-`E.reader` visual presets (`OnasLightPreset` values `ivoryOnSand`, `tonalStone`, `OnasPalette.dark` *Low-Glare Slate*) and remove all non-`E.reader` shell/screen fallback branches (`NavigationBar`, `NavigationRail`, `OnasDesktopSidebar`, legacy cards/reader views).
- Introduce **E.reader Dark Mode** (`OnasPalette.ereaderDark` + dark `OnasComponentTokens`), keeping `ThemeMode` (`Hệ thống` / `Sáng` / `Tối`) while rendering the same layered editorial `E.reader` layout across Light and Dark modes.
- **BREAKING** Remove `FullPlayerView` and its modal route (`_openFullPlayer`). Tapping `MiniPlayerBar` switches directly to the **Đọc & nghe** (`ReaderScreen`) tab.
- Add a **Hẹn giờ tắt** (`Sleep Timer`) pill button beside the speed pill inside `EreaderCompactAudioFooter` on mobile viewports, reusing `_showPlaybackSpeedSheet` / `_showSleepTimerSheet` patterns.
- Refactor `_buildEreaderDetailSheet` in `LibraryScreen` to pin `"Đọc & Nghe tiếp"` / `"Bắt đầu đọc & nghe"` outside the scrollable chapter list (using a `ListView.builder` for chapters) so users never have to scroll through 200+ chapters to open a book.
- Reference `knowledge/design/ui-responsive-system.md` (no Rust core or C ABI `audio.cpp` contracts are affected).

## Capabilities

### New Capabilities
- None.

### Modified Capabilities
- `responsive-app-shell`: Replace legacy *Warm Paper* / *Paperwhite Stone* / *Low-Glare Slate* theme requirements with *E.reader*-only Light (`ereaderCream`) and Dark (`ereaderDark`) themes under `ThemeMode`, and standardize all navigation chrome on the 2-hairline `EreaderTopChrome`.
- `audio-player-controls-ux`: Remove `FullPlayerView` modal player requirements, route `MiniPlayerBar` tap to the Reader tab, and add interactive speed and sleep-timer triggers to `EreaderCompactAudioFooter` on compact screens.
- `library-and-reader-ui`: Pin the primary `"Đọc & Nghe tiếp"` / `"Bắt đầu đọc & nghe"` CTA in compact `E.reader` book detail view outside the scrollable chapter TOC (`ListView.builder`).

## Impact

- **Flutter UI & Theme**: `apps/onas_app/lib/theme/onas_theme.dart`, `apps/onas_app/lib/data/audiobook_repository.dart` (settings persistence), `apps/onas_app/lib/screens/onas_shell_screen.dart`, `apps/onas_app/lib/screens/library_screen.dart`, `apps/onas_app/lib/screens/reader_screen.dart`, `apps/onas_app/lib/screens/voices_engine_screen.dart`, `apps/onas_app/lib/widgets/player_sheets.dart`.
- **Tests**: Update and prune legacy preset / `FullPlayerView` / `NavigationBar` / `NavigationRail` tests in `apps/onas_app/test/` and add coverage for `E.reader` Dark Mode, `MiniPlayerBar` -> Reader navigation, mobile footer sleep timer, and pinned detail CTA.
- **Rust / Native C ABI**: Unchanged (`crates/onas-core` and `third_party/audio.cpp` are untouched).
- **Documentation**: Update `knowledge/design/ui-responsive-system.md` and `knowledge/log.md`.
