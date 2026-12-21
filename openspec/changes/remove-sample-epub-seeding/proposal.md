# Proposal

## Why

Fresh installs currently seed four placeholder books (`Dế Mèn Phiêu Lưu Ký`, `Số Đỏ`, `Clean Architecture`, `Truyện Kiều`) into SQLite on first launch and fall back to in-memory sample books whenever the library is empty. These books were onboarding placeholders, not user-imported EPUBs, and they hide the real empty-library onboarding flow.

## What Changes

- Remove `AudiobookRepository.seedIfEmpty()` and its startup call in `main.dart`; a fresh or empty database starts with zero books and uses the existing empty-library UI states.
- Keep already-seeded rows in existing databases untouched (no cleanup migration; users can delete them manually).
- Remove production fallbacks to sample books: `main.dart` uses a nullable active book when the library is empty, `OnasApp`'s default `PlayerController` starts with no book, and `LibraryController` starts empty when no books are supplied.
- Move `buildSampleLibrary()` out of `lib/models/audiobook_models.dart` into a test-only fixture and update tests that relied on implicit sample data to inject the fixture explicitly.
- Update repository/controller tests to cover a fresh empty library and EPUB-import-driven flows instead of seeded starter books.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `drift-audiobook-library`: replace the "First-launch sample library seeding and real EPUB import" requirement with an empty first-launch library plus atomic EPUB import requirement; existing stored books remain intact.

## Impact

- Affected code: `apps/onas_app/lib/main.dart`, `apps/onas_app/lib/data/audiobook_repository.dart`, `apps/onas_app/lib/controllers/library_controller.dart`, `apps/onas_app/lib/models/audiobook_models.dart`.
- Affected tests: `audiobook_repository_test.dart`, `library_controller_test.dart`, `player_controller_test.dart`, `onas_audio_handler_test.dart`, `responsive_shell_test.dart`, and `test/ereader/*`; new fixture under `apps/onas_app/test/support/`.
- References `knowledge/architecture/monorepo-flutter-rust.md` (local DB and EPUB import live in Flutter); no architecture boundary or C ABI contract changes, and no Rust/native-engine changes.
