## ADDED Requirements

### Requirement: Scroll-collapse reduced-motion and multi-posture isolation
Scroll-driven hero collapse SHALL apply only to single-pane Compact portrait viewports (`width < 600dp` and `height >= 500dp`), SHALL honor `MediaQuery.disableAnimationsOf(context)` by disabling decorative parallax/scale/fade transitions, and SHALL be disabled on Short Landscape (`width >= 560dp && height < 500dp`), Foldable hinge (`verticalHinge` / `horizontalHalfOpenedHinge`), Medium/Expanded Two-Pane (`>= 600dp` or `>= 840dp` where two-pane applies) layouts.

#### Scenario: Reduced motion disables parallax and decorative fade during scroll
- **WHEN** `MediaQuery.disableAnimationsOf(context)` is `true` on a Compact portrait viewport and the user scrolls `LibraryScreen` or `ReaderScreen`
- **THEN** the hero collapses cleanly without decorative orb parallax, scale, or cross-fade animations and without layout overflow

#### Scenario: Short landscape and foldable postures disable vertical hero collapse
- **WHEN** the viewport is Short Landscape (`812x375`) or presents a Foldable hinge (`840x900`)
- **THEN** `LibraryScreen` and `ReaderScreen` render side-by-side or hinge-aligned two-pane layouts without vertical hero collapse and without `RenderFlex` overflow

#### Scenario: Tablet and desktop two-pane layouts remain independent of mobile collapse
- **WHEN** the viewport width is `>= 600dp` (Medium tablet portrait `768x1024` or Expanded `1280x800`)
- **THEN** `LibraryScreen` and `ReaderScreen` use two-pane Master-Detail layouts with independent pane scrolling and no mobile scroll-collapse header
