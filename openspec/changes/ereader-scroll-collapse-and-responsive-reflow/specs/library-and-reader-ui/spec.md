## ADDED Requirements

### Requirement: Compact scroll-away Library and Reader layout
On Compact portrait viewports (`width < 600dp`, `height >= 500dp`, and without a foldable hinge), `LibraryScreen` (list and detail) and `ReaderScreen` SHALL use a unified single-axis scroll container so the cream hero/header and decorative orb scroll/collapse away smoothly (`0dp` at full collapse) while expanding the charcoal reading/list sheet to fill the available viewport below `EreaderTopChrome`.

#### Scenario: Scrolling compact Library list collapses hero and expands book list
- **WHEN** the user views `LibraryScreen` on a Compact portrait viewport (`375x812`) at scroll offset `0`
- **THEN** the cream hero and decorative orb are visible above the rounded charcoal sheet matching the *E.reader* wireframe, and as the user scrolls down, the hero collapses to `0dp` so the charcoal book list fills the viewport below `EreaderTopChrome` and `MiniPlayerBar`

#### Scenario: Scrolling compact Library detail keeps primary CTA pinned
- **WHEN** the user opens a book detail view in `LibraryScreen` on a Compact portrait viewport and scrolls through a long chapter TOC
- **THEN** the cream hero and detail metadata header scroll away to maximize visible chapter rows while the primary `"Đọc & Nghe tiếp"` / `"Bắt đầu đọc & nghe"` CTA remains pinned and reachable without scrolling back to the top

#### Scenario: Scrolling compact Reader maximizes reading area
- **WHEN** the user scrolls chapter prose in `ReaderScreen` on a Compact portrait viewport
- **THEN** the cream header collapses away to `0dp` and the charcoal reading card expands vertically below `EreaderTopChrome`, keeping the reader toolbar (`Mục lục`, audio toggle, contrast toggle, `Aa`), `EreaderInlineAudioBar`, and `EreaderCompactAudioFooter` accessible without nested scroll traps

### Requirement: Single-source book and chapter titles without narrow-width overlap
`LibraryScreen` detail view and `ReaderScreen` SHALL present each book title and chapter title in a single primary location per screen without duplicating titles across hero and sheet layers, and `_EreaderIndexStepper` SHALL keep ghost numerals clear of the charcoal sheet boundary on narrow viewports (`< 320dp`).

#### Scenario: Library detail displays book title once inside the charcoal sheet
- **WHEN** the user opens a book detail view in `LibraryScreen` on Compact portrait
- **THEN** the cream hero displays the author, active book index, ghost indices, and previous/next stepper controls while the book title appears once inside the charcoal sheet above the progress, delete action, and chapter TOC

#### Scenario: Narrow viewport stepper does not overlap charcoal sheet corner
- **WHEN** `LibraryScreen` renders on a narrow viewport (`width < 320dp`)
- **THEN** `_EreaderIndexStepper` adapts cleanly (hiding or compacting ghost numerals) so no text or numeral collides with the rounded top edge of the charcoal sheet
