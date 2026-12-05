# Spec Delta: epub-import-and-parsing

## MODIFIED Requirements

### Requirement: Audiobook text conditioning and artifact stripping
The parser SHALL strip hidden control characters and HTML footnote markers, unwrap outer matching quotation marks (`"..."`, `'...'`, `“...”`, `‘...’`, `«...»`) from `speechText` while preserving them in `displayText`, normalize leading dialogue dashes, collapse abnormal repeated letters and punctuation, and normalize all-uppercase headings before speech generation.

#### Scenario: Dialogue, footnotes, elongated cries, and uppercase headings
- **WHEN** chapter text contains `- Anh đi à?!`, `“Đi thôi.”`, `công chúa[12]`, `Áaaaaaa!`, and `CHƯƠNG I`
- **THEN** display text stays readable (preserving `“Đi thôi.”`) while the conditioned speech text removes outer quotes (`Đi thôi.`), `[12]`, and leading `- `, reduces `?!` and `Áaaaaaa` cleanly, and normalizes `CHƯƠNG I` to prevent letter-by-letter spelling

### Requirement: Adaptive TTS utterance packing
The parser SHALL expose configurable utterance packing thresholds (`minSyllables` default `10`, `minChars` default `40`, `maxClauseChars` default `220`, `pauseMs` default `500`, `sceneBreakPauseMs` default `800`) to merge ultra-short sentences within the same paragraph and split over-long clauses at punctuation without breaking numeric clusters, allowing already-imported chapters to be re-packed without re-importing the EPUB file.

#### Scenario: Merging short dialogue and splitting long Vietnamese clauses
- **WHEN** a paragraph contains a short reply below `minSyllables` (`10`) or `minChars` (`40`) followed by narrative prose, or a clause exceeding the configured max character threshold containing `68,5%` and `2026`
- **THEN** the utterance packer merges the short sentence into its neighbor within the same paragraph and splits the long clause only at punctuation boundaries while keeping `68,5%` and `2026` intact

#### Scenario: Updating packing configuration for previously imported chapters
- **WHEN** the user or system changes packing thresholds (such as lowering `maxClauseChars` from `220` to `160`)
- **THEN** re-loading speech batches for an existing book reflects the new batch sizes without re-parsing the original `.epub` file
