## MODIFIED Requirements

### Requirement: Responsive Library workspace
The Library workspace SHALL display books in an adaptive grid (`2` columns on Compact, `3–4` columns on Medium, `4–6` columns on Expanded/Desktop) with search filtering, per-book reading progress, an EPUB import action, and playback resumption from each book's persisted chapter and sentence position when opened.

#### Scenario: Filtering books in Library
- **WHEN** the user enters a search query in the Library search field
- **THEN** the book grid filters to matching titles or authors while keeping the adaptive column count for the current viewport

#### Scenario: Opening a book from Library resumes persisted progress
- **WHEN** a book has persisted reading progress (such as chapter 50, sentence 12) and the user opens it from the Library grid
- **THEN** the Reader opens at that persisted chapter and sentence position and begins playback from there rather than resetting to chapter 1

#### Scenario: Tapping the currently active book in Library preserves live position
- **WHEN** the user taps the book that is already loaded as active in the player from the Library grid
- **THEN** the app switches to the Reader without resetting its live chapter/sentence position and resumes playback if it was paused
