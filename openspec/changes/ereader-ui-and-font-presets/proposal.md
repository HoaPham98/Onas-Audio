# Proposal

## Why

The current `onas_app` interface relies on standard Material card patterns that feel visually generic. Adopting the `E.reader` layered Swiss-editorial aesthetic (warm cream `#F5ECE2`, matte charcoal `#4A4A4A`, coral vermilion `#DF5149`, 2-hairline chrome, and geometric accents) alongside three Vietnamese-optimized typography presets gives Onas Audio a distinctive, craft-focused identity without sacrificing offline reading or synced TTS usability across mobile, foldable, tablet, and desktop screens.

## What Changes

- Introduce a three-layer design token structure (primitive → semantic → component) in `apps/onas_app/lib/theme/onas_theme.dart` featuring the `E.reader` palette (`#F5ECE2` cream canvas, `#4A4A4A` charcoal sheets, `#DF5149` coral accent, and a low-glare dark counterpart) while keeping existing theme switching intact.
- Expand `ReaderFontFamily` and `ThemeController` (persisted via Drift) from two options (`serif`, `sans`) to three selectable presets:
  1. `Be Vietnam Pro` (clean Vietnamese-first geometric sans for UI and reading)
  2. `Outfit + DM Sans` (geometric display numerals/headings paired with `DM Sans` UI/body)
  3. `Newsreader` (long-form editorial serif for chapter prose paired with `Be Vietnam Pro` UI)
- Update `LibraryScreen`, `ReaderScreen`, `OnasShellScreen`, `MiniPlayerBar` / `FullPlayerView`, and `VoicesEngineScreen` to implement the `E.reader` layered sheet layout, inline `🎙️ / ◐ / Aa` reader toolbar, and adaptive wide/foldable split panes (`OnasTwoPane`).

## Capabilities

### New Capabilities

- None.

### Modified Capabilities

- `responsive-app-shell`: Add `E.reader` theme tokens (primitive/semantic/component layers) and `E.reader` adaptive shell/foldable presentation rules alongside existing Warm Paper and Low-Glare Slate baselines.
- `library-and-reader-ui`: Expand Reader typography controls (`Aa` and Settings) to three persisted Vietnamese-friendly font presets (`Be Vietnam Pro`, `Outfit + DM Sans`, `Newsreader`), and update Library, TOC/Detail, and Hybrid Reader + Audio layouts to use the `E.reader` layered paper-and-charcoal visual system.

## Impact

- **Affected code (`apps/onas_app`):**
  - `lib/theme/onas_theme.dart` (token layers, `E.reader` light/dark palettes, 3-way `ReaderFontFamily`)
  - `lib/data/onas_database.dart` & `lib/data/audiobook_repository.dart` (persist the 3 font presets and `E.reader` preset)
  - `lib/screens/onas_shell_screen.dart`, `lib/screens/library_screen.dart`, `lib/screens/reader_screen.dart`, `lib/screens/voices_engine_screen.dart`, `lib/widgets/player_sheets.dart`
  - `pubspec.yaml` (reuses existing `google_fonts: ^9.0.0` dependency to resolve `Be Vietnam Pro`, `Outfit`, `DM Sans`, and `Newsreader`)
- **Authoritative Knowledge Base (`knowledge/`):**
  - Consulted `knowledge/index.md`, `knowledge/design/ui-responsive-system.md`, and `knowledge/architecture/monorepo-flutter-rust.md`.
  - **Architecture & C ABI:** Unaffected. No changes to `crates/onas-core`, `flutter_rust_bridge` bindings, or `audio.cpp` C ABI (`>= 0.5.0`).
