# Design

## Context

`apps/onas_app` currently holds sample books in RAM (`buildSampleLibrary()`) and discards reading positions and theme choices on exit. See `proposal.md` for motivation, `knowledge/architecture/monorepo-flutter-rust.md` for monorepo boundaries (Flutter owns DB + EPUB Isolate; `crates/onas-core` stays stateless TTS/audio), and `knowledge/engine/vieneu-v3-turbo-capi.md` for `VieNeu-TTS v3 Turbo` chunking/PR #234 characteristics.

## Goals / Non-Goals

**Goals:**
- Persist library catalog, chapter/sentence hierarchy, pre-packed TTS utterance batches, bookmarks, and appearance/playback preferences in local **SQLite (`drift`)**.
- Parse `.epub` files inside `Isolate.run` using pure-Dart packages (`archive`, `xml`, `html`) with zero UI jank and zero native C++ dependencies added to `hook/build.dart`.
- Separate **display text** (for Reader UI + highlight) from **speech text** (conditioned for `sea-g2p` + `VieNeu-TTS v3 Turbo` with speakability guard and short-merge / long-split packing).
- Keep all existing `WidgetTester`, `LibraryController`, `PlayerController`, and `ThemeController` tests fast using in-memory Drift (`NativeDatabase.memory()`) or repository abstractions.

**Non-Goals:**
- Executing real `VieNeu-TTS` chapter playback orchestration or WAV caching queue (planned as the follow-up `chapter-tts-playback-pipeline` change; this change prepares the `tts_utterances` speech batches cleanly in Drift).
- Changing `crates/onas-core` C ABI or `audio.cpp`.
- DRM-encrypted `.epub` decryption (`META-INF/encryption.xml` DRM files fail with a clear error message).

## Decisions

1. **SQLite via `drift` (`drift` + `sqlite3_flutter_libs` + `drift_dev`) over NoSQL (`Hive`/`Isar`/`ObjectBox`)**
   - *Choice*: Relational SQLite schema managed by Drift (`schemaVersion = 1`) with tables:
     - `books` (`id`, `title`, `author`, `language`, `coverColor`, `coverImagePath`, `sourcePath`, `currentChapterIndex`, `currentSentenceIndex`, `progress`, `createdAt`)
     - `chapters` (`id`, `bookId -> books.id CASCADE`, `orderIndex`, `title`, `totalDurationSeconds`)
     - `paragraphs` (`id`, `chapterId -> chapters.id CASCADE`, `orderIndex`, `kind` [`heading`/`body`/`sceneBreak`])
     - `sentences` (`id`, `chapterId -> chapters.id CASCADE`, `paragraphId -> paragraphs.id CASCADE`, `orderIndex`, `displayText`, `durationSeconds`)
     - `tts_utterances` (`id`, `chapterId -> chapters.id CASCADE`, `configSignature`, `orderIndex`, `firstSentenceOrder`, `lastSentenceOrder`, `speechText`, `pauseMs`, `isSpeakable`)
     - `bookmarks` (`id`, `bookId -> books.id CASCADE`, `chapterId`, `sentenceOrder`, `note`, `createdAt`)
     - `app_settings` (`key` PK, `value`: `themeMode`, `lightPreset`, `playbackSpeed`, `selectedVoice`, `activeBookId`, `packingConfigJson`)
   - *Rationale*: Enables `ON DELETE CASCADE`, indexed single-chapter lazy loading, ACID batch import, reliable schema migrations, and reactive `watch*()` streams compatible with Flutter `3.47` / Dart `3.13` across Windows/macOS/Linux/Android/iOS without adding a second native C++ engine (`ObjectBox`) or abandoned `Isar` dependencies.

2. **Pure-Dart EPUB Parser (`archive` + `xml` + `html`) in `Isolate.run`**
   - *Choice*: Decode ZIP via `archive`, resolve `META-INF/container.xml` -> `.opf` manifest/spine/metadata via `xml`, extract cover image (written to app support dir if present), and walk spine XHTML documents via `html` DOM traversal (`h1..h6`, `p`, `blockquote`, `li`, `<hr>`) stripping `<script>`, `<style>`, `<sup>` footnote tags, and zero-width characters.
   - *Rationale*: Runs 100% inside a Dart background `Isolate` with no Flutter binding dependency, avoids outdated third-party EPUB wrapper packages, and preserves paragraph/heading boundaries needed by the Utterance Packer.

