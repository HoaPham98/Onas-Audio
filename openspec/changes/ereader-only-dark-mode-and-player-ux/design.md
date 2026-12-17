# Design

## Context

See [proposal.md](./proposal.md) for motivation. `apps/onas_app` currently splits `ThemeData` across legacy `OnasLightPreset` (`ivoryOnSand`, `tonalStone`), legacy `OnasPalette.dark`, and `ereaderCream` (`usesEreaderLayout`), duplicates player controls in a modal `FullPlayerView`, omits sleep timer access on compact Reader screens, and places the compact book detail CTA at the bottom of a single non-virtualized `ListView`. This change stays strictly inside `apps/onas_app` UI/theme/settings layers and `knowledge/`; `crates/onas-core` and `third_party/audio.cpp` are untouched (consistent with `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/devops/cicd-native-assets.md`).

## Goals / Non-Goals

**Goals:**
- Standardize the entire app on the layered *E.reader* design system in both Light (`OnasPalette.ereaderCream`) and Dark (`OnasPalette.ereaderDark`) under `ThemeMode`.
- Retire `FullPlayerView` and route `MiniPlayerBar` taps directly to the **Đọc & nghe** (`ReaderScreen`) tab.
- Provide **Hẹn giờ tắt** (`Sleep Timer`) alongside **Tốc độ** (`Speed`) in `EreaderCompactAudioFooter`.
- Pin `"Đọc & Nghe tiếp"` / `"Bắt đầu đọc & nghe"` outside the scrollable chapter TOC in compact `LibraryScreen` book detail.

**Non-Goals:**
- Changing Rust TTS synthesis, audio caching, or `hook/build.dart` native asset bundling.
- Modifying `ReaderFontFamily` presets (`Be Vietnam Pro`, `Outfit + DM Sans`, `Newsreader`).

## Decisions

### 1. *E.reader*-Only Light + Dark Token Architecture
- **Decision**: Remove `OnasLightPreset` (`ivoryOnSand`, `tonalStone`) and legacy `OnasPalette.dark`; keep `ThemeMode` (`system`, `light`, `dark`) backed by `OnasPalette.ereaderCream` (Light) and `OnasPalette.ereaderDark` (Dark).
- **Dark Palette Values** (3-layer token mapping with >= 4.5:1 WCAG AA contrast):
  - `background` (outer obsidian frame): `#141210`
  - `surface` (docks, pills, secondary cards): `#1F1D1A`
  - `sheetSurface` (elevated charcoal reading & list sheet): `#2A2825`
  - `foreground` / `onSheetSurface`: `#F2EDE2` (warm off-white)
  - `primary` (muted metadata): `#A8A095`
  - `accent`: `#DF5149` (coral), `onAccent`: `#171717`
  - `secondary`: `#F19992` (soft coral readable on dark surfaces)
  - `chromeHairline`: `#F2EDE2` at `0.14` alpha (`OnasComponentTokens.forPalette` switches `chromeHairline` by `isDark`, and uses `sheetSurface` / `#141210` contrast for Reader's sheet contrast toggle).
- **Settings Persistence**: `AudiobookRepository` / `AppSettings` no longer need a multi-preset selector UI; if `light_preset` key exists in SQLite/JSON settings from older versions, safely ignore it on read.
- **Alternative Considered**: Dropping Dark Mode completely. Rejected because Dark Mode fits *E.reader*'s two-layer elevation cleanly via semantic token swap without duplicating any widget layout.

### 2. Retiring `FullPlayerView` and Routing `MiniPlayerBar` to Reader
- **Decision**: Delete `FullPlayerView`, `_PlayerContextPane`, `_EreaderPlayerStage`, and `_openFullPlayer`. Change `MiniPlayerBar.onExpand` in `OnasShellScreen` to switch `_selectedTab = 1` (`ReaderScreen`). Keep `MiniPlayerBar` visible on Library (`0`) and Settings (`2`) whenever `activeBook != null`, and hidden on Reader (`1`).
- **Alternative Considered**: Keeping `FullPlayerView` as an optional modal. Rejected because it duplicates `EreaderAudioDock` / `EreaderInlineAudioBar` and adds a redundant navigation layer.

### 3. Mobile Footer Speed + Sleep Timer Pills (`EreaderCompactAudioFooter`)
- **Decision**: Place a second compact stadium pill (`Key('ereaderFooterSleepBtn')`) next to `Key('ereaderFooterSpeedBtn')` inside a `Wrap(spacing: 8, runSpacing: 6)` on the left side of `EreaderCompactAudioFooter`, sharing `_sleepTimerLabel` and `_showSleepTimerSheet`. Right side continues to show tabular elapsed and remaining timers.
- **Alternative Considered**: Moving sleep timer into the `Aa` appearance sheet. Rejected because playback timing controls belong next to speed in the audio footer, not typography settings.

### 4. Pinned CTA + Virtualized TOC in Compact Book Detail (`_buildEreaderDetailSheet`)
- **Decision**: Replace the single `ListView` in `_buildEreaderDetailSheet` with a `Column`:
  1. Compact book header (`Danh sách sách`, title, author/chapter/progress metadata, `Xóa sách`, `EreaderHerringboneBadge`) + `Divider` + `"MỤC LỤC CHƯƠNG"` label.
  2. `Expanded(child: ListView.builder(...))` for `_buildEreaderTocRow` items (improving memory/scroll performance on 250+ chapter EPUBs).
  3. Pinned bottom CTA bar (`Container` with subtle top hairline) hosting `_buildEreaderOpenBookButton` (`"Đọc & Nghe tiếp"` / `"Bắt đầu đọc & nghe"`).
- **Alternative Considered**: Placing the CTA inside the top header next to `Xóa sách`. Pinning at the bottom keeps the header uncluttered while guaranteeing zero-scroll access at all times.

## Risks / Trade-offs

- **[Test Churn]** Existing widget tests assert `OnasLightPreset`, `NavigationBar`/`NavigationRail` fallback, and `FullPlayerView` → **Mitigation**: Update `responsive_shell_test.dart`, `onas_theme_test.dart`, and `vipocket_voices_engine_ui_test.dart` to reflect *E.reader*-only Light/Dark behavior and `MiniPlayerBar` -> Reader navigation while keeping all audio/playback/a11y assertions intact.
- **[Compact Height / 2.0x Text Scale]** Pinned header + footer in `_buildEreaderDetailSheet` reduces chapter list height on very short viewports (`< 430dp`) → **Mitigation**: Fall back to a single `ListView` with CTA pinned directly above `"MỤC LỤC CHƯƠNG"` if `constraints.maxHeight < 420`.
