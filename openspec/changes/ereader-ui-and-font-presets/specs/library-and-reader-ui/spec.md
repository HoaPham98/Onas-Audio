# Spec Delta

## MODIFIED Requirements

### Requirement: Reader with chapter table of contents and synced sentence highlight
The Reader workspace SHALL render chapter text in a calm, cardless editorial layout or the *E.reader* layered charcoal sheet with user-selectable Book Page (continuous paragraph prose) and Focus (spacious synced lines) modes, highlight the currently playing sentence range, allow tapping any sentence to play from it, and provide access to the chapter table of contents (inline left pane on Expanded/Foldable TwoPane, modal/sheet on Compact).

#### Scenario: Active sentence highlight during playback
- **WHEN** playback advances to a sentence in the active chapter
- **THEN** the Reader visually highlights that sentence using the theme accent token without obscuring surrounding text

#### Scenario: Active sentence highlight in Editorial Book Page mode
- **WHEN** playback advances to a sentence range in Book Page mode
- **THEN** sentences belonging to the same paragraph flow continuously inside a centered reading column (`maxWidth <= 680dp`), headings and quotes follow semantic typography, the active sentence range is softly highlighted with the theme accent token, and tapping any sentence starts playback from that sentence

#### Scenario: Switching between Book Page and Focus reading modes with typography controls
- **WHEN** the user opens the Reader appearance control (`Aa`) and switches between Book Page and Focus mode, adjusts font size (`15–24sp`), or selects among the three font presets (*Be Vietnam Pro*, *Outfit + DM Sans*, *Newsreader*)
- **THEN** the Reader updates immediately without losing reading position, renders Vietnamese diacritics cleanly offline, honors `MediaQuery.disableAnimationsOf(context)`, and persists the selected preferences across app restarts

#### Scenario: Auto-scrolling reliably on chapter change, resume, and off-screen jumps
- **WHEN** the user switches chapters, opens the Reader while playback is mid-chapter, or playback jumps to a sentence outside the currently mounted viewport while auto-scroll is active
- **THEN** the Reader automatically scrolls to bring the active sentence cleanly into view (mounting off-screen items via two-phase scroll when necessary) without inheriting the previous chapter's scroll offset, while still pausing auto-scroll on manual user drag and offering the resume-follow button

## ADDED Requirements

### Requirement: Three persisted Vietnamese-friendly font presets
The application SHALL provide three user-selectable typography presets persisted locally: `Be Vietnam Pro` (default unified geometric sans), `Outfit + DM Sans` (geometric display numerals and headings with `DM Sans` body), and `Newsreader` (`Be Vietnam Pro` UI chrome paired with `Newsreader` serif reading prose).

#### Scenario: Selecting a font preset in Reader or Settings updates both screens
- **WHEN** the user selects any of the three font presets from the Reader `Aa` sheet or Engine & Settings
- **THEN** the selected font preset applies immediately across Reader prose and display numerals and remains active after restarting the app
