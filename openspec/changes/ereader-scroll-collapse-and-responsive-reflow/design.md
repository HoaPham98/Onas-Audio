# Design

## Context

See `proposal.md` for motivation and scope. All changes are confined to the Flutter presentation layer in `apps/onas_app`; Rust `crates/onas-core`, `third_party/audio.cpp` C ABI, and Drift SQLite schemas are untouched (aligned with `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/devops/cicd-native-assets.md`).

## Goals / Non-Goals

**Goals:**
- Preserve the *E.reader* wireframe at scroll offset `0` on Compact portrait (`375dp`) while collapsing the cream hero to `0dp` (Variant A Scroll-Away) via a single `CustomScrollView` so the dark sheet fills the screen during reading/browsing.
- Eliminate duplicate titles in `LibraryScreen` detail view and `ReaderScreen`, and prevent `_EreaderIndexStepper` ghost numerals from colliding with the sheet corner below `320dp`.
- Keep `EreaderCompactAudioFooter` on a single horizontal row at `375dp` width (`>= 48dp` touch targets).
- Ensure Short Landscape (`height < 500dp`), Foldable (`postureFlat` / `postureHalfOpened`), Medium Tablet (`600–839dp`), and Expanded (`>= 840dp`) postures render cleanly without vertical hero collapse.

**Non-Goals:**
- Changing `OnasPalette` / `OnasComponentTokens` colors or typography presets.
- Adding a pinned 48dp collapsed cream bar (Variant B was rejected in favor of Variant A).
- Modifying audio synthesis, prefetching, or Rust/C++ native build hooks.

## Decisions

### 1. Single `CustomScrollView` + Scroll-Scrubbed Variant A Hero Collapse (Compact Portrait)
- **Choice**: Replace `Column(hero, Expanded(sheet))` on Compact portrait with a `CustomScrollView` driven by one `ScrollController` (`PageStorageKey` preserved). A `SliverPersistentHeader(pinned: false, floating: false)` or `SliverLayoutBuilder` / `ValueListenableBuilder` computes normalized `t = clamp(offset / heroHeight, 0, 1)`:
  - Cream hero + `EreaderOrb` translate subtly (`<= 12%` parallax) and fade/collapse to `0dp` as `t -> 1`.
  - Charcoal sheet top corner radius keeps `28dp` through `t <= 0.75` and scrubs `28dp -> 0dp` over `t` 0.75–1.0 (matching the prototype HTML delayed radius curve) so it docks flush below `EreaderTopChrome` when fully scrolled; the pinned compact Reader toolbar shares the same `ereaderSheetTopRadiusForCollapse` curve.
  - When `MediaQuery.disableAnimationsOf(context)` is `true`, parallax/scale/fade are skipped (`duration: Duration.zero` / linear clip).
- **Alternatives Considered**:
  - *Variant B (48dp Morph Sticky Bar)*: Rejected because the user selected Variant A to maximize vertical reading/list area on small phones.
  - *Nested `NotificationListener` syncing two controllers*: Rejected because nested scrollables cause gesture conflicts and jank on mobile.

### 2. Deduplicated Titles & Narrow-Width Stepper Guard
- **Choice**:
  - In `LibraryScreen` detail (`_ereaderDetailMode == true`), remove `ereaderDetailHeroTitle` from `_buildEreaderHero`; keep author + stepper + ghost indices in the hero, and keep the book title (`ereaderDetailTitle`), metadata, delete button, and chapter list inside the charcoal sheet. Keep `"Đọc & Nghe tiếp"` pinned at the bottom of the detail view outside the scrollable `SliverList`.
  - In `_EreaderIndexStepper`, hide ghost indices when `constraints.maxWidth < 320` instead of wrapping them onto a second line that collides with the charcoal sheet's `28dp` top radius.
  - In `ReaderScreen`, keep `Chương X / N` in `EreaderTopChrome` secondary row, keep the compact book/chapter summary in the collapsing cream header (`_buildEreaderCompactHeader`), and show only the chapter title (without repeating `book.title`) in `_buildEditorialHeader`.

### 3. Single-Row `EreaderCompactAudioFooter` & `EreaderInlineAudioBar` Track Width
- **Choice**:
  - Replace the wrapping `Wrap` of wide text pills (`"Tốc độ: 1×"`, `"Hẹn giờ"`) with compact `48x48dp`-target stadium pills (`"1×"` with `Icons.speed_rounded` and full `Semantics` label, plus `"Hẹn giờ"` or live `"MM:SS"` with `Icons.bedtime_outlined`) in a single `Row` beside the right-aligned tabular `elapsed / -remaining` column, with `>= 8dp` spacing so it never wraps onto two rows even at `320dp`–`375dp`.
  - Tighten `EreaderInlineAudioBar` `Slider` horizontal padding (`padding: EdgeInsets.zero` / compact `overlayRadius`) so the scrubber track spans the available space between `-15s` and `Play/Pause` cleanly instead of appearing short.

### 4. Multi-Posture Layout Matrix
- **Compact Portrait (`< 600dp`, `height >= 500dp`)**: Single `CustomScrollView` + Variant A Scroll-Away.
- **Short Landscape (`width >= 560dp && height < 500dp`)**: Side-by-side two-column layout (Library: compact context/stepper left, book/chapter list right; Reader: prose card left, inline audio + quick TOC/controls right), no vertical hero collapse.
- **Medium (`600–839dp`, `height >= 500dp`) & Expanded (`>= 840dp`) & Foldable**: Use `OnasTwoPane` Master-Detail layout (respecting `verticalHinge` and `horizontalHalfOpenedHinge` tabletop split) with independent pane scrolling and no mobile scroll-collapse.

### 5. Reader Auto-Scroll Compatibility
- **Choice**: `_SentenceReaderPane` shares or coordinates with the `CustomScrollView`'s `ScrollController` on Compact portrait so `_scrollToExactSentenceInParagraph` and `Scrollable.ensureVisible` account for the collapsed hero height without jumping back to offset `0` mid-chapter.

## Risks / Trade-offs

- **[Risk] Auto-scroll offset calculation during hero collapse** -> Mitigation: Compute target scroll offset relative to the unified `ScrollController` and trigger `ensureVisible` / `RenderParagraph.getBoxesForSelection` after layout settles; add widget tests for mid-chapter auto-scroll on `375x812`.
- **[Risk] Existing widget tests asserting `ereaderDetailHeroTitle` or Medium stacked layout** -> Mitigation: Update affected assertions in `test/ereader/ereader_library_test.dart` and `test/ereader/ereader_shell_test.dart` alongside new scroll-collapse and short-landscape tests.
- **[Risk] Touch target regression when compacting `EreaderCompactAudioFooter`** -> Mitigation: Enforce `minWidth: 48, minHeight: 48` on both pills and verify with `flutter_a11y_agent` / `meetsGuideline(androidTapTargetGuideline)`.
