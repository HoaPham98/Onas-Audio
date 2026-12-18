# Tasks

## 1. Compact Audio Footer & Adaptive Layout Helpers

- [x] 1.1 Refactor `EreaderCompactAudioFooter` in `apps/onas_app/lib/widgets/player_sheets.dart` into a single horizontal row (compact `"1×"` speed pill + `"Hẹn giờ"`/`"MM:SS"` sleep pill with `>= 48x48dp` targets and `>= 8dp` spacing alongside tabular `elapsed / -remaining`) so it never wraps into two rows on `320–375dp` viewports, tighten `EreaderInlineAudioBar` `Slider` horizontal padding so the track spans cleanly, and verify with `flutter test test/ereader/ereader_shell_test.dart`
- [x] 1.2 Review and refine `OnasAdaptiveSpec` / `OnasTwoPane` in `apps/onas_app/lib/layout/onas_adaptive_layout.dart` so Medium (`600–839dp`, `height >= 500`) and Short Landscape (`width >= 560 && height < 500`) postures are cleanly distinguishable from Compact Portrait (`< 600dp`, `height >= 500`), and verify with `flutter test test/theme_and_layout_test.dart test/responsive_shell_test.dart`

## 2. LibraryScreen Unified Scroll-Away, Title Deduplication & Multi-Posture Layout

- [x] 2.1 Refactor compact portrait `LibraryScreen` (`apps/onas_app/lib/screens/library_screen.dart`) to use a single `CustomScrollView` with a Variant A scroll-away hero (`0dp` at full collapse, subtle `<= 12%` orb parallax, `28dp -> 0dp` sheet top radius, and `MediaQuery.disableAnimationsOf` guard) for both book list and detail modes while keeping `"Đọc & Nghe tiếp"` / `"Bắt đầu đọc & nghe"` pinned in detail mode
- [x] 2.2 Remove duplicate `ereaderDetailHeroTitle` from `LibraryScreen` detail hero (keeping book title solely in the charcoal sheet) and update `_EreaderIndexStepper` to hide/compact ghost numerals below `320dp` so they never collide with the sheet's rounded top edge
- [x] 2.3 Implement Short Landscape (`height < 500dp`) and Medium (`600–839dp`) two-pane layouts in `LibraryScreen` without vertical hero collapse, and verify all Library behaviors (scroll-collapse, narrow width `< 320dp`, `250`-chapter pinned CTA, landscape, foldable hinge, expanded) via `flutter test test/ereader/ereader_library_test.dart`

## 3. ReaderScreen Unified Scroll-Away, Title Deduplication & Auto-Scroll Sync

- [x] 3.1 Refactor compact portrait `ReaderScreen` (`apps/onas_app/lib/screens/reader_screen.dart`) to use a single `CustomScrollView` with Variant A scroll-away compact cream header (`0dp` at full collapse, `MediaQuery.disableAnimationsOf` guard), deduplicate book/chapter titles between `EreaderTopChrome`, cream header, and `_buildEditorialHeader`, and keep `_buildEreaderToolbar` + `EreaderInlineAudioBar` + `EreaderCompactAudioFooter` accessible
- [x] 3.2 Update `_SentenceReaderPane` auto-scroll (`_scheduleScrollToActive`, `_scrollToExactSentenceInParagraph`) to coordinate with the unified `ScrollController` on compact portrait without jumping back to offset `0` mid-chapter, and implement Short Landscape side-by-side layout (prose left, controls/TOC right) + Medium two-pane layout
- [x] 3.3 Add/update widget tests for compact Reader scroll-away, mid-chapter auto-scroll, reduced-motion, short-landscape, and single-row footer in `apps/onas_app/test/ereader/ereader_shell_test.dart` and `apps/onas_app/test/responsive_shell_test.dart`, and verify with `flutter test test/ereader/ereader_shell_test.dart test/responsive_shell_test.dart`

## 4. Accessibility, Documentation & Full Verification

- [x] 4.1 Audit updated `LibraryScreen`, `ReaderScreen`, and `EreaderCompactAudioFooter` using `flutter_a11y_agent` for `>= 48x48dp` hit targets, `>= 8dp` spacing, contrast, and reduced-motion compliance
- [x] 4.2 Update `knowledge/design/ui-responsive-system.md` and `knowledge/log.md` to document the compact Variant A scroll-away behavior, single-row mobile footer, and multi-posture matrix
- [x] 4.3 Run full static analysis and test suite verification (`dart analyze` and `flutter test --no-pub -j 2` with `ONAS_SKIP_NATIVE_BUILD=1`, plus `openspec validate ereader-scroll-collapse-and-responsive-reflow`)
