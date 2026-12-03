# Tasks

## 1. Design Tokens & Adaptive Layout Foundation

- [x] 1.1 Create `apps/onas_app/lib/theme/onas_theme.dart` with *Warm Paper* Light (`#FFFBEB` / `#FFFFFF` / `#0F172A` / `#D97706`) and *Low-Glare Slate* Dark (`#0F1419` / `#171F27` / `#F1F5F9` / `#F59E0B`) `ThemeData` tokens, tabular-figure `TextStyle` helpers, and `ThemeController`; verify with unit tests for theme mode switching and color contrast tokens.
- [x] 1.2 Create `apps/onas_app/lib/layout/onas_adaptive_layout.dart` defining `OnasWindowSizeClass` (`compact < 600`, `medium 600–839`, `expanded >= 840`), `OnasFoldablePosture` (`MediaQuery.displayFeaturesOf` vertical flat hinge & horizontal half-opened tabletop), and `TwoPaneScaffold` / `SafeArea` wrappers; verify with unit & `WidgetTester` tests covering breakpoints and simulated `DisplayFeature` hinge bounds.

## 2. Models & Controllers (Library & Synced Player State)

- [x] 2.1 Create `apps/onas_app/lib/models/audiobook_models.dart` (`Book`, `Chapter`, `Sentence`, sample Vietnamese/English EPUB-like dataset) and `apps/onas_app/lib/controllers/library_controller.dart` (search filter, book selection, EPUB import stub/hook); verify with unit tests in `apps/onas_app/test/library_controller_test.dart`.
- [x] 2.2 Create `apps/onas_app/lib/controllers/player_controller.dart` managing active book/chapter/sentence index, Play/Pause, `±15s` / sentence-level seek, playback speed (`0.8x`–`2.0x`), voice preset selection, and sleep timer state; verify with unit tests in `apps/onas_app/test/player_controller_test.dart` (`dart test` / `flutter test`).

## 3. Adaptive App Shell & Core MVP Screens

- [x] 3.1 Build `apps/onas_app/lib/screens/onas_shell_screen.dart` implementing Compact bottom `NavigationBar`, Medium/Expanded left `NavigationRail`, persistent Mini-Player dock, and `PageStorageKey` tab/scroll preservation; verify with `WidgetTester` at `375x812`, `768x1024`, and `1440x900`.
- [x] 3.2 Build `apps/onas_app/lib/screens/library_screen.dart` with adaptive grid (`2` cols Compact, `3–4` cols Medium, `4–6` cols Expanded), search bar, per-book progress indicators, and `>= 48x48dp` EPUB import CTA; verify with `WidgetTester` layout & search interaction tests.
- [x] 3.3 Build `apps/onas_app/lib/screens/reader_screen.dart` and `apps/onas_app/lib/widgets/player_sheets.dart` (Reader with chapter TOC + active sentence accent highlight, Mini-Player, Full Player with short-landscape `height < 500dp` 2-column reflow and half-opened tabletop split); verify with `WidgetTester` at `812x375` (short landscape) and `840x900` (foldable vertical/horizontal hinge) with zero overflow errors.
- [x] 3.4 Build `apps/onas_app/lib/screens/voices_engine_screen.dart` integrating `TtsController` (model readiness, thread count, PR #234 presets, live synthesis & tabular telemetry) plus Light/Dark/System theme selector, and wire `OnasApp` in `apps/onas_app/lib/main.dart` while keeping `poc_home_screen_test.dart` green.

## 4. Accessibility Audit & Full Verification

- [x] 4.1 Run `flutter_a11y_agent` audit across `onas_shell_screen.dart`, `library_screen.dart`, `reader_screen.dart`, `player_sheets.dart`, and `voices_engine_screen.dart`, fixing any missing `Semantics` labels, `< 48x48dp` targets, or `disableAnimationsOf` gaps.
- [x] 4.2 Run `dart analyze` (`BypassSandbox: true`) and `flutter test` (`BypassSandbox: true`) in `apps/onas_app` plus `openspec validate onas-responsive-ui-shell --strict`, confirming zero analyzer issues and all unit/widget tests pass.
