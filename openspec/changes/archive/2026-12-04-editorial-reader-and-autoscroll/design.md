# Design

## Context

See `proposal.md` for motivation. Drift already stores `Paragraphs(id, chapterId, orderIndex, kind)` and `Sentences(id, chapterId, paragraphId, orderIndex, displayText, durationSeconds)` in `apps/onas_app/lib/data/onas_database.dart`. Currently, `AudiobookRepository.loadChapterSentences` drops `paragraphId` and `paragraphKind`, and `ReaderScreen` renders a flat `ListView.separated` of bordered sentence cards.

## Goals / Non-Goals

**Goals:**
- Preserve all Warm Paper Ivory / Paperwhite Stone / Low-Glare Slate color tokens (`knowledge/design/ui-responsive-system.md`) and WCAG AA (`>= 4.5:1`) contrast in both Book Page and Focus modes.
- Group sentences into paragraphs cleanly (`_ParagraphBlock`) so Book Page mode renders authentic continuous prose using `Text.rich` + `TapGestureRecognizer` (properly disposed in widget state to prevent leaks).
- Make auto-scroll 100% reliable across chapter transitions, initial Reader mount, manual seek jumps, and long chapters with lazy `ListView.builder`.
- Persist reader display preferences (`readerViewMode`, `readerFontSize`, `readerFontFamily`) in Drift `app_settings` via `AudiobookRepository`.
- Keep `crates/onas-core` and `audio.cpp` C ABI untouched.

**Non-Goals:**
- Full EPUB HTML/CSS engine rendering (images/tables/footnotes inline); this focuses on clean typographic audiobook prose from parsed paragraphs and sentences.
- Word-level karaoke timing (highlight remains synchronized to the active sentence/utterance range).

## Decisions

1. **Carry `paragraphId` and `paragraphKind` on `Sentence` (backwards-compatible optional fields):**
   - `Sentence({required id, required text, durationSeconds = 6, paragraphId, paragraphKind = 'body'})`.
   - When `paragraphId == null` (e.g. legacy/sample data), consecutive sentences group cleanly or treat each block as a paragraph (`id` fallback) without breaking any existing tests.

2. **Hybrid Reader Modes (`ReaderViewMode.bookPage` default, `ReaderViewMode.focus`):**
   - **Book Page mode:** Centered `ConstrainedBox(maxWidth: 680)` column, editorial chapter title block (chapter overline + display title + thin divider), `ListView.builder` over grouped `_ParagraphBlock`s:
     - `heading` blocks: bold editorial subheading spacing.
     - `quote` blocks: italic serif with left border accent & gentle indent.
     - `body` blocks: `Text.rich` joining sentences with single spaces; active sentence range uses `backgroundColor: palette.accentSoft` + subtle `FontWeight.w500` + optional thin `3dp` left indicator bar along the active paragraph.
     - Each sentence `TextSpan` binds a `TapGestureRecognizer` stored and disposed in a stateful `_InteractiveParagraph` widget so tapping any sentence seeks/plays immediately without leaking recognizers.
   - **Focus mode:** Borderless spacious utterance/sentence rows (`padding: vertical 14`), active range rendered crisp at full foreground contrast + left accent bar + slight weight emphasis, inactive sentences rendered in `palette.primary` (preserving `>= 4.5:1` contrast).

3. **Two-Phase Deterministic Auto-Scroll:**
   - Stop reusing a single `PageStorageKey('reader_sentence_list')` across chapters: track chapter transitions explicitly (`widget.chapter.id != oldWidget.chapter.id`), reset `_autoScrollPaused = false`, and immediately trigger scroll to the new chapter's active sentence.
   - When `_scrollToActive({bool immediate = false})` runs (on `initState`, chapter change, `activeRangeStart` change while `!_autoScrollPaused`, `isPlaying` becoming `true`, or tapping the "Quay lại câu đang phát" FAB):
     - **Phase 1 (Target mounted):** Look up `_blockKeys[targetBlockIndex]?.currentContext`. If non-null, compute exact offset (in Book Page mode, if the paragraph is tall, refine using `RenderParagraph.getBoxesForSelection` for the active sentence span) and scroll smoothly (`alignment: 0.28`, `duration: disableAnimations || immediate ? Duration.zero : 280ms`).
     - **Phase 2 (Target off-screen / not mounted):** Estimate scroll offset `(targetBlockIndex / totalBlocks) * _scrollController.position.maxScrollExtent`, call `_scrollController.jumpTo(estimated.clamp(0, maxScrollExtent))` (guarded by `_programmaticScrolling`), then schedule a post-frame pass to run Phase 1 once the target block mounts (capped at 2 retries).

4. **Reader Appearance (`Aa`) Control:**
   - Compact `IconButton` (`>= 48x48dp`, tooltip `'Cỡ chữ & kiểu đọc'`, `Semantics` label) in the Reader header alongside the TOC button (on Compact) opening a modal bottom sheet / popover with:
     - Mode segmented toggle: **Trang sách** (`bookPage`) / **Tập trung** (`focus`)
     - Font style toggle: **Serif** / **Sans**
     - Font size stepper/slider: `15`–`24` (`18` default)
   - Persisted in `AudiobookRepository` `app_settings` (`readerViewMode`, `readerFontSize`, `readerFontFamily`).

## Risks / Trade-offs

- **[Risk] `TapGestureRecognizer` memory leak if recreated on every `build()` without disposal** -> Mitigation: Encapsulate paragraph spans inside a dedicated `StatefulWidget` (`_InteractiveParagraph`) that owns and disposes its `List<TapGestureRecognizer>` in `didUpdateWidget` and `dispose`.
- **[Risk] Long single-paragraph chapters could cause `ensureVisible` on the paragraph block to place the active sentence off-screen** -> Mitigation: Compute the active sentence's vertical `y` offset within the paragraph via `RenderParagraph.getBoxesForSelection` and scroll `_scrollController` directly to `paragraphTop + sentenceY - viewportHeight * 0.28`.
- **[Risk] Existing widget tests in `responsive_shell_test.dart` look up Reader sentence widgets or auto-scroll FAB** -> Mitigation: Keep `Semantics` labels, tap-to-select sentence behavior, and the `Quay lại câu đang phát` resume-autoscroll FAB contract intact, and expand widget tests to cover Book Page, Focus mode, `Aa` sheet, and chapter-switch auto-scroll.
