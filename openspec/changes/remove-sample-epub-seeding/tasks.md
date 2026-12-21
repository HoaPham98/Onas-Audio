# Tasks

## 1. Remove Seeding and Production Sample Fallbacks

- [x] 1.1 Delete `AudiobookRepository.seedIfEmpty()` from `apps/onas_app/lib/data/audiobook_repository.dart` and remove its startup call from `apps/onas_app/lib/main.dart`. Verify `grep -R "seedIfEmpty" apps/onas_app/lib` returns no matches.
- [x] 1.2 Make the startup active book nullable in `apps/onas_app/lib/main.dart` (`books.isEmpty ? null : ...`), change `OnasApp`'s default `PlayerController` to `PlayerController()`, and make `LibraryController` start empty (`initialBooks ?? const []`). Verify `grep -n "buildSampleLibrary" apps/onas_app/lib/main.dart apps/onas_app/lib/controllers/library_controller.dart` returns no matches.
- [x] 1.3 Move `buildSampleLibrary()` from `apps/onas_app/lib/models/audiobook_models.dart` into new `apps/onas_app/test/support/sample_library.dart`, update imports/usages across `test/` (`library_controller_test.dart`, `audiobook_repository_test.dart`, `player_controller_test.dart`, `onas_audio_handler_test.dart`, `responsive_shell_test.dart`, `test/ereader/ereader_test_harness.dart`, `test/ereader/ereader_shell_test.dart`, `test/ereader/ereader_library_test.dart`), and make harness/default `LibraryController()` instances pass fixture books explicitly where sample data is expected. Verify `grep -R "buildSampleLibrary" apps/onas_app/lib` returns no matches and fixture imports exist in the updated test files.
- [x] 1.4 Update `test/audiobook_repository_test.dart` and `test/library_controller_test.dart` to remove all `seedIfEmpty` usage: assert a fresh repository is empty, use `importParsedEpub` fixtures for progress/typography tests, and pass fixture books explicitly for filtering. Verify from `apps/onas_app`: `ONAS_SKIP_NATIVE_BUILD=1 flutter test test/audiobook_repository_test.dart test/library_controller_test.dart`.
- [x] 1.5 Run group regression checks from `apps/onas_app`: `dart analyze` and `ONAS_SKIP_NATIVE_BUILD=1 flutter test`; verify zero errors and all existing tests pass with explicit fixtures.

## 2. Empty-Library Coverage

- [x] 2.1 Add a repository test in `apps/onas_app/test/audiobook_repository_test.dart` asserting a fresh in-memory database exposes zero books and no sample rows are inserted on read. Verify from `apps/onas_app`: `ONAS_SKIP_NATIVE_BUILD=1 flutter test test/audiobook_repository_test.dart`.
- [x] 2.2 Add `LibraryController` tests in `apps/onas_app/test/library_controller_test.dart` asserting `LibraryController()` and `LibraryController(repository: freshRepo)` start with zero books while `importSampleEpub` still works on an empty list. Verify from `apps/onas_app`: `ONAS_SKIP_NATIVE_BUILD=1 flutter test test/library_controller_test.dart`.
- [x] 2.3 Add a widget test (in `test/ereader/ereader_library_test.dart` or `test/responsive_shell_test.dart`) pumping the shell with an empty `LibraryController` and `PlayerController()` (no active book) and asserting the empty-library guidance renders, the Reader placeholder `Chọn một cuốn sách từ Thư viện để đọc.` appears when opening Reader, and no Mini-Player is shown. Verify from `apps/onas_app`: `ONAS_SKIP_NATIVE_BUILD=1 flutter test test/ereader/ereader_library_test.dart` (and `test/responsive_shell_test.dart` if placed there).

## 3. Integration Verification

- [x] 3.1 Verify no production sample references remain with `grep -R "seedIfEmpty\|buildSampleLibrary" apps/onas_app/lib` (expect no matches), then run `cargo test` at the repo root, plus `dart analyze` and `ONAS_SKIP_NATIVE_BUILD=1 flutter test` in `apps/onas_app`, and `openspec validate remove-sample-epub-seeding --strict`; verify all pass.
- [x] 3.2 Review `git diff --stat` and confirm changes are limited to the Flutter app files/tests listed in `design.md` (plus OpenSpec artifacts); verify no unrelated files changed.

## Workflow follow-up

- Update `knowledge/log.md` with the verified library-startup decision after implementation.
- Archive the change once verification and any device smoke check are complete.
