# Design

## Context

See `proposal.md` for motivation. Current behavior found in the codebase:

- `AudiobookRepository.seedIfEmpty()` (`apps/onas_app/lib/data/audiobook_repository.dart`) inserts all four books from `buildSampleLibrary()` plus chapters, paragraphs, sentences, and packed utterances when the books table is empty.
- `apps/onas_app/lib/main.dart` calls `repo.seedIfEmpty(...)` at startup, then falls back to `buildSampleLibrary().first` as the active book when `watchBooks()` is empty; `OnasApp`'s default `PlayerController` also uses `buildSampleLibrary().first`.
- `LibraryController` defaults to `buildSampleLibrary()` when no repository is supplied; `buildSampleLibrary()` lives in `apps/onas_app/lib/models/audiobook_models.dart`.
- Empty UI states already exist: `LibraryScreen` shows `Chưa có sách. Hãy nhập tệp EPUB đầu tiên để bắt đầu đọc và nghe offline.` / `Không tìm thấy sách phù hợp.`, `ReaderScreen` shows `Chọn một cuốn sách từ Thư viện để đọc.` when `activeBook`/`activeChapter` is null, `MiniPlayerBar` returns `SizedBox.shrink()` when `activeBook == null`, and `OnasAudioHandler` guards null books.
- `PlayerController` already accepts nullable `initialBook` and exposes nullable `activeBook`.
- Tests rely heavily on `buildSampleLibrary()` (player, audio handler, responsive shell, E.reader library/shell tests) and on implicit sample defaults in `LibraryController()` and test harnesses.

## Goals / Non-Goals

**Goals:**
- Fresh installs and empty databases start with zero books; app startup and all screens remain functional without an active book.
- Remove all production references to sample book data.
- Keep sample fixtures available only to tests so existing UI/player test coverage remains green.
- Preserve existing database contents, including previously seeded rows.

**Non-Goals:**
- No database migration or automatic deletion of already-seeded books.
- No changes to EPUB parsing, the Drift schema, TTS/audio engine, Rust crate, or release pipeline.
- No redesign of Library/Reader empty states.

## Decisions

### 1. Delete seeding rather than gate it

Remove `AudiobookRepository.seedIfEmpty()` and its call in `main.dart`. A fresh database stays empty and the existing Library empty state guides the user to import an EPUB.

- **Why:** Seeding is the exact behavior being removed; keeping an unused/debug-only seeding path would leave sample-book data and dead code in the app.
- **Alternative:** a boolean setting to skip seeding — rejected as unnecessary state for behavior that should not exist.

### 2. Existing seeded rows stay untouched

Do not add a migration or startup cleanup that deletes the known sample IDs (`de-men`, `so-do`, `clean-arch`, `truyen-kieu`).

- **Why:** Avoids destructive deletion of user progress and keeps the change safe for existing installs; the user confirmed "chỉ ngừng seed" and can remove books manually.
- **Alternative:** delete by fixed IDs on launch — rejected as destructive.

### 3. Nullable active book at startup

In `main.dart`, compute `Audiobook? activeBook`:

- if `books` is empty -> `null`
- else -> book matching `settings.activeBookId` or `books.first`

Pass it to `PlayerController(initialBook: activeBook)` and change `OnasApp`'s default `PlayerController` construction to `PlayerController()` (no initial book).

- **Why:** Eliminates the only remaining production path that injects sample content when the library is empty, while reusing the nullable handling already present in `PlayerController`, `MiniPlayerBar`, `ReaderScreen`, and `OnasAudioHandler`.
- **Alternative:** keep an in-memory sample book only for the player when empty — rejected because the app would still present sample content not present in the Library.

### 4. Move `buildSampleLibrary()` to a test fixture

Delete `buildSampleLibrary()` from `apps/onas_app/lib/models/audiobook_models.dart` and recreate it in `apps/onas_app/test/support/sample_library.dart`. Update tests that need those books to import the fixture, and make `LibraryController` default to an empty list when no books are supplied (`initialBooks ?? const []`).

- **Why:** Ensures the app bundle and production defaults contain no sample book data or implicit fallback; test coverage keeps using the same realistic 4-book fixture.
- **Alternative:** leave `buildSampleLibrary()` in lib for tests — rejected because production code would retain unused sample-book content and a misleading default.

Affected test files to update (`buildSampleLibrary` imports/usages and default controllers):
- `test/library_controller_test.dart` — inject fixture books for filter test; assert `LibraryController()` starts empty.
- `test/audiobook_repository_test.dart` — remove seeding test; verify fresh DB empty; import a parsed fixture book where persisted books/chapters are needed.
- `test/player_controller_test.dart`, `test/onas_audio_handler_test.dart` — import fixture from `test/support/sample_library.dart`.
- `test/responsive_shell_test.dart` — construct `LibraryController(initialBooks: buildSampleLibrary())` where the test relies on sample books.
- `test/ereader/ereader_test_harness.dart`, `test/ereader/ereader_shell_test.dart`, `test/ereader/ereader_library_test.dart` — update imports and harness defaults to pass fixture books explicitly.

### 5. Add empty-library coverage

Add tests proving the removed-seed behavior:
- Repository: a fresh in-memory `OnasDatabase` exposes zero books before any import.
- Controller: `LibraryController()` with no repository and `LibraryController(repository: freshRepo)` start with zero books.
- Widget: pumping the app/shell with an empty `LibraryController` and `PlayerController()` (no active book) renders the Library empty state and no Mini-Player without throwing.

## Risks / Trade-offs

- **Previously seeded books persist on upgraded installs** -> Intentional per user decision; README/UI already allow deleting books manually; no data loss risk.
- **Tests that relied on implicit sample data may fail** -> Update all `buildSampleLibrary` consumers and `LibraryController()` defaults in the same change; verify with `flutter test` and `dart analyze`.
- **Some widget code could assume a non-null active book** -> Verified `ReaderScreen`, `MiniPlayerBar`, and `OnasAudioHandler` already handle null; add an empty-library widget test to catch regressions.
- **Fixture drift between tests and realistic library data** -> Keep the existing 4-book fixture content unchanged when moving to `test/support/sample_library.dart`.

## Migration Plan

1. Merge code, fixture, and test updates.
2. Fresh installs and empty databases launch with an empty Library; existing databases keep their current books unchanged.
3. Rollback: revert the commit. No schema migration is involved, so rollback is safe and does not affect stored data.
