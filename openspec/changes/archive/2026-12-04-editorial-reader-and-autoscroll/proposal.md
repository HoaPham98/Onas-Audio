# Proposal

## Why

The current `ReaderScreen` renders every sentence inside a bordered card (`ListView.separated`), making long-form books feel like a fragmented checklist instead of a calm editorial reading surface, even though Drift already persists paragraph boundaries and semantic kinds (`heading`, `body`, `quote`). Additionally, auto-scroll fails to follow the active sentence after switching chapters because `_SentenceReaderPaneState` returns early on `chapter.id` change without resetting or scrolling, reuses a shared `PageStorageKey`, and relies solely on `Scrollable.ensureVisible` for off-screen lazy items.

## What Changes

- Expose `paragraphId` and `paragraphKind` on `Sentence` in `apps/onas_app/lib/models/audiobook_models.dart` and populate them from Drift's `Paragraphs` table in `AudiobookRepository.loadChapterSentences`.
- Replace per-sentence bordered cards in `apps/onas_app/lib/screens/reader_screen.dart` with a **Hybrid Editorial Reader**:
  - **Book Page mode (default):** Continuous paragraph prose (`Text.rich` with interactive sentence `TextSpan`s, centered max-width `680dp` reading column, editorial chapter header, semantic heading/blockquote styling, soft marker highlight `accentSoft` on the active utterance range, and subtle left accent bar on the active paragraph).
  - **Focus / Lyrics mode (toggleable):** Spacious, borderless reading lines where the active utterance range stands crisp with a left indicator while surrounding sentences gently dim (`>= 4.5:1` accessible contrast on interactive focus/text).
  - **Reader Typography (`Aa`) popover/sheet:** Persisted font size (`15–24sp`), font family (`Serif` / `Sans`), and reading view mode (`Book` / `Focus`) stored in `AppSettings`.
- Fix cross-chapter and long-jump auto-scroll in `ReaderScreen` using per-chapter scroll state, `initState` + chapter-change + play-resume triggers, and two-phase scrolling (estimated jump to mount off-screen items followed by exact `Scrollable.ensureVisible` / `RenderParagraph.getBoxesForSelection` sentence alignment).

## Capabilities

### New Capabilities
- None.

### Modified Capabilities
- `library-and-reader-ui`: Upgrades the Reader workspace requirement from sentence cards to a hybrid editorial book/focus reading surface with persisted typography settings and reliable cross-chapter/off-screen auto-scroll.

## Impact

- **Affected code**: `apps/onas_app/lib/models/audiobook_models.dart`, `apps/onas_app/lib/data/audiobook_repository.dart`, `apps/onas_app/lib/theme/onas_theme.dart` (or dedicated `ReaderPreferencesController`), `apps/onas_app/lib/screens/reader_screen.dart`, `apps/onas_app/lib/screens/onas_shell_screen.dart`, `apps/onas_app/lib/main.dart`, and widget/unit tests in `apps/onas_app/test/`.
- **Architecture & C ABI**: Aligns with [ui-responsive-system.md](file:///d:/projects/onas-audio/knowledge/design/ui-responsive-system.md) and [monorepo-flutter-rust.md](file:///d:/projects/onas-audio/knowledge/architecture/monorepo-flutter-rust.md); **no** changes to `crates/onas-core` or `audio.cpp` C ABI (`>= 0.5.0`).
