# Spec Delta

## REMOVED Requirements

### Requirement: First-launch sample library seeding and real EPUB import
**Reason**: Onas Audio no longer seeds placeholder sample books into the database; a fresh launch starts with an empty library and only user-imported EPUBs populate it.
**Migration**: No database migration is required. Existing books in previously installed databases (including previously seeded rows) remain untouched; fresh installs start empty and the EPUB import behavior is preserved by the added requirements below.

## ADDED Requirements

### Requirement: Empty library on fresh launch
The library repository SHALL start empty when the database contains no books, and the application MUST NOT automatically insert sample or starter books. Existing stored books SHALL remain listed without duplication or automatic removal.

#### Scenario: Fresh install starts with an empty library
- **WHEN** the application starts for the first time with an empty database
- **THEN** the Library contains zero books, displays its empty-state guidance to import an EPUB, and the Reader shows no active book until one is selected

#### Scenario: Existing books remain on upgrade
- **WHEN** the application starts with a database that already contains books, including previously seeded sample books
- **THEN** all existing books are listed as stored and no book is deleted or automatically added

### Requirement: Atomic EPUB import persistence
The library repository SHALL persist parsed EPUB imports atomically into local storage from the Library import flow so the imported book appears reactively and survives application restarts.

#### Scenario: Imported EPUB persists across restarts
- **WHEN** the user imports a parsed EPUB from the Library
- **THEN** the book, its chapters, paragraphs, sentences, and packed utterances are stored atomically and the book remains available in the Library after the application restarts

#### Scenario: Imported chapter loads lazily
- **WHEN** the Library lists an imported book
- **THEN** the book summary is loaded with empty chapter sentence lists and the active chapter's sentences are fetched on demand when opened
