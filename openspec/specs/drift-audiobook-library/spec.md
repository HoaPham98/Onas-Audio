# drift-audiobook-library Specification

## Purpose

Persists imported audiobooks, chapter/sentence structure, speech batches, reading progress, bookmarks, and user theme preferences in a local SQLite database inside the Flutter application.

## Requirements

### Requirement: Persistent relational schema for books and chapters
The local database SHALL persist books, chapters, paragraphs, sentences, pre-packed speech units, bookmarks, and application settings with foreign-key cascade deletion and schema migration versioning.

#### Scenario: Deleting a book cascades to chapters and progress
- **WHEN** the user deletes a book from the Library
- **THEN** all associated chapters, paragraphs, sentences, speech units, and bookmarks are removed atomically in a single transaction

### Requirement: Lazy single-chapter loading and offline search
The library repository SHALL load book metadata reactively for the Library grid, filter books offline by title or author, and fetch sentences only for the active chapter rather than loading entire multi-chapter books into memory.

#### Scenario: Opening a large multi-chapter novel in the Reader
- **WHEN** the user opens a book with dozens of chapters
- **THEN** only the active chapter's sentences and chapter TOC titles are loaded for rendering while switching chapters fetches the newly selected chapter

### Requirement: Durable reading progress and appearance preferences
The local database SHALL persist the active book, chapter, sentence position, playback speed, selected voice, theme mode, light theme preset, and TTS utterance packing configuration across application restarts.

#### Scenario: App relaunches after reading and changing preferences
- **WHEN** the user selects `Paperwhite Stone` light theme, adjusts utterance packing config, opens a chapter to a specific sentence, and restarts the application
- **THEN** the application restores the chosen theme preset, packing configuration, active book, chapter, and sentence position

### Requirement: First-launch sample library seeding and real EPUB import
The library repository SHALL seed starter Vietnamese and English sample books when initialized empty and persist parsed EPUB imports atomically into local storage from the Library import flow.

#### Scenario: Fresh install initializes starter library
- **WHEN** the application starts for the first time with an empty database
- **THEN** the Library displays the starter books cleanly and does not duplicate them on subsequent launches
