# responsive-app-shell Specification

## Purpose

Defines the adaptive navigation shell, low-glare reading themes, foldable hinge awareness, screen rotation reflow, and accessibility baselines for Onas across Desktop, Mobile, Tablet, and Foldable devices.

## Requirements

### Requirement: Warm Paper and Low-Glare Slate themes
The application SHALL provide Light warm-paper themes (*Warm Paper Ivory*, `#F7F2E7` background / `#FDFBF7` card / `#1C1917` foreground / `#B45309` accent, and *Paperwhite Stone*, `#FAF7F2` background / `#F2ECE1` card / `#1F1B16` foreground / `#B45309` accent) and a Dark theme (*Low-Glare Slate*, `#0F1419` background, `#171F27` card surface, `#F1F5F9` foreground, `#F59E0B` accent) with at least 4.5:1 text contrast, vector-only icons, and tabular numerals.

#### Scenario: User switches between Light presets and Dark themes
- **WHEN** the user toggles theme mode between Light, Dark, and System or switches between Warm Paper Ivory and Paperwhite Stone light presets
- **THEN** all surfaces, typography, and accent controls update to the selected palette while maintaining readable contrast

### Requirement: Adaptive navigation across width breakpoints
The application shell SHALL adapt primary navigation and pane layout to available viewport width: bottom navigation bar on Compact viewports (`< 600dp`), left navigation rail on Medium viewports (`600–839dp`), and left navigation rail with Master-Detail two-pane content on Expanded viewports (`>= 840dp`).

#### Scenario: Compact phone portrait layout
- **WHEN** the viewport width is less than `600dp`
- **THEN** the shell displays a bottom navigation bar with primary destinations and a single-pane main content area

#### Scenario: Medium tablet or unfolded layout
- **WHEN** the viewport width is between `600dp` and `839dp`
- **THEN** the shell displays a left navigation rail alongside a single or multi-column adaptive content pane

#### Scenario: Expanded tablet landscape or desktop layout
- **WHEN** the viewport width is `840dp` or greater
- **THEN** the shell displays a left navigation rail alongside a two-pane Master-Detail workspace

### Requirement: Foldable hinge-aware layout
The application SHALL inspect platform display features and adapt pane placement around hinge or fold bounds so interactive controls and text are never obscured by or placed across a hinge.

#### Scenario: Flat dual-screen foldable with vertical hinge
- **WHEN** a vertical hinge or fold display feature is present in a flat posture
- **THEN** the shell splits left and right panes cleanly along the hinge bounds with no controls spanning the hinge gap

#### Scenario: Half-opened tabletop posture with horizontal hinge
- **WHEN** a horizontal hinge display feature is present in a half-opened posture
- **THEN** the active player or reader splits vertically with cover and reading context on the upper pane and playback controls on the lower pane

### Requirement: Orientation-unlocked screen rotation and safe areas
The application SHALL support portrait and landscape rotation without locking orientation, preserve scroll and reading state across rotation, respect system safe areas, and reflow vertically constrained landscape layouts (`height < 500dp`) into horizontal arrangements without overflow.

#### Scenario: Rotating mobile device into short landscape
- **WHEN** the viewport rotates to landscape with height under `500dp`
- **THEN** the full player arranges cover/text and playback controls side by side with no layout overflow and preserves the active playback and scroll position

### Requirement: Touch targets, motion preference, and semantic labels
All interactive controls SHALL provide at least `48x48dp` hit targets with `>= 8dp` separation, expose descriptive accessibility labels on icon-only controls, and respect system reduced-motion settings.

#### Scenario: Reduced motion enabled
- **WHEN** the system disables or reduces animations
- **THEN** shell transitions and active-player expansions complete without decorative motion
