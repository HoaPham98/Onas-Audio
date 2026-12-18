# Proposal

## Why

On compact mobile viewports, `LibraryScreen` and `ReaderScreen` currently stack fixed chrome, fixed cream hero/header sections, and fixed sub-headers above small inner scroll boxes, leaving only a cramped dark sheet for scrolling, duplicating book/chapter titles across layers, wrapping `EreaderCompactAudioFooter` into two tall rows, and clipping `_EreaderIndexStepper` ghost numerals on narrow widths. Moving to a unified `CustomScrollView` with **Variant A (Scroll-Away)** collapse restores the full *E.reader* wireframe at rest (`t = 0`), frees maximum reading and browsing viewport area when scrolling, and aligns short-landscape, foldable, and tablet/desktop layouts cleanly.

## What Changes

- **Compact Portrait Unified Scroll & Variant A Scroll-Away (`LibraryScreen`, `ReaderScreen`)**:
  - Replace stacked `Column(fixedHero, Expanded(darkSheet))` layouts on compact portrait (`< 600dp`, non-landscape) with a single `CustomScrollView` using slivers so the cream hero (`_buildEreaderHero` / `_buildEreaderCompactHeader`) and decorative `EreaderOrb` parallax-collapse smoothly to `0dp` (`t: 0 -> 1`) as the user scrolls, expanding the dark sheet to fill the viewport below `EreaderTopChrome` while honoring `MediaQuery.disableAnimationsOf(context)`.
  - Move scrollable sheet headers (Library search + import row, Library detail metadata header, Reader editorial chapter header) into the unified scroll flow instead of pinning them above a tiny inner `ListView`, while keeping the primary `"Đọc & Nghe tiếp"` / `"Bắt đầu đọc & nghe"` CTA pinned on Library detail and `EreaderInlineAudioBar` accessible on Reader.
- **Eliminate Title Duplication & Narrow-Width Stepper Overlap (`LibraryScreen`, `ReaderScreen`)**:
  - In `LibraryScreen` detail view, keep book title, progress, and delete action exclusively inside the charcoal sheet while the cream hero renders author, active book index, ghost numerals, and stepper arrows (matching the *E.reader* wireframe).
  - Hide ghost numerals or reflow `_EreaderIndexStepper` cleanly below `320dp` so ghost digits never collide with the `28dp` rounded top corner of the charcoal sheet.
  - In `ReaderScreen`, remove redundant book/chapter title repetition between `EreaderTopChrome`, `_buildEreaderCompactHeader`, and `_buildEditorialHeader`.
- **Single-Row Compact Audio Footer (`player_sheets.dart`)**:
  - Compact `EreaderCompactAudioFooter` into a single non-wrapping horizontal row (`Speed` + `Sleep Timer` compact pills alongside tabular `elapsed` / `-remaining`) so narrow mobile screens (`375dp` and below) do not double the footer height.
- **Multi-Posture Responsive Reflow (`OnasAdaptiveSpec`, `LibraryScreen`, `ReaderScreen`)**:
  - **Short Landscape (`width >= 560dp && height < 500dp`)**: Disable vertical hero collapse and render side-by-side two-column layouts (prose/list vs. controls/TOC) without vertical overflow.
  - **Medium Tablet Portrait (`600–839dp`, `height >= 500dp`)**: Support adaptive two-pane horizontal split (or keep clean non-cramped proportions) consistent with Expanded (`>= 840dp`) and Foldable `OnasTwoPane` layouts.
  - **Foldable (`postureFlat` vertical hinge & `postureHalfOpened` tabletop) and Expanded (`>= 840dp`)**: Preserve existing hinge-aware and Master-Detail two-pane layouts without applying mobile scroll-collapse.
- **Architecture & C ABI**: Pure Flutter UI/layout change (`apps/onas_app`); no changes to `crates/onas-core` (Rust), `third_party/audio.cpp` C ABI, or Drift database schema. Reference `knowledge/design/ui-responsive-system.md` and `knowledge/architecture/monorepo-flutter-rust.md`.

## Capabilities

### New Capabilities
- None.

### Modified Capabilities
- `library-and-reader-ui`: Adopt unified `CustomScrollView` with Variant A scroll-away hero collapse on compact portrait, eliminate duplicate titles in Library detail and Reader headers, fix narrow `_EreaderIndexStepper` spacing, and preserve two-pane Master-Detail / landscape layouts.
- `responsive-app-shell`: Clarify compact scroll-collapse reduced-motion behavior, short-landscape side-by-side reflow without vertical hero collapse, and Medium/Expanded/Foldable two-pane consistency.
- `audio-player-controls-ux`: Keep `EreaderCompactAudioFooter` on a single horizontal row on compact mobile viewports (`>= 48dp` touch targets, `>= 8dp` spacing) without wrapping into two stacked rows.

## Impact

- **Flutter UI**: `apps/onas_app/lib/screens/library_screen.dart`, `apps/onas_app/lib/screens/reader_screen.dart`, `apps/onas_app/lib/widgets/player_sheets.dart`, `apps/onas_app/lib/layout/onas_adaptive_layout.dart` (if Medium two-pane helper is refined).
- **Tests**: `apps/onas_app/test/ereader/ereader_library_test.dart`, `apps/onas_app/test/ereader/ereader_shell_test.dart`, `apps/onas_app/test/responsive_shell_test.dart`, plus new scroll-collapse, narrow-width, and short-landscape widget tests.
- **Documentation**: `knowledge/design/ui-responsive-system.md` and `knowledge/log.md`.
- **Rust / Native C ABI**: Unchanged.
