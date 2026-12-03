# Proposal

## Why

The current `apps/onas_app` interface is a single-screen PoC diagnostics view (`PocHomeScreen`) with a generic dark theme and only a basic `680px` width check. To deliver **Onas** (*Sách Nói*) as a multi-platform audiobook and EPUB reader, the app needs a cohesive, low-glare reading design system and an adaptive UI shell that works seamlessly across **Desktop**, **Mobile**, **Tablet**, **Foldable phones**, and **screen rotation** (portrait and landscape).

## What Changes

- Introduce the **Onas Design System** (`Warm Paper` light theme + `Low-Glare Slate` dark theme, amber CTA accent, tabular numerals for playback/telemetry metrics, and vector-only icons) inside `apps/onas_app`.
- Replace the single-screen PoC root with an **Adaptive App Shell** using `LayoutBuilder`, `SafeArea`, and `MediaQuery.displayFeaturesOf(context)` to support:
  - **Compact (`< 600dp`)**: Bottom `NavigationBar` + persistent Mini-Player.
  - **Medium (`600–839dp`)**: Left `NavigationRail` + adaptive grid/content + persistent Mini-Player.
  - **Expanded (`>= 840dp` / Desktop)**: Left `NavigationRail` + Master-Detail two-pane layout + bottom Player dock.
  - **Foldables**: Hinge-aware two-pane split (`postureFlat` vertical hinge) and tabletop split (`postureHalfOpened` horizontal hinge) avoiding `DisplayFeature.bounds`.
  - **Screen Rotation**: Orientation-unlocked reflow with `PageStorageKey` state preservation and 2-column Full Player layout when landscape height `< 500dp`.
- Implement the three core MVP UI workspaces (backed by sample/in-memory models and existing `TtsController` for live TTS verification, leaving Drift DB + EPUB Isolate parser for a dedicated data-layer change):
  1. **Library** (responsive book grid, search, progress indicator, EPUB import action).
  2. **Reader + Synced Player** (chapter TOC, sentence-level reader with active sentence highlight, persistent Mini-Player, Full Player with play/pause, ±15s seek, speed, voice & sleep timer controls).
  3. **Voices & Engine Manager** (integrating the existing `TtsController` / `FrbSpeechEngineService` diagnostics, model readiness, and live synthesis test).

## Capabilities

### New Capabilities
- `responsive-app-shell`: Adaptive multi-form-factor navigation shell, Warm Paper / Low-Glare Slate theme tokens, `DisplayFeature` foldable hinge handling, orientation-change reflow, and accessibility baselines for `apps/onas_app`.
- `library-and-reader-ui`: Core MVP audiobook UI workspaces (Library grid, Reader with synced sentence highlight, persistent Mini-Player / Full Player, and Voices & Engine Manager wired to `TtsController`).

### Modified Capabilities
<!-- No existing capability requirements are modified; poc-desktop-ui remains intact as the PoC diagnostics baseline while Voices & Engine Manager surfaces TtsController in the new shell. -->

## Impact

- **OKF References**: [ui-responsive-system.md](../../../knowledge/design/ui-responsive-system.md), [monorepo-flutter-rust.md](../../../knowledge/architecture/monorepo-flutter-rust.md).
- **Architecture & C ABI**: **No** changes to `crates/onas-core`, `flutter_rust_bridge` bindings, or `audio.cpp` C ABI (`0.5.0`). All changes are scoped to `apps/onas_app` (`lib/` and `test/`).
- **Affected Code**: `apps/onas_app/lib/main.dart`, new theme/layout/screen/widget modules under `apps/onas_app/lib/`, and responsive/a11y `WidgetTester` suites under `apps/onas_app/test/`.
