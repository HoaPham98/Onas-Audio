# Spec Delta

## MODIFIED Requirements

### Requirement: Warm Paper and Low-Glare Slate themes
The application SHALL provide Light warm-paper themes (*Warm Paper Ivory*, `#F7F2E7` background / `#FDFBF7` card / `#1C1917` foreground / `#B45309` accent, *Paperwhite Stone*, `#FAF7F2` background / `#F2ECE1` card / `#1F1B16` foreground / `#B45309` accent, and *E.reader Cream*, `#F5ECE2` cream canvas / `#4A4A4A` charcoal sheet / `#3D3D3D` ink / `#DF5149` coral accent) and a Dark theme (*Low-Glare Slate*, `#0F1419` background, `#171F27` card surface, `#F1F5F9` foreground, `#F59E0B` accent) with at least 4.5:1 text contrast, vector-only icons, and tabular numerals.

#### Scenario: User switches between Light presets and Dark themes
- **WHEN** the user toggles theme mode between Light, Dark, and System or switches between Warm Paper Ivory, Paperwhite Stone, and E.reader Cream light presets
- **THEN** all surfaces, typography, and accent controls update to the selected palette while maintaining readable contrast

## ADDED Requirements

### Requirement: E.reader layered token architecture and wide-screen chrome
The design system SHALL organize `E.reader` colors, surfaces, radii, and typography into primitive, semantic, and component token layers, and SHALL adapt the 2-hairline top chrome and layered charcoal-over-cream split cleanly across Compact, Medium, Expanded, and Foldable viewports.

#### Scenario: Expanded and Foldable vertical hinge presentation in E.reader preset
- **WHEN** the *E.reader Cream* preset is active on an Expanded (`>= 840dp`) or flat vertical-hinge Foldable viewport
- **THEN** the Library and Reader views separate the cream contextual pane (book index/TOC and audio controls) from the charcoal reading sheet cleanly without spanning text or controls across any hinge gap
