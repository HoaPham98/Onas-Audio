# Spec Delta: library-and-reader-ui

## MODIFIED Requirements

### Requirement: Responsive Library workspace
The Library workspace SHALL display books in the *E.reader* layered presentation with search filtering, per-book reading progress, EPUB import, and playback resumption from persisted position; in compact *E.reader* book detail view, the primary `"Đọc & Nghe tiếp"` / `"Bắt đầu đọc & nghe"` CTA SHALL stay pinned outside the scrollable chapter TOC.

#### Scenario: Filtering books in Library
- **WHEN** the user enters a search query in the Library search field
- **THEN** the book list filters to matching titles or authors cleanly across viewport sizes

#### Scenario: Opening a book from Library resumes persisted progress
- **WHEN** a book has persisted reading progress (such as chapter 50, sentence 12) and the user opens it from the Library
- **THEN** the Reader opens at that persisted chapter and sentence position and begins playback from there rather than resetting to chapter 1

#### Scenario: Tapping the currently active book in Library preserves live position
- **WHEN** the user taps the book that is already loaded as active in the player from the Library
- **THEN** the app switches to the Reader without resetting its live chapter/sentence position and resumes playback if it was paused

#### Scenario: Primary CTA stays visible without scrolling on a 200+ chapter book
- **WHEN** the user opens book detail for a 250-chapter audiobook on a `375x812` viewport
- **THEN** the `"Đọc & Nghe tiếp"` / `"Bắt đầu đọc & nghe"` button is immediately visible in the viewport without scrolling past the chapter list

### Requirement: Persistent Mini-Player and Full Player controls
The shell SHALL display a persistent Mini-Player when a book is active on non-Reader tabs and switch directly to the Reader workspace when tapped; playback controls (`Play/Pause`, `-15s`/`+15s`, timeline, speed `0.8x`–`2.0x`, sleep timer, and offline pin) SHALL live inside the Reader workspace without a separate Full Player screen.

#### Scenario: Expanding Mini-Player to Full Player
- **WHEN** the user activates the persistent Mini-Player
- **THEN** the shell switches directly to the Reader workspace where playback controls, chapter text, and tabular time readout are active
