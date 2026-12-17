import 'dart:async';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../controllers/library_controller.dart';
import '../controllers/player_controller.dart';
import '../controllers/prerender_queue_controller.dart';
import '../controllers/tts_controller.dart';
import '../layout/onas_adaptive_layout.dart';
import '../models/audiobook_models.dart';
import '../theme/onas_theme.dart';
import '../widgets/ereader_chrome.dart';
import '../widgets/player_sheets.dart';
import 'library_screen.dart';
import 'reader_screen.dart';
import 'voices_engine_screen.dart';

/// Top-level adaptive shell switching between bottom [NavigationBar] (Compact)
/// and left [NavigationRail] (Medium/Expanded), with a persistent Mini-Player.
class OnasShellScreen extends StatefulWidget {
  const OnasShellScreen({
    super.key,
    required this.libraryController,
    required this.playerController,
    required this.ttsController,
    required this.themeController,
    this.preRenderQueueController,
  });

  final LibraryController libraryController;
  final PlayerController playerController;
  final TtsController ttsController;
  final ThemeController themeController;
  final PreRenderQueueController? preRenderQueueController;

  @override
  State<OnasShellScreen> createState() => _OnasShellScreenState();
}

class _OnasShellScreenState extends State<OnasShellScreen> {
  int _selectedTab = 0;
  bool? _sidebarExtendedOverride;
  String _appVersion = '0.4.0';

