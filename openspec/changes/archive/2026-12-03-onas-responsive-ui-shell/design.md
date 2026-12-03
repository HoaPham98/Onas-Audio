# Design

## Context

`apps/onas_app` currently boots into a single-screen `PocHomeScreen` (`ThemeData.dark`) wired to `TtsController` and `FrbSpeechEngineService` (`flutter_rust_bridge` v2 + Native Assets). See `proposal.md` for motivation and `knowledge/design/ui-responsive-system.md` for the agreed design tokens and layout matrix.

## Goals / Non-Goals

**Goals:**
- Provide a clean, modular Flutter UI architecture under `apps/onas_app/lib/` (`theme/`, `layout/`, `models/`, `controllers/`, `screens/`, `widgets/`).
- Support all 5 form-factor/orientation targets (`Compact < 600dp`, `Medium 600–839dp`, `Expanded >= 840dp`, Foldable `DisplayFeature` hinge/fold, and rotated short-landscape `height < 500dp`) using pure Flutter primitives (`LayoutBuilder`, `MediaQuery.displayFeaturesOf`, `SafeArea`, `PageStorageKey`).
- Preserve existing `TtsController` + `FrbSpeechEngineService` live streaming verification inside the **Voices & Engine Manager** destination.
- Verify every breakpoint, foldable posture, and rotation state with automated `WidgetTester` tests and `flutter_a11y_agent` audit.

**Non-Goals:**
- Persistent SQLite/Drift storage or Dart `Isolate` EPUB parsing (deferred to a dedicated data-layer change; this change uses clean repository/model interfaces with rich sample Vietnamese/English books so the UI is immediately interactive and testable).
- Background OS media notification (`audio_service` / `just_audio`), which will integrate with the playback controller in a subsequent change.
- Any changes to `crates/onas-core`, `hook/build.dart`, or `audio.cpp` C ABI.

## Decisions

1. **Pure Flutter `LayoutBuilder` + `MediaQuery.displayFeaturesOf` over third-party responsive packages**
   - *Choice*: Build a small, zero-dependency `OnasAdaptiveLayout` utility (`OnasWindowSizeClass` enum: `compact`, `medium`, `expanded`, plus `OnasFoldablePosture` helper inspecting `MediaQuery.displayFeaturesOf(context)`).
   - *Rationale*: Keeps dependency footprint minimal, avoids third-party breakpoint drift, and directly satisfies `DisplayFeatureType.hinge` / `DisplayFeatureState.postureHalfOpened` splits using exact pixel `hinge.bounds`.

2. **Two-pane Split Architecture (`TwoPaneScaffold`)**
   - *Choice*: On `Expanded` (`>= 840dp`) or `Foldable` flat vertical-hinge posture, render a left pane (width = `hinge.bounds.left` when hinged, or `320–360dp` rail/master pane on desktop/tablet) and a right pane (remaining width after `hinge.bounds.width`). On `Compact`/`Medium`, push/modal secondary panes (Chapter TOC, Full Player).
   - *Rationale*: Ensures zero widgets ever straddle a foldable hinge gap while reusing the same `ReaderPane` and `ChapterTocPane` widgets across all form factors.

3. **Short-Landscape Full Player Reflow (`height < 500dp`)**
   - *Choice*: Inside `FullPlayerView`, check `LayoutBuilder` constraints: when `maxWidth >= 560 && maxHeight < 500`, switch from a vertical `Column` (cover + sentence preview over controls) to a horizontal `Row` (cover + sentence preview on left, scrub bar + transport/speed/sleep controls on right), each scrollable if needed.
   - *Rationale*: Prevents `RenderFlex overflowed` on rotated phones without locking screen orientation.

4. **Theme & Typography System (`OnasTheme`)**
   - *Choice*: Define `OnasTheme.light()` with two harmonious warm-paper presets (`ivoryOnSand`: `#F7F2E7` / `#FDFBF7` / `#1C1917` / `#B45309`, and `tonalStone`: `#FAF7F2` / `#F2ECE1` / `#1F1B16` / `#B45309`) plus `OnasTheme.dark()` (*Low-Glare Slate* `#0F1419` / `#171F27` / `#F1F5F9` / `#F59E0B`) with a `ThemeController` (`ThemeMode` + `OnasLightPreset`) and a shared `tabularFigures` `TextStyle` helper. Use bundled `Material` / `Icons` vectors (no external network font fetches required offline).
   - *Rationale*: Works 100% offline with zero network dependency while preserving crisp tabular alignment for playback timers and `TTFA`/`RTF` metrics.

5. **Playback & Library State (`LibraryController` + `PlayerController`)**
   - *Choice*: Introduce `Book`, `Chapter`, `Sentence`, and `PlayerController` (with sample books + simulated/TTS-backed sentence progression and speed/seek/sleep-timer state) alongside existing `TtsController`. Keep `TtsController` intact so existing unit tests and `FrbSpeechEngineService` mocks continue passing.
   - *Rationale*: Clean separation of UI state from future Drift/EPUB persistence and background audio integration.

## Risks / Trade-offs

- **Windows Foldable Simulation**: Desktop Windows hardware has no physical `DisplayFeature` hinge -> **Mitigation**: Encapsulate `DisplayFeature` parsing in a pure helper (`resolveAdaptivePosture(BoxConstraints, List<DisplayFeature>)`) and test foldable flat/half-opened layouts deterministically in `WidgetTester` using `MediaQuery(data: MediaQueryData(displayFeatures: [...]))`.
- **Existing `PocHomeScreen` Tests**: Replacing `PocHomeScreen` as the root of `OnasApp` could break `poc_home_screen_test.dart` if `PocHomeScreen` is deleted -> **Mitigation**: Keep `PocHomeScreen` (or extract its `EngineDiagnosticsView` reusable widget) and preserve/update `poc_home_screen_test.dart` so all existing tests stay green.
