import 'dart:async';

import 'package:flutter/material.dart';

import '../controllers/library_controller.dart';
import '../controllers/player_controller.dart';
import '../controllers/prerender_queue_controller.dart';
import '../controllers/tts_controller.dart';
import '../layout/onas_adaptive_layout.dart';
import '../models/audiobook_models.dart';
import '../theme/onas_theme.dart';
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

  @override
  void initState() {
    super.initState();
    unawaited(widget.ttsController.autoInitializeIfReady());
  }

  void _openBookInReader(Audiobook book) {
    widget.playerController.loadBook(book, autoPlay: true);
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
        pageBuilder: (_, _, _) =>
            FullPlayerView(controller: widget.playerController),
      ),
    );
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
          onExpand: () => _openFullPlayer(context),
        );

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
                  icon: Icon(Icons.graphic_eq_outlined),
                  selectedIcon: Icon(Icons.graphic_eq_rounded),
                  label: 'Giọng & Engine',
                ),
              ],
            ),
          );
        }

        return Scaffold(
          body: SafeArea(
            child: Row(
              children: [
                NavigationRail(
                  selectedIndex: _selectedTab,
                  extended: spec.width >= 1200,
                  labelType: spec.width >= 1200
                      ? NavigationRailLabelType.none
                      : NavigationRailLabelType.all,
                  onDestinationSelected: (idx) =>
                      setState(() => _selectedTab = idx),
                  leading: const ExcludeSemantics(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Icon(Icons.auto_stories_rounded, size: 28),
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
                    NavigationRailDestination(
                      icon: Icon(Icons.graphic_eq_outlined),
                      selectedIcon: Icon(Icons.graphic_eq_rounded),
                      label: Text('Giọng & Engine'),
                    ),
                  ],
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