  @override
  void initState() {
    super.initState();
    unawaited(widget.ttsController.autoInitializeIfReady());
    unawaited(_loadAppVersion());
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final ver = info.version.trim();
      if (mounted && ver.isNotEmpty) {
        setState(() => _appVersion = ver);
      }
    } catch (_) {
      // Keep default version string when platform package info is unavailable.
    }
  }

  void _openBookInReader(Audiobook book, {int? chapterIndex}) {
    widget.playerController.openOrResumeBook(book);
    if (chapterIndex != null) {
      final active = widget.playerController.activeBook;
      if (active != null &&
          chapterIndex >= 0 &&
          chapterIndex < active.chapters.length) {
        widget.playerController.selectChapter(chapterIndex);
      }
    }
    setState(() => _selectedTab = 1);
  }

  void _openFullPlayer(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        fullscreenDialog: true,
        transitionDuration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 220),
        reverseTransitionDuration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 180),
        pageBuilder: (_, _, _) => FullPlayerView(
          controller: widget.playerController,
          fontFamily: widget.themeController.readerFontFamily,
        ),
      ),
    );
  }

  Widget _buildEreaderPrimaryRow() {
    final fontFamily = widget.themeController.readerFontFamily;
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: EreaderBrand(fontFamily: fontFamily),
          ),
        ),
        EreaderNavTabs(
          activeTab: _selectedTab,
          fontFamily: fontFamily,
          onSelectTab: (index) => setState(() => _selectedTab = index),
        ),
      ],
    );
  }

  Widget _buildEreaderBackButton(
    BuildContext context, {
    required String label,
    VoidCallback? onPressed,
  }) {
    final palette = OnasThemeExtension.of(context);
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      child: IconButton(
        key: const Key('ereaderChromeBackBtn'),
        tooltip: label,
        onPressed: onPressed,
        color: palette.foreground,
        icon: const Icon(Icons.arrow_back_rounded),
      ),
    );
  }

  Widget _buildEreaderSecondaryRow(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    final fontFamily = widget.themeController.readerFontFamily;
    final base =
        Theme.of(context).textTheme.labelMedium?.copyWith(
          fontSize: 12,
          color: palette.primary,
          fontWeight: FontWeight.w500,
        ) ??
        TextStyle(fontSize: 12, color: palette.primary);
    final uiStyle = OnasFontResolver.ui(fontFamily, base: base);
    switch (_selectedTab) {
      case 0:
        return ListenableBuilder(
          listenable: widget.libraryController,
          builder: (context, _) => Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Thư viện sách nói • ${widget.libraryController.filteredBooks.length} cuốn',
              key: const Key('ereaderLibraryChromeLabel'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: uiStyle,
            ),
          ),
        );
      case 1:
        return ListenableBuilder(
          listenable: widget.playerController,
          builder: (context, _) {
            final book = widget.playerController.activeBook;
            final badge = book == null
                ? 'Chưa chọn sách'
                : 'Chương ${widget.playerController.chapterIndex + 1} / ${book.chapters.length}';
            return Row(
              children: [
                _buildEreaderBackButton(
                  context,
                  label: 'Quay lại Thư viện',
                  onPressed: () => setState(() => _selectedTab = 0),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    badge,
                    key: const Key('ereaderReaderChapterBadge'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: OnasTheme.tabular(
                      uiStyle.copyWith(
                        color: palette.foreground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      case 2:
        return Row(
          children: [
            _buildEreaderBackButton(
              context,
              label: 'Quay lại Thư viện',
              onPressed: () => setState(() => _selectedTab = 0),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'Engine & Cài đặt',
                key: const Key('ereaderSettingsChromeLabel'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: OnasFontResolver.ui(
                  fontFamily,
                  base: base.copyWith(
                    color: palette.foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        );
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    final displayFeatures = MediaQuery.displayFeaturesOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final spec = OnasAdaptiveSpec.resolve(
          constraints: constraints,
          displayFeatures: displayFeatures,
        );

        final body = IndexedStack(
          index: _selectedTab,
          children: [
            LibraryScreen(
              controller: widget.libraryController,
              spec: spec,
              onOpenBook: _openBookInReader,
              onOpenChapter: (book, chapterIndex) =>
                  _openBookInReader(book, chapterIndex: chapterIndex),
              preRenderQueueController: widget.preRenderQueueController,
              fontFamily: widget.themeController.readerFontFamily,
            ),
            ReaderScreen(
              controller: widget.playerController,
              spec: spec,
              themeController: widget.themeController,
              preRenderQueueController: widget.preRenderQueueController,
            ),
            VoicesEngineScreen(
              ttsController: widget.ttsController,
              themeController: widget.themeController,
              playerController: widget.playerController,
              preRenderQueueController: widget.preRenderQueueController,
            ),
          ],
        );

        final miniPlayer = MiniPlayerBar(
          controller: widget.playerController,
          fontFamily: widget.themeController.readerFontFamily,
          onExpand: () => _openFullPlayer(context),
        );

        final palette = OnasThemeExtension.of(context);
        final tokens = OnasComponentTokens.of(context);

        if (tokens.usesEreaderLayout) {
          return Scaffold(
            backgroundColor: palette.background,
            body: SafeArea(
              child: Column(
                children: [
                  EreaderTopChrome(
                    primary: _buildEreaderPrimaryRow(),
                    secondary: _buildEreaderSecondaryRow(context),
                  ),
                  Expanded(child: body),
                  // The Reader workspace embeds its own inline scrubber/audio
                  // dock on every posture, so the global mini player is hidden
                  // there to avoid duplicate controls.
                  if (_selectedTab != 1) miniPlayer,
                ],
              ),
            ),
          );
        }

        if (spec.isCompact) {
          return Scaffold(
            body: SafeArea(
              child: Column(
                children: [
                  Expanded(child: body),
                  miniPlayer,
                ],
              ),
            ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: _selectedTab,
              onDestinationSelected: (idx) =>
                  setState(() => _selectedTab = idx),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.library_books_outlined),
                  selectedIcon: Icon(Icons.library_books_rounded),
                  label: 'Thư viện',
                ),
                NavigationDestination(
                  icon: Icon(Icons.menu_book_outlined),
                  selectedIcon: Icon(Icons.menu_book_rounded),
                  label: 'Đọc & Nghe',
                ),
                NavigationDestination(
                  icon: Icon(Icons.settings_outlined),
                  selectedIcon: Icon(Icons.settings_rounded),
                  label: 'Cài đặt',
                ),
              ],
            ),
          );
        }

        final isExtended = _sidebarExtendedOverride ?? (spec.width >= 1200);
        final isSettingsSelected = _selectedTab == 2;
        final colorScheme = Theme.of(context).colorScheme;

        return Scaffold(
          body: SafeArea(
            child: Row(
              children: [
                NavigationRail(
                  selectedIndex: _selectedTab < 2 ? _selectedTab : null,
                  extended: isExtended,
                  minExtendedWidth: 220,
                  labelType: NavigationRailLabelType.none,
                  onDestinationSelected: (idx) =>
                      setState(() => _selectedTab = idx),
                  leading: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    child: isExtended
                        ? SizedBox(
                            width: 204,
                            child: Row(
                              children: [
                                const ExcludeSemantics(
                                  child: Padding(
                                    padding: EdgeInsets.only(left: 8),
                                    child: Icon(
                                      Icons.auto_stories_rounded,
                                      size: 26,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Onas Audio',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ),
                                IconButton(
                                  key: const Key('sidebarToggleBtn'),
                                  tooltip: 'Thu gọn thanh bên',
                                  onPressed: () => setState(
                                    () => _sidebarExtendedOverride = false,
                                  ),
                                  icon: const Icon(Icons.menu_open_rounded),
                                ),
                              ],
                            ),
                          )
                        : IconButton(
                            key: const Key('sidebarToggleBtn'),
                            tooltip: 'Mở rộng thanh bên',
                            onPressed: () =>
                                setState(() => _sidebarExtendedOverride = true),
                            icon: const Icon(Icons.menu_rounded),
                          ),
                  ),
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.library_books_outlined),
                      selectedIcon: Icon(Icons.library_books_rounded),
                      label: Text('Thư viện'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.menu_book_outlined),
                      selectedIcon: Icon(Icons.menu_book_rounded),
                      label: Text('Đọc & Nghe'),
                    ),
                  ],
                  trailing: Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: isExtended
                              ? CrossAxisAlignment.start
                              : CrossAxisAlignment.center,
                          children: [
                            Semantics(
                              button: true,
                              selected: isSettingsSelected,
                              label: 'Cài đặt',
                              child: Tooltip(
                                message: 'Cài đặt · Giọng & Engine',
                                child: InkWell(
                                  key: const Key('sidebarSettingsButton'),
                                  borderRadius: BorderRadius.circular(24),
                                  onTap: () => setState(() => _selectedTab = 2),
                                  child: Container(
                                    width: isExtended ? 204 : 56,
                                    constraints: const BoxConstraints(
                                      minHeight: 48,
                                    ),
                                    padding: EdgeInsets.symmetric(
                                      horizontal: isExtended ? 16 : 0,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isSettingsSelected
                                          ? colorScheme.secondaryContainer
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(24),
                                    ),
                                    child: isExtended
                                        ? Row(
                                            children: [
                                              Icon(
                                                isSettingsSelected
                                                    ? Icons.settings_rounded
                                                    : Icons.settings_outlined,
                                                color: isSettingsSelected
                                                    ? colorScheme
                                                          .onSecondaryContainer
                                                    : colorScheme
                                                          .onSurfaceVariant,
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Text(
                                                  'Cài đặt',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .labelLarge
                                                      ?.copyWith(
                                                        fontWeight:
                                                            isSettingsSelected
                                                            ? FontWeight.w600
                                                            : FontWeight.w500,
                                                        color:
                                                            isSettingsSelected
                                                            ? colorScheme
                                                                  .onSecondaryContainer
                                                            : colorScheme
                                                                  .onSurfaceVariant,
                                                      ),
                                                ),
                                              ),
                                            ],
                                          )
                                        : Center(
                                            child: Icon(
                                              isSettingsSelected
                                                  ? Icons.settings_rounded
                                                  : Icons.settings_outlined,
                                              color: isSettingsSelected
                                                  ? colorScheme
                                                        .onSecondaryContainer
                                                  : colorScheme
                                                        .onSurfaceVariant,
                                            ),
                                          ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: isExtended ? 16 : 0,
                              ),
                              child: Text(
                                'v$_appVersion',
                                key: const Key('sidebarVersionText'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(color: palette.primary),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  child: Column(
                    children: [
                      Expanded(child: body),
                      miniPlayer,
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
