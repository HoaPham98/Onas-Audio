# Tasks

## 1. Paragraph Metadata & Reader Preferences Persistence

- [x] 1.1 Add optional `paragraphId` and `paragraphKind` fields to `Sentence` in `apps/onas_app/lib/models/audiobook_models.dart` and populate them from Drift's `Paragraphs` table inside `AudiobookRepository.loadChapterSentences` in `apps/onas_app/lib/data/audiobook_repository.dart`.
- [x] 1.2 Add `ReaderViewMode` (`bookPage`, `focus`), `ReaderFontFamily` (`serif`, `sans`), and `readerFontSize` (`15.0–24.0`, default `18.0`) persistence to `PersistedAppSettings` / `AudiobookRepository` and expose them via `ThemeController` (or `ReaderPreferencesController`), plus unit tests in `apps/onas_app/test/audiobook_repository_test.dart` (`dart analyze` + `flutter test test/audiobook_repository_test.dart`).

## 2. Hybrid Editorial Reader UI & Typography Sheet (`Aa`)

- [x] 2.1 Refactor `apps/onas_app/lib/screens/reader_screen.dart` to replace sentence cards with the centered editorial column (`maxWidth: 680dp`), chapter title header, Book Page mode (continuous paragraph prose via `_InteractiveParagraph` with properly disposed `TapGestureRecognizer`s, heading/quote hierarchy, soft `accentSoft` highlight + active paragraph left bar), and Focus mode (borderless spacious synced lines with accessible contrast).
- [x] 2.2 Add the `Aa` appearance button (`>= 48x48dp`, accessible `Semantics`) and bottom sheet/popover to switch Book Page / Focus mode, Serif / Sans font, and font size (`15–24sp`), wired from `main.dart` / `onas_shell_screen.dart` while honoring `MediaQuery.disableAnimationsOf(context)`.

## 3. Deterministic Two-Phase Auto-Scroll Fix

- [x] 3.1 Implement two-phase auto-scroll in `_SentenceReaderPaneState` (`apps/onas_app/lib/screens/reader_screen.dart`): remove cross-chapter scroll offset leakage, trigger scroll on `initState`, chapter change, `activeRangeStart` change, and play resume, jump-to-estimate when target block is unmounted followed by post-frame exact alignment (`RenderParagraph.getBoxesForSelection` for tall paragraphs), and keep manual-drag pause + `Quay lại câu đang phát` FAB working smoothly.
- [x] 3.2 Add unit/widget tests in `apps/onas_app/test/responsive_shell_test.dart` verifying Book Page prose rendering, Focus mode toggle, `Aa` font size/family controls, tapping an inline sentence in a paragraph, and auto-scroll jumping to the active sentence when switching chapters (`dart analyze` + `flutter test`).

## 4. Accessibility Audit & Full Verification

- [x] 4.1 Invoke `flutter_a11y_agent` on the updated `ReaderScreen` to verify WCAG contrast (`>= 4.5:1`), touch targets (`>= 48dp`), focus traversal, and screen-reader semantics, fixing any findings.
- [x] 4.2 Run `cargo test`, `dart analyze`, `flutter test`, and verify Windows Debug/Release build (`BypassSandbox: true` for Flutter/Dart), then update `knowledge/design/ui-responsive-system.md` and `knowledge/log.md` to record the Hybrid Editorial Reader design.
