# Design

## Context

See `proposal.md` — Why. Currently `PlayerController.loadBook` defaults `restoreProgress` to `false`, and `OnasShellScreen._openBookInReader` calls `loadBook(book, autoPlay: true)` without `restoreProgress: true`. Additionally, tapping the already-active book unconditionally re-runs `loadBook`, resetting or restarting the current chapter even if the live playback position in memory is already accurate or mid-utterance.

This change stays strictly in the Flutter UI/controller layer (`apps/onas_app`) per `knowledge/architecture/monorepo-flutter-rust.md`; no Rust or `audio.cpp` changes are needed.

## Goals / Non-Goals

**Goals:**
- Ensure opening any book from the Library restores its persisted `currentChapterIndex` and `currentSentenceIndex`.
- Ensure tapping the already-active book switches to the Reader without interrupting live playback or losing the in-memory sentence position, resuming if paused.
- Make `restoreProgress = true` the safe default on `PlayerController.loadBook`.

**Non-Goals:**
- Changing SQLite schema (`books.currentChapterIndex`, `books.currentSentenceIndex`, `books.progress` already persist correctly).
- Auto-rewinding finished (`100%`) books to Chapter 1; users keep control via the TOC or sentence tap.

## Decisions

1. **Default `restoreProgress = true` in `PlayerController.loadBook`**:
   - *Rationale*: Every user-facing entry point (`PlayerController` constructor on startup and Library tap) expects to resume where the user left off. Explicit restart (`restoreProgress: false`) remains available for future "Start from beginning" actions.
2. **Short-circuit or preserve live state when tapping the already-active book (`_activeBook?.id == book.id`)**:
   - *Rationale*: `LibraryScreen` receives `Audiobook` snapshots from `watchBooks()`. If the user already has that book loaded (either playing or paused mid-chapter), switching to the Reader tab and calling `resume` (if paused) avoids a redundant DB chapter reload, coordinator restart, and potential race with an in-flight `_persistProgress()` write.
   - *Alternative*: Always reload from `book` with `restoreProgress: true`. Rejected because `book` from the Library stream may lag slightly behind in-memory sentence playback and would restart the active sentence unnecessarily.
   - Implementation: Handle cleanly via a small helper or branch in `OnasShellScreen._openBookInReader` / `PlayerController` (e.g., `openOrResumeBook` or checking `playerController.activeBook?.id == book.id`).

## Risks / Trade-offs

- **[Risk]** A caller expecting `loadBook(book)` to reset a book to Chapter 0 when `restoreProgress` is omitted → **Mitigation**: `Select-String` across `apps/onas_app` confirmed only 1 call site omits `restoreProgress` (`OnasShellScreen._openBookInReader`), which is the exact bug being fixed.
