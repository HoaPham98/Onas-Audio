import 'dart:async';

import 'package:flutter/material.dart';

import '../controllers/background_music_controller.dart';
import '../controllers/library_controller.dart';
import '../controllers/player_controller.dart';
import '../controllers/prerender_queue_controller.dart';
import '../controllers/tts_controller.dart';
import '../layout/onas_adaptive_layout.dart';
import '../models/audiobook_models.dart';
import '../services/router_telemetry_service.dart';
import '../theme/onas_theme.dart';
import '../widgets/ereader_chrome.dart';
import '../widgets/player_sheets.dart';
import 'library_screen.dart';
import 'reader_screen.dart';
import 'voices_engine_screen.dart';

/// Top-level adaptive *E.reader* shell with 2-hairline top chrome and a
/// persistent Mini-Player on non-Reader tabs.
class OnasShellScreen extends StatefulWidget {
  const OnasShellScreen({
    super.key,
    required this.libraryController,
    required this.playerController,
    this.backgroundMusicController,
    required this.ttsController,
    required this.themeController,
    this.preRenderQueueController,
    this.routerTelemetryService,
  });

  final LibraryController libraryController;
  final PlayerController playerController;
  final BackgroundMusicController? backgroundMusicController;
  final TtsController ttsController;
  final ThemeController themeController;
  final PreRenderQueueController? preRenderQueueController;
  final RouterTelemetryService? routerTelemetryService;

  @override
  State<OnasShellScreen> createState() => _OnasShellScreenState();
}

class _OnasShellScreenState extends State<OnasShellScreen> {
  int _selectedTab = 0;

  @override
  void initState() {
    super.initState();
    unawaited(widget.ttsController.autoInitializeIfReady());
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

  Widget _buildEreaderPrimaryRow() {
    final fontFamily = widget.themeController.readerFontFamily;
    return Row(
      children: [
        Expanded(
          flex: 2,
          child: Align(
            alignment: Alignment.centerLeft,
            child: EreaderBrand(fontFamily: fontFamily),
          ),
        ),
        Expanded(
          flex: 3,
          child: Align(
            alignment: Alignment.centerRight,
            child: EreaderNavTabs(
              activeTab: _selectedTab,
              fontFamily: fontFamily,
              onSelectTab: (index) => setState(() => _selectedTab = index),
            ),
          ),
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
              backgroundMusicController: widget.backgroundMusicController,
              spec: spec,
              themeController: widget.themeController,
              preRenderQueueController: widget.preRenderQueueController,
            ),
            VoicesEngineScreen(
              ttsController: widget.ttsController,
              themeController: widget.themeController,
              playerController: widget.playerController,
              preRenderQueueController: widget.preRenderQueueController,
              routerTelemetryService: widget.routerTelemetryService,
            ),
          ],
        );

        final miniPlayer = MiniPlayerBar(
          controller: widget.playerController,
          fontFamily: widget.themeController.readerFontFamily,
          onExpand: () => setState(() => _selectedTab = 1),
        );

        final palette = OnasThemeExtension.of(context);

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
      },
    );
  }
}
