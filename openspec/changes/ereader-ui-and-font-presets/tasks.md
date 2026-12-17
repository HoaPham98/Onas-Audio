# Tasks

## 1. `google_fonts` Presets & Three-Layer Design Tokens

- [x] 1.1 Add a font-preset resolver in `apps/onas_app/lib/theme/onas_theme.dart` using the existing `package:google_fonts` (`GoogleFonts.beVietnamPro`, `GoogleFonts.outfit`, `GoogleFonts.dmSans`, `GoogleFonts.newsreader`) with safe system-font fallback and `allowRuntimeFetching = false` in tests; verify `dart analyze` (`BypassSandbox: true`) succeeds.
- [x] 1.2 Refactor `apps/onas_app/lib/theme/onas_theme.dart` to expose Primitive, Semantic, and Component token layers (`OnasPrimitives`, `OnasPalette.ereaderCream`, `OnasComponentTokens`), add `OnasLightPreset.ereaderCream`, and expand `ReaderFontFamily` to `beVietnamPro`, `outfitDmSans`, and `newsreader` with unit tests verifying contrast and token resolution (`dart analyze` + `flutter test test/theme/`).
- [x] 1.3 Update `apps/onas_app/lib/data/audiobook_repository.dart` (and Drift settings serialization if needed) to persist all three `ReaderFontFamily` presets and `OnasLightPreset.ereaderCream`, mapping legacy `'sans'`/`'serif'` values cleanly; verify with `flutter test` on repository persistence tests.

## 2. E.reader Shared Visual Primitives & Adaptive Shell

- [x] 2.1 Create reusable `E.reader` decorative painters (`EreaderOrbPainter`, `HerringboneBadgePainter`) and 2-hairline top chrome widget under `apps/onas_app/lib/widgets/ereader_chrome.dart`, wrapped in `RepaintBoundary` and `ExcludeSemantics`; verify with `dart analyze` and widget golden/render checks.
- [x] 2.2 Update `apps/onas_app/lib/screens/onas_shell_screen.dart` to adapt the `E.reader` navigation chrome cleanly across Compact (`< 600dp`), Medium (`600–839dp`), Expanded (`>= 840dp`), and Foldable hinge postures (`verticalHinge` / `horizontalHalfOpenedHinge`); verify with `flutter test` across `375×812`, `812×375`, and `1280×800` viewports.

## 3. Library, Hybrid Reader + Audio, and Font Preset UI

- [x] 3.1 Redesign `apps/onas_app/lib/screens/library_screen.dart` for `E.reader` layered cream-and-charcoal book selection (search, EPUB import, book index stepper `01 / 02 / 03`, chapter TOC with pre-render status, and delete confirmation); verify Library widget tests pass (`flutter test`).
- [x] 3.2 Update `apps/onas_app/lib/screens/reader_screen.dart` and `apps/onas_app/lib/widgets/player_sheets.dart` with the layered charcoal reading sheet (`🎙️ / ◐ / Aa⌄` toolbar, synced sentence highlight, inline audio scrubber + cream credits/tabular timer footer on Compact, side-by-side Audio Dock on Expanded/verticalHinge, and split controls on Tabletop); verify `Aa` switches all 3 font presets (`Be Vietnam Pro`, `Outfit + DM Sans`, `Newsreader`) and `flutter test` passes.
- [x] 3.3 Update `apps/onas_app/lib/screens/voices_engine_screen.dart` to surface `OnasLightPreset.ereaderCream` and the three `ReaderFontFamily` presets in Reading Appearance settings alongside existing ViPocket ONNX engine controls; verify with `dart analyze` and `flutter test`.

## 4. Accessibility & Final Verification

- [x] 4.1 Run `flutter_a11y_agent` audit on the updated Library, Reader, Player, and Settings screens to verify `>= 48×48dp` touch targets, `>= 4.5:1` contrast, `Semantics` labels, and reduced-motion compliance.
- [x] 4.2 Update `knowledge/design/ui-responsive-system.md` and `knowledge/log.md` to document the `E.reader` token system and 3-preset Vietnamese typography, then run full `dart analyze` and `flutter test` in `apps/onas_app` (`BypassSandbox: true`).
