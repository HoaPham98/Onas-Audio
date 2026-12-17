# Design

## Context

See `proposal.md` for motivation. Currently `apps/onas_app/lib/theme/onas_theme.dart` defines `OnasLightPreset` (`ivoryOnSand`, `tonalStone`), `OnasPalette`, and a binary `ReaderFontFamily` (`serif`, `sans`). `OnasShellScreen`, `LibraryScreen`, `ReaderScreen`, and `player_sheets.dart` render standard Material surfaces and rely on `google_fonts` (or system defaults), which risks network fallback in offline-first scenarios.

This design introduces a three-layer token architecture (Primitive → Semantic → Component) inspired by the `design-system` skill, adds the `E.reader` layered cream-and-charcoal theme (`OnasLightPreset.ereaderCream`), resolves three Vietnamese-friendly font presets directly via the existing `package:google_fonts` dependency (`^9.0.0`), and maps the `E.reader` visual grammar across Compact, Medium, Expanded, and Foldable viewports.

## Goals / Non-Goals

**Goals:**
- Define a three-layer token architecture in `onas_theme.dart` (Primitive → Semantic → Component) so components never reference raw hex values directly.
- Add `OnasLightPreset.ereaderCream` (`#F5ECE2` cream canvas, `#4A4A4A` charcoal sheets, `#DF5149` coral accent) with accessible `>= 4.5:1` contrast and vector-only custom painters for the geometric circles and herringbone zigzag corner badge.
- Expand `ReaderFontFamily` to three persisted presets (`beVietnamPro`, `outfitDmSans`, `newsreader`) resolved via `package:google_fonts`.
- Adapt the `E.reader` layered layout cleanly across `OnasWindowSizeClass` (`compact`, `medium`, `expanded`) and `OnasAdaptiveSpec` foldable postures (`verticalHinge`, `horizontalHalfOpenedHinge`).

**Non-Goals:**
- Modifying `crates/onas-core`, FRB v2 Rust bindings, or `audio.cpp` C ABI (`>= 0.5.0`).
- Removing existing `ivoryOnSand`, `tonalStone`, or `Low-Glare Slate` dark mode support.
- Bundling manual `.ttf` font files into `assets/fonts/` (using `package:google_fonts` instead for faster delivery and smaller binary size).

## Decisions

### 1. Three-Layer Design Token Architecture (`onas_theme.dart`)
- **Primitive Layer (`OnasPrimitives`):** Raw color constants (`cream200: #F5ECE2`, `charcoal700: #4A4A4A`, `coral500: #DF5149`, `ink800: #3D3D3D`, `ghost300: #DEC2B8`, `hairlineDark: #3D3D3D`, `hairlineLight: #8A8A8A`), radius scale (`radiusSheet: 28.0`, `radiusCard: 24.0`, `radiusPill: 999.0`), and spacing scale (`4 / 8 / 12 / 16 / 24 / 32`).
- **Semantic Layer (`OnasPalette`):** Maps primitives to `background`, `surface`, `sheetSurface` (charcoal `#4A4A4A` in `E.reader`), `onSheetSurface` (`#F5F2EE`), `accent` (`#DF5149`), `foreground` (`#3D3D3D`), `border`, and `ghostText`.
- **Component Layer (`OnasComponentTokens`):** Exposes component-specific tokens via `ThemeExtension` (`readerSheetRadius`, `readerSheetBg`, `readerToolbarDivider`, `audioScrubberTrack`, `audioPlayButtonBg`, `chromeHairline`) so widgets read semantic/component tokens without hardcoding hex values.
- **Rationale:** Matches `design-system` best practices and keeps existing `ivoryOnSand` / `tonalStone` presets working through the exact same token contract.

### 2. Three Persisted Font Presets (`ReaderFontFamily`)
- Expand `ReaderFontFamily` enum to:
  - `beVietnamPro` (default): `Be Vietnam Pro` for both UI/display numerals and reading prose.
  - `outfitDmSans`: `Outfit` for display numerals/headings paired with `DM Sans` for body/UI.
  - `newsreader`: `Be Vietnam Pro` for UI/display numerals paired with `Newsreader` serif for long-form reading prose.
- **Font Resolution via `google_fonts`:** Use the existing `google_fonts: ^9.0.0` dependency (`GoogleFonts.beVietnamPro()`, `GoogleFonts.outfit()`, `GoogleFonts.dmSans()`, `GoogleFonts.newsreader()`) to apply each preset dynamically without bundling manual `.ttf` files in `pubspec.yaml`. `google_fonts` caches downloaded font files locally after first load and falls back cleanly to system fonts if offline on first launch.
- **Persistence Migration:** Map legacy Drift string `'sans'` → `beVietnamPro` and `'serif'` → `newsreader` during `loadAppSettings` so existing user preferences migrate seamlessly without a breaking DB schema bump.

### 3. `E.reader` Layered Layout & Adaptive Wide-Screen Reflow
- **Decorative Geometry:** Implement lightweight `CustomPainter` widgets (`EreaderOrbPainter` for solid coral circle + thin coral ring + white inner arc; `HerringboneBadgePainter` for the 80×80 circular diagonal zigzag corner motif) wrapped in `RepaintBoundary` and `ExcludeSemantics` so they add zero accessibility noise or layout cost.
- **Compact (`< 600dp`):** Layered cream upper header + overlapping rounded charcoal sheet (`borderRadius: 28`), inline `🎙️ / ◐ / Aa` reader toolbar, and integrated bottom audio scrubber + cream credits/timer footer.
- **Expanded (`>= 840dp`) & Foldable `verticalHinge`:** `OnasTwoPane` places the cream contextual pane (large book index numeral + coral orb, chapter TOC with pre-render status, and side Audio Dock with `tabular_nums` timer) on one side and the charcoal reading sheet (`maxWidth <= 680dp` prose column) on the other, never crossing the hinge.
- **Foldable `horizontalHalfOpenedHinge` (Tabletop):** Upper pane displays the charcoal reader sheet with active synced sentence; lower pane renders the cream playback controls and scrub bar.

## Risks / Trade-offs

- **Contrast on `#4A4A4A` Charcoal Sheet** → Use `#F5F2EE` for headings/primary text (`~8.3:1` contrast) and `#D6D3CF` for body prose (`~6.2:1`), meeting WCAG AA (`>= 4.5:1`). Coral `#DF5149` is reserved for large numerals, icons, and the circular play button (`>= 3:1` large/UI contrast), not small body text on charcoal.
- **Offline First-Launch Font Fallback** → `google_fonts` caches fonts locally once fetched and falls back to readable system sans/serif fonts if the very first launch occurs offline; in unit/widget tests, set `GoogleFonts.config.allowRuntimeFetching = false` so tests never make network calls.
- **Existing Widget Tests Expecting Old Labels/Widgets** → Update `WidgetTester` assertions incrementally and verify across `375×812`, `812×375`, and `1280×800` viewports.
