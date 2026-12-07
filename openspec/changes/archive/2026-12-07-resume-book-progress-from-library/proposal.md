# Proposal

## Why

When the user opens the app and taps a book in the Library (even the single active book they previously listened to up to Chapter 50), `OnasShellScreen._openBookInReader` calls `PlayerController.loadBook(book, autoPlay: true)` with `restoreProgress` defaulting to `false`. That resets `_chapterIndex = 0` and `_sentenceIndex = 0` and immediately overwrites the persisted reading progress in SQLite on the next playback update.

## What Changes

- Default `PlayerController.loadBook(..., {bool autoPlay = true, bool restoreProgress = true})` so opening any book restores its persisted `currentChapterIndex` and `currentSentenceIndex` unless a caller explicitly requests starting from the beginning (`restoreProgress: false`).
- Pass `restoreProgress: true` explicitly in `OnasShellScreen._openBookInReader(book)` and handle tapping the already-active book (`_activeBook?.id == book.id`) without resetting or restarting an already-loaded chapter (switching to the Reader tab and resuming if currently paused).
- Add unit and widget tests covering opening a book with saved progress from the Library and tapping the already-active book while paused or playing.

## Capabilities

### New Capabilities

### Modified Capabilities
- `library-and-reader-ui`: Require opening a book from the Library to restore its persisted chapter and sentence progress (and preserve/resume the active session when tapping the currently loaded book).

## Impact

- **Affected code**: `apps/onas_app/lib/controllers/player_controller.dart`, `apps/onas_app/lib/screens/onas_shell_screen.dart`, and `apps/onas_app/test/`.
- **Architecture & C ABI**: Pure Flutter/Dart controller + UI wiring change; aligns with `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/design/ui-responsive-system.md`. Rust `crates/onas-core` and `audio.cpp` C ABI (`>= 0.5.0`) are unaffected.
