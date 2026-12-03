# Tasks

## 1. Dependencies & Drift Schema Setup

- [x] 1.1 Add `drift`, `sqlite3_flutter_libs`, `path_provider`, `path`, `archive`, `xml`, `html`, `file_picker` and dev dependency `drift_dev` to `apps/onas_app/pubspec.yaml`; run `flutter pub get` (`BypassSandbox: true`) and verify dependencies resolve without version conflicts.
- [x] 1.2 Create `apps/onas_app/lib/data/onas_database.dart` defining Drift tables (`Books`, `Chapters`, `Paragraphs`, `Sentences`, `TtsUtterances`, `Bookmarks`, `AppSettings` with foreign-key `ON DELETE CASCADE`) and generate `onas_database.g.dart` via `dart run build_runner build --delete-conflicting-outputs` (`BypassSandbox: true`); verify with `dart analyze`.

## 2. Audiobook Text Conditioning, Edge-Case Guard & Utterance Packer

- [x] 2.1 Create `apps/onas_app/lib/epub/speech_text_conditioner.dart` implementing artifact cleanup (`\u200B`/`\uFEFF`, footnote `[1]`, dialogue dashes `"- "` / `"— "`), repeated punctuation/letter collapsing (`!?"`, `"Áaaaaaa!"`), all-caps title normalization (`"CHƯƠNG I"`), and the `\p{L}/\p{N}` speakability check (`!?`, `???`, `- ...`, `* * *`, `───` -> `PauseSegment`); verify with unit tests in `apps/onas_app/test/speech_text_conditioner_test.dart` (`flutter test`).
- [x] 2.2 Create `apps/onas_app/lib/epub/utterance_packer.dart` with serializable `UtterancePackingConfig` (defaults: `minSyllables = 5`, `minChars = 20`, `maxClauseChars = 220`, `pauseMs = 500`, `sceneBreakPauseMs = 800`), implementing short-sentence merging within paragraphs and long-clause splitting at `, ; : —` while preserving numeric tokens (`68,5%`, `2026`); verify default and custom-config overrides with unit tests in `apps/onas_app/test/utterance_packer_test.dart` (`flutter test`).

## 3. Off-Main-Thread EPUB Isolate Parser

- [x] 3.1 Create `apps/onas_app/lib/epub/epub_isolate_parser.dart` parsing `.epub` archives inside `Isolate.run` (`META-INF/container.xml` -> `.opf` metadata/cover/spine -> XHTML `<h1..h6>/<p>/<blockquote>/<li>/<hr>` with `<sup>` removal, sentence segmentation, and packed `tts_utterances`, failing cleanly on invalid/DRM archives); verify with in-memory EPUB archive tests in `apps/onas_app/test/epub_isolate_parser_test.dart` (`flutter test`).

## 4. Drift Repository & Controller Wiring

- [x] 4.1 Create `apps/onas_app/lib/data/audiobook_repository.dart` backed by `OnasDatabase` (`seedIfEmpty`, atomic `importParsedEpub`, `deleteBook` cascade, `watchBooks`, lazy `loadChapterContent`, `loadOrRepackUtterances` keyed by `UtterancePackingConfig` signature, `saveReadingProgress`, `saveAppSettings`) and verify CRUD/cascade/lazy-loading/config-repacking/persistence with `NativeDatabase.memory()` in `apps/onas_app/test/audiobook_repository_test.dart` (`flutter test`).
- [x] 4.2 Wire `LibraryController`, `PlayerController`, `ThemeController`, `LibraryScreen` (`file_picker` `.epub` import + delete book action + cover image display), and `main.dart` to `AudiobookRepository`; verify with `flutter_a11y_agent` on any updated UI controls, `dart analyze`, `flutter test`, and `openspec validate epub-import-and-drift-library --strict`.
