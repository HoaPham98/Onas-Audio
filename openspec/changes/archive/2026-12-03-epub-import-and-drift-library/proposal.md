# Proposal

## Why

The Onas responsive UI shell currently renders an in-memory sample book list (`buildSampleLibrary()`) with a manual placeholder import form and resets reading progress and theme settings when the app closes. To make Onas a real offline audiobook reader while keeping `VieNeu-TTS v3 Turbo` fluent and crash-free on messy Vietnamese/English fiction EPUBs, `apps/onas_app` needs off-main-thread EPUB parsing with TTS-safe text conditioning and persistent SQLite (`drift`) storage.

## What Changes

- Add persistent local **SQLite (`drift`)** database inside `apps/onas_app` storing `books`, `chapters`, `paragraphs`, `sentences`, `tts_utterances` (pre-packed speech units or pause segments), `bookmarks`, and `app_settings` (theme mode, light preset, default voice, last opened book/chapter/sentence).
- Add an off-main-thread **EPUB Isolate Parser** (`archive` + `xml` + `html` inside `Isolate.run`) that extracts metadata, cover assets, ordered spine chapters, clean paragraphs, and sentence spans without blocking UI rendering.
- Add a **Speakability Filter & Adaptive Utterance Packer** tailored to `VieNeu-TTS v3 Turbo` + `sea-g2p` constraints:
  - Cleans audiobook-hostile artifacts (`\u200B`/`\uFEFF`, footnote markers like `[1]`/`<sup>`, dialogue dashes `"- "` / `"— "`, elongated letters `"Áaaaaaa!"` -> `"Áa!"`, repeated punctuation `"!?"` -> `"?"`, ALL-CAPS headings `"CHƯƠNG I"` -> `"Chương I"`).
  - Never feeds 0-syllable / punctuation-only lines (`"!?"`, `"???"`, `"- ..."`, `"* * *"`, `"───"`) to TTS; converts them into timed `PauseSegment`s (`400–800 ms`) so playback never crashes or babbles.
  - Merges ultra-short sentences (`< 5` syllables / `< 20` chars within the same paragraph) with their neighbor to prevent streaming stutter/babble (`kDefaultTextChunkMin`), and splits over-long clauses (`> 220` chars / `> 340` UTF-8 IPA bytes) at `, ; : —` without breaking numeric tokens (`68,5%`, `2026`).
- Wire `file_picker` in `LibraryScreen` (`Nhập EPUB`) and hydrate `LibraryController`, `PlayerController`, and `ThemeController` from Drift streams/queries, loading only the active chapter's sentences into memory and seeding onboarding sample books on first empty launch.

## Capabilities

### New Capabilities
- `epub-import-and-parsing`: Off-main-thread EPUB archive extraction, XHTML block/sentence segmentation, audiobook text conditioning, non-speakable pause/scene-break detection, and adaptive TTS utterance packing (`min ~5` syllables, `max ~220` Vietnamese chars).
- `drift-audiobook-library`: Persistent SQLite (`drift`) schema, atomic EPUB import and cascade deletion, lazy per-chapter sentence queries, offline search, and durable reading progress and appearance preferences in `apps/onas_app`.

### Modified Capabilities
<!-- None: existing UI, bridge, and engine specs remain valid; Library/Reader/Theme controllers hydrate from Drift transparently. -->

## Impact

- **OKF References**: [monorepo-flutter-rust.md](../../../knowledge/architecture/monorepo-flutter-rust.md), [vieneu-v3-turbo-capi.md](../../../knowledge/engine/vieneu-v3-turbo-capi.md), [ui-responsive-system.md](../../../knowledge/design/ui-responsive-system.md).
- **Architecture & C ABI**: **No** changes to `crates/onas-core` FFI contracts, `hook/build.dart`, or `audio.cpp` C ABI (`0.5.0`). All database and EPUB parsing code stays in `apps/onas_app` per the Thin Rust Core boundary.
- **Dependencies (`apps/onas_app/pubspec.yaml`)**: Add `drift`, `drift_flutter` (or `sqlite3_flutter_libs`), `path_provider`, `path`, `archive`, `xml`, `html`, `file_picker`, and dev dependency `drift_dev`.
