# Tasks

## 1. Restore Book Progress on Library Open

- [x] 1.1 Update `PlayerController.loadBook` (`apps/onas_app/lib/controllers/player_controller.dart`) to default `restoreProgress = true` and add an active-book fast path (or `openOrResumeBook`) that preserves live `_chapterIndex`/`_sentenceIndex` and resumes playback if paused when `book.id == _activeBook?.id`; verify with `dart analyze` (`BypassSandbox: true`).
- [x] 1.2 Update `OnasShellScreen._openBookInReader` (`apps/onas_app/lib/screens/onas_shell_screen.dart`) to call `openOrResumeBook` / `loadBook(book, autoPlay: true, restoreProgress: true)` before switching to the Reader tab; verify with `dart analyze` (`BypassSandbox: true`).

## 2. Regression Tests & Verification

- [x] 2.1 Add unit/widget tests in `apps/onas_app/test/responsive_shell_test.dart` (or `player_controller_test`) verifying: (a) opening a book with persisted `currentChapterIndex`/`currentSentenceIndex` from Library restores that chapter/sentence instead of resetting to 0, and (b) tapping the already-active book preserves live chapter/sentence position and resumes if paused; verify with `flutter test` (`BypassSandbox: true`).
- [x] 2.2 Run full verification (`dart analyze`, `flutter test`, and `cargo test --manifest-path crates/onas-core/Cargo.toml`) and update `knowledge/log.md` if needed.
