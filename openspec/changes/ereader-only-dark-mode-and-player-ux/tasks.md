# Tasks

## 1. Unified E.reader Light & Dark Theme System

- [x] 1.1 Add `OnasPalette.ereaderDark` + dark `OnasComponentTokens` in `apps/onas_app/lib/theme/onas_theme.dart`, remove `OnasLightPreset` (`ivoryOnSand`, `tonalStone`) and legacy `OnasPalette.dark`, update `OnasTheme.light()` / `OnasTheme.dark()` and `ThemeController` to always run *E.reader* mode, and verify `dart analyze apps/onas_app/lib/theme/onas_theme.dart` passes with 0 issues.
- [x] 1.2 Remove legacy preset persistence from `apps/onas_app/lib/data/audiobook_repository.dart` (safely ignoring any old stored `light_preset` key) and remove the `BẢNG MÀU SÁNG` selector from `apps/onas_app/lib/screens/voices_engine_screen.dart` while keeping `ThemeMode` (`Hệ thống` / `Sáng` / `Tối`) and `KIỂU CHỮ ĐỌC`, verified by updating and passing `apps/onas_app/test/theme/onas_theme_test.dart`, `apps/onas_app/test/audiobook_repository_test.dart`, and `apps/onas_app/test/vipocket_voices_engine_ui_test.dart`.

## 2. E.reader-Only Shell, MiniPlayer Navigation, and Mobile Sleep Timer

- [x] 2.1 Remove non-*E.reader* shell branches (`NavigationBar`, `NavigationRail`, `OnasDesktopSidebar`, `_openFullPlayer`) from `apps/onas_app/lib/screens/onas_shell_screen.dart` and route `MiniPlayerBar.onExpand` directly to the **Đọc & nghe** (`_selectedTab = 1`) tab; verify with `dart analyze apps/onas_app/lib/screens/onas_shell_screen.dart`.
- [x] 2.2 Remove `FullPlayerView` and its legacy helper widgets from `apps/onas_app/lib/widgets/player_sheets.dart`, add `Key('ereaderFooterSleepBtn')` next to `Key('ereaderFooterSpeedBtn')` inside a responsive `Wrap` in `EreaderCompactAudioFooter` (reusing `_sleepTimerLabel` and `_showSleepTimerSheet`), and verify with `flutter test --no-pub test/ereader/ereader_shell_test.dart`.

## 3. Pinned Book Detail CTA and Non-E.reader Fallback Cleanup

- [x] 3.1 Refactor `_buildEreaderDetailSheet` in `apps/onas_app/lib/screens/library_screen.dart` to pin `_buildEreaderOpenBookButton` (`"Đọc & Nghe tiếp"` / `"Bắt đầu đọc & nghe"`) at the bottom outside a virtualized `Expanded(child: ListView.builder(...))` chapter TOC (with short-height fallback), and remove legacy non-*E.reader* branches in `library_screen.dart` and `reader_screen.dart`; verify `"Đọc & Nghe tiếp"` stays visible without scrolling on a 250-chapter book in `apps/onas_app/test/ereader/ereader_library_test.dart`.

## 4. Integration, Accessibility, and Knowledge Verification

- [x] 4.1 Update `apps/onas_app/test/responsive_shell_test.dart` for *E.reader*-only Light/Dark `ThemeMode` switching and `MiniPlayerBar` -> Reader navigation, invoke `flutter_a11y_agent` to verify >= 4.5:1 contrast across *E.reader Cream* and *E.reader Dark*, and pass full `dart analyze apps/onas_app` and `flutter test --no-pub` in `apps/onas_app`.
- [x] 4.2 Update `knowledge/design/ui-responsive-system.md` and `knowledge/log.md` to reflect *E.reader*-only Light/Dark tokens, retirement of `FullPlayerView`, and the mobile sleep timer + pinned CTA fixes.
