# Spec Delta: responsive-app-shell

## MODIFIED Requirements

### Requirement: Warm Paper and Low-Glare Slate themes
The application SHALL provide a unified *E.reader* design system across Light (*E.reader Cream*, `#F9F4E8` canvas / `#F3ECE0` surface / `#474747` sheet / `#231F1E` ink) and Dark (*E.reader Dark*, `#141210` canvas / `#1F1D1A` surface / `#2A2825` sheet / `#F2EDE2` ink) modes with `#DF5149` coral accent, `>= 4.5:1` contrast, vector-only geometry, and tabular numerals.

#### Scenario: User switches between Light presets and Dark themes
- **WHEN** the user switches `ThemeMode` between System, Light, and Dark in Settings
- **THEN** all surfaces, typography, and accent controls update cleanly between *E.reader Cream* and *E.reader Dark* while preserving the *E.reader* layout and readable contrast

### Requirement: Adaptive navigation across width breakpoints
The application shell SHALL render the 2-hairline *E.reader* top chrome (`Onas.reader` wordmark + Library / Reader / Settings tabs, and optional contextual back/chapter row) across Compact (`< 600dp`), Medium (`600–839dp`), and Expanded (`>= 840dp`) viewports while adapting pane content below the chrome.

#### Scenario: Compact phone portrait layout
- **WHEN** the viewport width is less than `600dp`
- **THEN** the shell displays the 2-hairline *E.reader* top chrome and a single-pane main content area

#### Scenario: Medium tablet or unfolded layout
- **WHEN** the viewport width is between `600dp` and `839dp`
- **THEN** the shell displays the 2-hairline *E.reader* top chrome and adapts content cleanly without overflow

#### Scenario: Expanded tablet landscape or desktop layout
- **WHEN** the viewport width is `840dp` or greater
- **THEN** the shell displays the 2-hairline *E.reader* top chrome alongside a two-pane Master-Detail workspace