3. **Two-Layer Audiobook Text Conditioning & Utterance Packer**
   - *Choice*: Keep `sentences.displayText` faithful to the book while generating `tts_utterances` via a deterministic pure-Dart pipeline:
     1. **Conditioning**: Strip `\u200B`/`\uFEFF`, strip inline footnotes `[1]`/`(1)` markers where appropriate, remove leading dialogue dashes (`"- "`, `"— "`), collapse `!?`/`?!` -> `?` and `...` -> `.` (end) or `,` (mid-sentence), collapse `>= 3` identical consecutive vowels/letters (`"Áaaaaaa"` -> `"Áa"`), and convert all-uppercase multi-letter headings (`"CHƯƠNG I"`) to title case so `sea-g2p` does not spell letters individually.
     2. **Speakability Invariant**: Any segment containing no Unicode letter or digit (`\p{L}` / `\p{N}` — e.g. `"!?"`, `"???"`, `"- ..."`, `"* * *"`, `"───"`) is flagged `isSpeakable = false` with `pauseMs = 500` (or `800` for scene breaks). Playback highlights and pauses instead of calling TTS with 0-syllable text.
     3. **Configurable Adaptive Packing (`UtterancePackingConfig`)**: All thresholds live in an immutable, serializable `UtterancePackingConfig` (defaults: `minSyllables = 5`, `minChars = 20`, `maxClauseChars = 220`, `pauseMs = 500`, `sceneBreakPauseMs = 800`) persisted in `app_settings`. Within a single paragraph (never across paragraph breaks), consecutive speakable sentences shorter than `minChars` / `< minSyllables` merge with the following sentence (`VieNeu-TTS` `kDefaultTextChunkMin` stutter/babble protection), and clauses longer than `maxClauseChars` split at `, ; : —` without cutting inside numeric clusters (`68,5%`, `2026`). Because `paragraphs` + `sentences` stay immutable in SQLite and `tts_utterances` carries `configSignature` (packing a single chapter takes `< 1 ms` in Dart), changing config invalidates/re-packs chapter batches on demand without re-importing the `.epub`.
   - *Rationale*: Matches empirical `VieNeu-TTS v3 Turbo` findings (`text_chunk_size=360` UTF-8 bytes, `kDefaultTextChunkMin=20` babble behavior) while ensuring 1-to-1 or small range `[firstSentenceOrder..lastSentenceOrder]` highlight sync in Reader.

4. **Repository & Test Architecture**
   - *Choice*: Wrap `OnasDatabase` behind `AudiobookRepository` injected into `LibraryController`, `PlayerController`, and `ThemeController`. Use `NativeDatabase.memory()` in unit/widget tests so tests stay fast (<1s) with real SQLite execution and cover real-fixture EPUB bytes built in memory with `archive`.
   - *Alternatives considered*: Mocking raw SQL DAOs; rejected because `NativeDatabase.memory()` tests actual SQL constraints, cascades, and migrations cleanly.

## Risks / Trade-offs

- **`drift_dev` / `build_runner` codegen on Windows**: Must run `dart run build_runner build` with `BypassSandbox: true` per `openspec/config.yaml`. → Document in `tasks.md` and commit generated `.g.dart` file cleanly.
- **Large EPUB Import Transaction Time**: Novels with 100+ chapters / 30,000+ sentences must insert in a single `batch()` inside `transaction()` after `Isolate.run` completes parsing. → Parse + pack completely in the background Isolate, then perform one batched SQLite transaction.
- **Missing Windows/Mobile `sqlite3` library in pure Dart `flutter test`**: `sqlite3_flutter_libs` provides runtime binaries on Flutter apps; ensure `test` environment resolves `sqlite3` cleanly (or provide `QueryExecutor` factory hook for tests). → Parameterize `OnasDatabase(QueryExecutor executor)`.
