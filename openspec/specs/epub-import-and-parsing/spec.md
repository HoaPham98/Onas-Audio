# epub-import-and-parsing Specification

## Purpose

Parses EPUB archives off the main UI thread into structured chapters, paragraphs, and sentences while conditioning Vietnamese/English fiction text into safe, fluent TTS speech units and silence pauses.

## Requirements

### Requirement: Background EPUB archive extraction and structure parsing
The parser SHALL extract EPUB metadata, cover image bytes, ordered spine chapters, block paragraphs, and sentence segments inside a background worker isolate without blocking the UI thread.

#### Scenario: Importing a valid multi-chapter EPUB file
- **WHEN** the user selects a valid `.epub` file from local storage
- **THEN** the background parser extracts title, author, language, cover asset if present, and ordered chapters segmented into paragraphs and sentences

#### Scenario: Invalid or corrupted EPUB file
- **WHEN** the selected file is missing `META-INF/container.xml`, has an unreadable OPF spine, or is not a valid archive
- **THEN** the parser fails gracefully with a descriptive Vietnamese/English error without mutating the library or crashing the UI

### Requirement: Audiobook text conditioning and artifact stripping
The parser SHALL strip hidden control characters and HTML footnote markers, unwrap outer matching quotation marks (`"..."`, `'...'`, `“...”`, `‘...’`, `«...»`) from `speechText` while preserving them in `displayText`, normalize leading dialogue dashes, collapse abnormal repeated letters and punctuation, and normalize all-uppercase headings before speech generation.

#### Scenario: Dialogue, footnotes, elongated cries, and uppercase headings
- **WHEN** chapter text contains `- Anh đi à?!`, `“Đi thôi.”`, `công chúa[12]`, `Áaaaaaa!`, and `CHƯƠNG I`
- **THEN** display text stays readable (preserving `“Đi thôi.”`) while the conditioned speech text removes outer quotes (`Đi thôi.`), `[12]`, and leading `- `, reduces `?!` and `Áaaaaaa` cleanly, and normalizes `CHƯƠNG I` to prevent letter-by-letter spelling

### Requirement: Non-speakable line and scene-break handling
The parser SHALL classify lines without speakable letters or digits (`!?`, `???`, `- ...`, `* * *`, `───`) as timed pause segments or scene breaks instead of sending zero-syllable text to the TTS engine.

#### Scenario: Fiction contains punctuation-only line or scene divider
- **WHEN** a paragraph or sentence contains only `!?`, `???`, `- ...`, or `* * *`
- **THEN** the parser keeps it visible in the chapter model, emits a timed pause entry (`400–800 ms`), and never forwards it to speech synthesis

### Requirement: Adaptive TTS utterance packing
The parser SHALL expose configurable utterance packing thresholds (`minSyllables` default `10`, `minChars` default `40`, `maxClauseChars` default `220`, `pauseMs` default `500`, `sceneBreakPauseMs` default `800`) to merge ultra-short sentences within the same paragraph and split over-long clauses at punctuation without breaking numeric clusters, allowing already-imported chapters to be re-packed without re-importing the EPUB file.

#### Scenario: Merging short dialogue and splitting long Vietnamese clauses
- **WHEN** a paragraph contains a short reply below `minSyllables` (`10`) or `minChars` (`40`) followed by narrative prose, or a clause exceeding the configured max character threshold containing `68,5%` and `2026`
- **THEN** the utterance packer merges the short sentence into its neighbor within the same paragraph and splits the long clause only at punctuation boundaries while keeping `68,5%` and `2026` intact

#### Scenario: Updating packing configuration for previously imported chapters
- **WHEN** the user or system changes packing thresholds (such as lowering `maxClauseChars` from `220` to `160`)
- **THEN** re-loading speech batches for an existing book reflects the new batch sizes without re-parsing the original `.epub` file
