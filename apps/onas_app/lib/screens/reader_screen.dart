import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../controllers/player_controller.dart';
import '../controllers/prerender_queue_controller.dart';
import '../layout/onas_adaptive_layout.dart';
import '../models/audiobook_models.dart';
import '../theme/onas_theme.dart';
import '../utils/vietnamese_nfc.dart';
import '../widgets/ereader_chrome.dart';
import '../widgets/player_sheets.dart';
import '../widgets/prerender_queue_card.dart';

/// Reader workspace with chapter Table of Contents, Hybrid Editorial Book/Focus
/// presentation, typography controls (`Aa`), and deterministic two-phase
/// auto-scroll across chapters and long prose blocks.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.controller,
    required this.spec,
    this.themeController,
    this.preRenderQueueController,
  });

  final PlayerController controller;
  final OnasAdaptiveSpec spec;
  final ThemeController? themeController;
  final PreRenderQueueController? preRenderQueueController;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  late final ThemeController _fallbackThemeController = ThemeController();
  bool _ereaderAudioVisible = true;
  bool _ereaderLightSheet = false;

  ThemeController get _themeController =>
      widget.themeController ?? _fallbackThemeController;

  @override
  void dispose() {
    _fallbackThemeController.dispose();
    super.dispose();
  }

  void _openTocSheet(BuildContext context, Audiobook book) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: _ChapterTocList(
          book: book,
          activeIndex: widget.controller.chapterIndex,
          preRenderQueueController: widget.preRenderQueueController,
          onSelect: (index) {
            widget.controller.selectChapter(index);
            Navigator.of(ctx).pop();
          },
        ),
      ),
    );
  }

  void _openAppearanceSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: _ReaderAppearanceSheet(themeController: _themeController),
      ),
    );
  }

  Color _ereaderSheetBg(OnasPalette palette, OnasComponentTokens tokens) {
    return _ereaderLightSheet ? palette.surface : tokens.readerSheetBg;
  }

  void _toggleEreaderAudio() {
    setState(() => _ereaderAudioVisible = !_ereaderAudioVisible);
  }

  void _toggleEreaderSheetContrast() {
    setState(() => _ereaderLightSheet = !_ereaderLightSheet);
  }

  Widget _buildEreaderCompactHeader(
    BuildContext context,
    OnasPalette palette,
    Audiobook book,
  ) {
    final fontFamily = _themeController.readerFontFamily;
    final author = normalizeVietnameseNfc(book.author).trim();
    return Padding(
      key: const Key('ereaderReaderCreamHeader'),
      padding: const EdgeInsets.fromLTRB(20, 8, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  normalizeVietnameseNfc(book.title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: OnasFontResolver.display(
                    fontFamily,
                    base: TextStyle(
                      color: palette.foreground,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                    ),
                  ),
                ),
                if (author.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    author,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: OnasFontResolver.ui(
                      fontFamily,
                      base: TextStyle(
                        color: palette.primary,
                        fontSize: 12,
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          ExcludeSemantics(
            child: Icon(
              Icons.bookmark_border_rounded,
              color: palette.secondary,
              size: 20,
            ),
          ),
        ],
      ),
    );
  }

  _SentenceReaderPane _buildEreaderReaderPane(
    BuildContext context, {
    required Audiobook book,
    required Chapter chapter,
    Widget? audioOverlay,
    Widget? scrollAwayHeader,
    bool? showTocButton,
  }) {
    return _SentenceReaderPane(
      book: book,
      chapter: chapter,
      chapterNumber: widget.controller.chapterIndex + 1,
      activeRangeStart: widget.controller.activeRangeStart,
      activeRangeEnd: widget.controller.activeRangeEnd,
      isPlaying: widget.controller.isPlaying,
      showTocButton:
          showTocButton ??
          (widget.spec.isTabletop || !widget.spec.hasVerticalSplit),
      viewMode: _themeController.readerViewMode,
      fontFamily: _themeController.readerFontFamily,
      fontSize: _themeController.readerFontSize,
      onOpenToc: () => _openTocSheet(context, book),
      onOpenAppearance: () => _openAppearanceSheet(context),
      onSelectSentence: widget.controller.selectSentence,
      ereaderMode: true,
      lightSheet: _ereaderLightSheet,
      audioVisible: _ereaderAudioVisible,
      onToggleAudio: _toggleEreaderAudio,
      onToggleContrast: _toggleEreaderSheetContrast,
      ereaderAudioOverlay: audioOverlay,
      ereaderScrollAwayHeader: scrollAwayHeader,
    );
  }

  Widget _buildEreaderTocDock(
    BuildContext context,
    OnasPalette palette,
    OnasComponentTokens tokens,
    Audiobook book,
  ) {
    return Material(
      color: palette.background,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // On short viewports (e.g. phone landscape), place the audio dock
          // above the TOC inside a scroll view so it stays immediately visible
          // without vertical overflow.
          if (constraints.maxHeight < 460) {
            return SingleChildScrollView(
              key: const PageStorageKey<String>('ereader_reader_dock_scroll'),
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_ereaderAudioVisible) ...[
                    const SizedBox(height: 10),
                    EreaderAudioDock(
                      controller: widget.controller,
                      fontFamily: _themeController.readerFontFamily,
                    ),
                    const SizedBox(height: 10),
                  ],
                  _ChapterTocList(
                    book: book,
                    activeIndex: widget.controller.chapterIndex,
                    preRenderQueueController: widget.preRenderQueueController,
                    onSelect: widget.controller.selectChapter,
                    ereaderMode: true,
                    embedded: true,
                  ),
                ],
              ),
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 56,
                child: Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    Positioned(
                      right: -28,
                      top: -36,
                      child: EreaderOrb(
                        size: 112,
                        orbColor: palette.accent,
                        ringColor: palette.accent,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: _ChapterTocList(
                    book: book,
                    activeIndex: widget.controller.chapterIndex,
                    preRenderQueueController: widget.preRenderQueueController,
                    onSelect: widget.controller.selectChapter,
                    ereaderMode: true,
                    embedded: false,
                  ),
                ),
              ),
              if (_ereaderAudioVisible)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                  child: EreaderAudioDock(
                    controller: widget.controller,
                    fontFamily: _themeController.readerFontFamily,
                  ),
                )
              else
                const SizedBox(height: 16),
            ],
          );
        },
      ),
    );
  }

  Widget _buildEreaderShortLandscapeLayout(
    BuildContext context, {
    required OnasPalette palette,
    required OnasComponentTokens tokens,
    required Audiobook book,
    required Chapter chapter,
    required Color sheetBg,
    required ReaderFontFamily fontFamily,
  }) {
    final pane = _buildEreaderReaderPane(
      context,
      book: book,
      chapter: chapter,
      showTocButton: false,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // Reserve at least 250dp for the inline scrubber + quick TOC column.
        final rowWidth = math.max(0.0, constraints.maxWidth - 44.0);
        final leftWidth = math.min(
          constraints.maxWidth * 0.58,
          math.max(240.0, rowWidth - 250.0),
        );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: leftWidth.clamp(0.0, constraints.maxWidth).toDouble(),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(tokens.readerSheetRadius),
                  child: ColoredBox(color: sheetBg, child: pane),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 10, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_ereaderAudioVisible) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: ColoredBox(
                          color: sheetBg,
                          child: EreaderInlineAudioBar(
                            controller: widget.controller,
                            fontFamily: fontFamily,
                            lightSheet: _ereaderLightSheet,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Expanded(
                      child: _ChapterTocList(
                        book: book,
                        activeIndex: widget.controller.chapterIndex,
                        preRenderQueueController:
                            widget.preRenderQueueController,
                        onSelect: widget.controller.selectChapter,
                        ereaderMode: true,
                        embedded: false,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildEreaderWorkspace(
    BuildContext context,
    OnasPalette palette,
    OnasComponentTokens tokens,
    Audiobook book,
    Chapter chapter,
  ) {
    final sheetBg = _ereaderSheetBg(palette, tokens);
    final fontFamily = _themeController.readerFontFamily;

    if (widget.spec.isTabletop) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final hinge = widget.spec.horizontalHalfOpenedHinge!;
          final box = context.findRenderObject() as RenderBox?;
          final originY = (box == null || !box.attached || !box.hasSize)
              ? MediaQuery.paddingOf(context).top + 96.0
              : box.localToGlobal(Offset.zero).dy;
          final gap = hinge.bounds.height.clamp(0.0, 48.0);
          final localTop = (hinge.bounds.top - originY)
              .clamp(0.0, math.max(0.0, constraints.maxHeight - gap))
              .toDouble();
          final pane = _buildEreaderReaderPane(
            context,
            book: book,
            chapter: chapter,
          );
          return Column(
            children: [
              SizedBox(
                height: localTop,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      tokens.readerSheetRadius,
                    ),
                    child: ColoredBox(color: sheetBg, child: pane),
                  ),
                ),
              ),
              SizedBox(height: gap),
              Expanded(
                child: _ereaderAudioVisible
                    ? SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
                        child: EreaderAudioDock(
                          controller: widget.controller,
                          fontFamily: fontFamily,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          );
        },
      );
    }

    if (widget.spec.hasVerticalSplit) {
      final pane = _buildEreaderReaderPane(
        context,
        book: book,
        chapter: chapter,
      );
      final isDesktopWide =
          !widget.spec.isMediumPortrait && widget.spec.width >= 1200;
      return OnasTwoPane(
        spec: widget.spec,
        startPaneFraction: isDesktopWide ? 0.74 : 0.62,
        minStartPaneWidth: 420,
        maxStartPaneWidth: math.max(420.0, widget.spec.width - 420.0),
        // Medium two-pane dock needs room for the 264dp-wide audio controls.
        minEndPaneWidth: widget.spec.isMediumPortrait ? 340 : 320,
        startPane: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: ClipRRect(
            borderRadius: BorderRadius.only(
              topRight: Radius.circular(tokens.readerSheetRadius),
            ),
            child: ColoredBox(color: sheetBg, child: pane),
          ),
        ),
        endPane: _buildEreaderTocDock(context, palette, tokens, book),
      );
    }

    if (widget.spec.isShortLandscape) {
      return _buildEreaderShortLandscapeLayout(
        context,
        palette: palette,
        tokens: tokens,
        book: book,
        chapter: chapter,
        sheetBg: sheetBg,
        fontFamily: fontFamily,
      );
    }

    if (widget.spec.isCompactPortrait) {
      final overlay = _ereaderAudioVisible
          ? EreaderInlineAudioBar(
              controller: widget.controller,
              fontFamily: fontFamily,
              lightSheet: _ereaderLightSheet,
            )
          : null;
      final pane = _buildEreaderReaderPane(
        context,
        book: book,
        chapter: chapter,
        audioOverlay: overlay,
        scrollAwayHeader: _buildEreaderCompactHeader(context, palette, book),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: pane),
          if (_ereaderAudioVisible)
            EreaderCompactAudioFooter(
              controller: widget.controller,
              fontFamily: fontFamily,
            ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final short =
            constraints.maxHeight < 430 || widget.spec.isShortLandscape;
        final overlay = _ereaderAudioVisible
            ? EreaderInlineAudioBar(
                controller: widget.controller,
                fontFamily: fontFamily,
                lightSheet: _ereaderLightSheet,
              )
            : null;
        final pane = _buildEreaderReaderPane(
          context,
          book: book,
          chapter: chapter,
          audioOverlay: overlay,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!short) _buildEreaderCompactHeader(context, palette, book),
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  short ? 10 : 0,
                  16,
                  _ereaderAudioVisible ? 0 : 12,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(tokens.readerSheetRadius),
                  child: ColoredBox(color: sheetBg, child: pane),
                ),
              ),
            ),
            if (_ereaderAudioVisible)
              EreaderCompactAudioFooter(
                controller: widget.controller,
                fontFamily: fontFamily,
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.controller, _themeController]),
      builder: (context, _) {
        final palette = OnasThemeExtension.of(context);
        final tokens = OnasComponentTokens.of(context);
        final book = widget.controller.activeBook;
        final chapter = widget.controller.activeChapter;
        if (book == null || chapter == null) {
          return const Center(
            child: Text('Chọn một cuốn sách từ Thư viện để đọc.'),
          );
        }

        return _buildEreaderWorkspace(context, palette, tokens, book, chapter);
      },
    );
  }
}

class _ChapterTocList extends StatelessWidget {
  const _ChapterTocList({
    required this.book,
    required this.activeIndex,
    required this.onSelect,
    this.preRenderQueueController,
    this.ereaderMode = false,
    this.embedded = false,
  });

  final Audiobook book;
  final int activeIndex;
  final ValueChanged<int> onSelect;
  final PreRenderQueueController? preRenderQueueController;
  final bool ereaderMode;
  final bool embedded;

  void _openPrepareOfflineSheet(BuildContext context) {
    final queue = preRenderQueueController;
    if (queue == null) return;
    final remaining = book.chapters.sublist(
      activeIndex.clamp(0, book.chapters.length),
    );
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Semantics(
                header: true,
                child: Text(
                  'Chuẩn bị nghe offline',
                  style: Theme.of(ctx).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            ListTile(
              minTileHeight: 48,
              leading: const Icon(Icons.playlist_add_check_rounded),
              title: const Text('3 chương tiếp theo'),
              onTap: () {
                Navigator.of(ctx).pop();
                unawaited(
                  queue.enqueueChapters(
                    book: book,
                    chapters: remaining.take(3).toList(),
                  ),
                );
              },
            ),
            ListTile(
              minTileHeight: 48,
              leading: const Icon(Icons.library_music_outlined),
              title: const Text('10 chương tiếp theo'),
              onTap: () {
                Navigator.of(ctx).pop();
                unawaited(
                  queue.enqueueChapters(
                    book: book,
                    chapters: remaining.take(10).toList(),
                  ),
                );
              },
            ),
            ListTile(
              minTileHeight: 48,
              leading: const Icon(Icons.download_for_offline_outlined),
              title: Text('Tất cả chương còn lại (${remaining.length} chương)'),
              onTap: () {
                Navigator.of(ctx).pop();
                unawaited(
                  queue.enqueueChapters(book: book, chapters: remaining),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    final queue = preRenderQueueController;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Mục lục • ${book.title}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (queue != null)
                OutlinedButton.icon(
                  key: const Key('tocPrepareOfflineBtn'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: () => _openPrepareOfflineSheet(context),
                  icon: const Icon(Icons.download_for_offline_outlined),
                  label: const Text('Chuẩn bị nghe offline'),
                ),
            ],
          ),
        ),
        if (queue != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: PreRenderQueueCard(queue: queue, palette: palette),
          ),
        const Divider(height: 1),
        if (embedded)
          queue != null
              ? ListenableBuilder(
                  listenable: queue,
                  builder: (context, _) =>
                      _buildChapterListView(palette, queue),
                )
              : _buildChapterListView(palette, null)
        else
          Expanded(
            child: queue != null
                ? ListenableBuilder(
                    listenable: queue,
                    builder: (context, _) =>
                        _buildChapterListView(palette, queue),
                  )
                : _buildChapterListView(palette, null),
          ),
      ],
    );
  }

  Widget _buildChapterListView(
    OnasPalette palette,
    PreRenderQueueController? queue,
  ) {
    return Material(
      type: MaterialType.transparency,
      clipBehavior: Clip.hardEdge,
      child: ListView.builder(
        key: embedded ? null : const PageStorageKey<String>('reader_toc_list'),
        shrinkWrap: embedded,
        physics: embedded ? const NeverScrollableScrollPhysics() : null,
        itemCount: book.chapters.length,
        itemBuilder: (context, index) {
          final ch = book.chapters[index];
          final selected = index == activeIndex;
          final isCached = queue?.isChapterCached(ch.id) ?? false;
          return ListTile(
            minTileHeight: 48,
            selected: selected,
            selectedTileColor: palette.accentSoft,
            leading: Icon(
              selected
                  ? Icons.play_circle_filled_rounded
                  : Icons.article_outlined,
              color: selected ? palette.accent : palette.primary,
            ),
            title: Text(
              ch.title,
              style: TextStyle(
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: palette.foreground,
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isCached) ...[
                  Icon(
                    Icons.offline_pin_rounded,
                    size: 16,
                    color: palette.accent,
                    semanticLabel: 'Đã tạo offline',
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  PlayerController.formatDuration(ch.totalDurationSeconds),
                  style:
                      OnasTheme.tabular(
                        Theme.of(context).textTheme.labelSmall ??
                            const TextStyle(fontSize: 11),
                      ).copyWith(
                        color: selected ? palette.foreground : palette.primary,
                      ),
                ),
              ],
            ),
            onTap: () => onSelect(index),
          );
        },
      ),
    );
  }
}

class _ReaderAppearanceSheet extends StatelessWidget {
  const _ReaderAppearanceSheet({required this.themeController});

  final ThemeController themeController;

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    return ListenableBuilder(
      listenable: themeController,
      builder: (context, _) {
        final fontSize = themeController.readerFontSize;
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Giao diện đọc',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 16),
              Semantics(
                header: true,
                child: Text(
                  'CHẾ ĐỘ HIỂN THỊ',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: palette.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SegmentedButton<ReaderViewMode>(
                key: const Key('readerViewModeToggle'),
                segments: const [
                  ButtonSegment(
                    value: ReaderViewMode.bookPage,
                    icon: Icon(Icons.menu_book_rounded),
                    label: Text('Trang sách'),
                  ),
                  ButtonSegment(
                    value: ReaderViewMode.focus,
                    icon: Icon(Icons.format_align_left_rounded),
                    label: Text('Tập trung'),
                  ),
                ],
                selected: {themeController.readerViewMode},
                onSelectionChanged: (modes) {
                  if (modes.isNotEmpty) {
                    themeController.setReaderViewMode(modes.first);
                  }
                },
              ),
              const SizedBox(height: 16),
              Semantics(
                header: true,
                child: Text(
                  'KIỂU CHỮ',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: palette.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                key: const PageStorageKey<String>(
                  'readerFontFamilyChooserScroll',
                ),
                scrollDirection: Axis.horizontal,
                child: Row(
                  key: const Key('readerFontFamilyToggle'),
                  children: [
                    for (final family in ReaderFontFamily.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          key: Key('readerFontFamilyChip_${family.name}'),
                          label: Text(family.label),
                          labelStyle: OnasFontResolver.ui(
                            family,
                            base: TextStyle(
                              fontSize: 14,
                              fontWeight:
                                  themeController.readerFontFamily == family
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                          materialTapTargetSize: MaterialTapTargetSize.padded,
                          selected: themeController.readerFontFamily == family,
                          onSelected: (_) =>
                              themeController.setReaderFontFamily(family),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'CỠ CHỮ',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: palette.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${fontSize.round()} px',
                    key: const Key('readerFontSizeReadout'),
                    style: OnasTheme.tabular(
                      Theme.of(context).textTheme.labelLarge ??
                          const TextStyle(fontSize: 14),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  IconButton(
                    key: const Key('readerFontDecreaseBtn'),
                    tooltip: 'Giảm cỡ chữ',
                    onPressed: fontSize > 15.0
                        ? () => themeController.setReaderFontSize(fontSize - 1)
                        : null,
                    icon: const Icon(Icons.remove_rounded),
                  ),
                  Expanded(
                    child: Slider(
                      key: const Key('readerFontSizeSlider'),
                      value: fontSize,
                      min: 15.0,
                      max: 24.0,
                      divisions: 9,
                      label: '${fontSize.round()} px',
                      semanticFormatterCallback: (value) =>
                          '${value.round()} px',
                      onChanged: themeController.setReaderFontSize,
                    ),
                  ),
                  IconButton(
                    key: const Key('readerFontIncreaseBtn'),
                    tooltip: 'Tăng cỡ chữ',
                    onPressed: fontSize < 24.0
                        ? () => themeController.setReaderFontSize(fontSize + 1)
                        : null,
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ParagraphBlock {
  const _ParagraphBlock({
    required this.startIndex,
    required this.endIndex,
    required this.kind,
    required this.sentences,
  });

  final int startIndex;
  final int endIndex;
  final String kind;
  final List<Sentence> sentences;
}

typedef _SheetColors = ({
  Color titleColor,
  Color bodyColor,
  Color mutedColor,
  Color accentColor,
  Color hairlineColor,
  Color highlightBg,
  Color highlightFg,
});

class _SentenceReaderPane extends StatefulWidget {
  const _SentenceReaderPane({
    required this.book,
    required this.chapter,
    required this.chapterNumber,
    required this.activeRangeStart,
    required this.activeRangeEnd,
    required this.isPlaying,
    required this.showTocButton,
    required this.viewMode,
    required this.fontFamily,
    required this.fontSize,
    required this.onOpenToc,
    required this.onOpenAppearance,
    required this.onSelectSentence,
    this.ereaderMode = false,
    this.lightSheet = false,
    this.audioVisible = false,
    this.onToggleAudio,
    this.onToggleContrast,
    this.ereaderAudioOverlay,
    this.ereaderScrollAwayHeader,
  });

  final Audiobook book;
  final Chapter chapter;
  final int chapterNumber;
  final int activeRangeStart;
  final int activeRangeEnd;
  final bool isPlaying;
  final bool showTocButton;
  final ReaderViewMode viewMode;
  final ReaderFontFamily fontFamily;
  final double fontSize;
  final VoidCallback onOpenToc;
  final VoidCallback onOpenAppearance;
  final ValueChanged<int> onSelectSentence;
  final bool ereaderMode;
  final bool lightSheet;
  final bool audioVisible;
  final VoidCallback? onToggleAudio;
  final VoidCallback? onToggleContrast;
  final Widget? ereaderAudioOverlay;
  final Widget? ereaderScrollAwayHeader;

  @override
  State<_SentenceReaderPane> createState() => _SentenceReaderPaneState();
}

final RegExp _headingInvisibleChars = RegExp(
  r'[\u200B-\u200D\uFEFF\u00AD\u2060]',
);
final RegExp _headingWhitespace = RegExp(r'\s+');

String _normalizeChapterHeading(String text) {
  return normalizeVietnameseNfc(text)
      .replaceAll(_headingInvisibleChars, '')
      .replaceAll(_headingWhitespace, ' ')
      .trim()
      .toLowerCase();
}

class _SentenceReaderPaneState extends State<_SentenceReaderPane> {
  static const double _compactToolbarExtent = 64.0;

  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _itemKeys = {};
  final Map<int, GlobalKey> _paragraphTextKeys = {};
  final GlobalKey _headerMeasureKey = GlobalKey();
  late List<_ParagraphBlock> _paragraphs;
  late String _normalizedChapterTitle;

  bool _autoScrollPaused = false;
  bool _programmaticScrolling = false;
  bool _headerMeasureScheduled = false;
  double _headerExtent = 54.0;
  int _scrollToken = 0;

  @override
  void initState() {
    super.initState();
    _paragraphs = _groupParagraphs(widget.chapter.sentences);
    _normalizedChapterTitle = _normalizeChapterHeading(widget.chapter.title);
    if (widget.activeRangeStart > 0 || widget.isPlaying) {
      _scheduleScrollToActive(immediate: true);
    }
  }

  @override
  void didUpdateWidget(covariant _SentenceReaderPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    final chapterChanged = widget.chapter.id != oldWidget.chapter.id;
    final titleChanged = widget.chapter.title != oldWidget.chapter.title;
    if (chapterChanged ||
        titleChanged ||
        widget.chapter.sentences.length != oldWidget.chapter.sentences.length) {
      _paragraphs = _groupParagraphs(widget.chapter.sentences);
      _normalizedChapterTitle = _normalizeChapterHeading(widget.chapter.title);
    }

    if (chapterChanged) {
      _autoScrollPaused = false;
      _itemKeys.clear();
      _paragraphTextKeys.clear();
      if (_scrollController.hasClients && widget.activeRangeStart == 0) {
        _programmaticScrolling = true;
        _scrollController.jumpTo(0);
        _programmaticScrolling = false;
      }
      _scheduleScrollToActive(immediate: true);
      return;
    }

    final rangeChanged = widget.activeRangeStart != oldWidget.activeRangeStart;
    final resumedPlaying = widget.isPlaying && !oldWidget.isPlaying;
    final modeChanged = widget.viewMode != oldWidget.viewMode;

    if (modeChanged) {
      _itemKeys.clear();
      _paragraphTextKeys.clear();
    }

    if ((rangeChanged || resumedPlaying || modeChanged) && !_autoScrollPaused) {
      _scheduleScrollToActive(immediate: modeChanged);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  List<_ParagraphBlock> _groupParagraphs(List<Sentence> sentences) {
    if (sentences.isEmpty) return const [];
    final blocks = <_ParagraphBlock>[];
    var start = 0;
    while (start < sentences.length) {
      final first = sentences[start];
      final paraId = first.paragraphId;
      var end = start;
      if (paraId != null && paraId.isNotEmpty) {
        while (end + 1 < sentences.length &&
            sentences[end + 1].paragraphId == paraId) {
          end++;
        }
      }
      blocks.add(
        _ParagraphBlock(
          startIndex: start,
          endIndex: end,
          kind: first.paragraphKind,
          sentences: sentences.sublist(start, end + 1),
        ),
      );
      start = end + 1;
    }
    return blocks;
  }

  int _paragraphIndexForSentence(int sentenceIndex) {
    if (_paragraphs.isEmpty) return 0;
    for (var i = 0; i < _paragraphs.length; i++) {
      final b = _paragraphs[i];
      if (sentenceIndex >= b.startIndex && sentenceIndex <= b.endIndex) {
        return i;
      }
    }
    return (_paragraphs.length - 1).clamp(0, _paragraphs.length);
  }

  bool _isDuplicateTitleBlock(_ParagraphBlock block) {
    if (block.kind != 'heading' || _normalizedChapterTitle.isEmpty) {
      return false;
    }
    final text = block.sentences.map((sentence) => sentence.text).join(' ');
    return _normalizeChapterHeading(text) == _normalizedChapterTitle;
  }

  bool _isDuplicateTitleSentence(int sentenceIndex) {
    if (_normalizedChapterTitle.isEmpty) return false;
    for (final block in _paragraphs) {
      if (sentenceIndex >= block.startIndex &&
          sentenceIndex <= block.endIndex) {
        return _isDuplicateTitleBlock(block);
      }
    }
    return false;
  }

  GlobalKey _keyForItem(int itemIndex) =>
      _itemKeys.putIfAbsent(itemIndex, GlobalKey.new);

  GlobalKey _keyForParagraphText(int paraIndex) =>
      _paragraphTextKeys.putIfAbsent(paraIndex, GlobalKey.new);

  void _scheduleScrollToActive({bool immediate = false}) {
    final token = ++_scrollToken;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || token != _scrollToken) return;
      _performScrollToActive(token: token, immediate: immediate, retry: 0);
    });
  }

  void _performScrollToActive({
    required int token,
    required bool immediate,
    required int retry,
  }) {
    if (!mounted || token != _scrollToken || !_scrollController.hasClients) {
      return;
    }
    if (widget.chapter.sentences.isEmpty) return;

    final isBookMode = widget.viewMode == ReaderViewMode.bookPage;
    final paraIndex = _paragraphIndexForSentence(widget.activeRangeStart);
    final targetItemIndex = isBookMode
        ? paraIndex + 1
        : widget.activeRangeStart + 1;
    final totalItems =
        1 + (isBookMode ? _paragraphs.length : widget.chapter.sentences.length);

    final itemCtx = _itemKeys[targetItemIndex]?.currentContext;
    if (itemCtx == null) {
      if (retry >= 2) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent <= 0) return;
      final ratio = totalItems <= 1 ? 0.0 : targetItemIndex / (totalItems - 1);
      final targetOffset = (ratio * maxExtent).clamp(0.0, maxExtent);
      _programmaticScrolling = true;
      _scrollController.jumpTo(targetOffset);
      _programmaticScrolling = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || token != _scrollToken) return;
        _performScrollToActive(
          token: token,
          immediate: immediate,
          retry: retry + 1,
        );
      });
      return;
    }

    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final duration = (immediate || disableAnimations)
        ? Duration.zero
        : const Duration(milliseconds: 280);

    if (isBookMode) {
      final scrolled = _scrollToExactSentenceInParagraph(
        paraIndex: paraIndex,
        duration: duration,
      );
      if (scrolled) return;
    }

    _programmaticScrolling = true;
    Scrollable.ensureVisible(
      itemCtx,
      duration: duration,
      curve: Curves.easeOutCubic,
      alignment: 0.28,
    ).whenComplete(() {
      _programmaticScrolling = false;
    });
  }

  bool _scrollToExactSentenceInParagraph({
    required int paraIndex,
    required Duration duration,
  }) {
    final textCtx = _paragraphTextKeys[paraIndex]?.currentContext;
    if (textCtx == null || !mounted) return false;
    final renderObj = textCtx.findRenderObject();
    if (renderObj is! RenderParagraph) return false;

    final block = _paragraphs[paraIndex];
    var charOffset = 0;
    var activeStartOffset = 0;
    var activeEndOffset = 0;
    var found = false;

    for (var i = 0; i < block.sentences.length; i++) {
      final globalIdx = block.startIndex + i;
      final text = block.sentences[i].text;
      if (i > 0) charOffset += 1;
      if (globalIdx == widget.activeRangeStart) {
        activeStartOffset = charOffset;
        activeEndOffset = charOffset + text.length;
        found = true;
        break;
      }
      charOffset += text.length;
    }
    if (!found) return false;

    final boxes = renderObj.getBoxesForSelection(
      TextSelection(
        baseOffset: activeStartOffset,
        extentOffset: activeEndOffset,
      ),
    );
    if (boxes.isEmpty) return false;

    final listBox = context.findRenderObject() as RenderBox?;
    if (listBox == null || !listBox.attached) return false;

    final paraOrigin = renderObj.localToGlobal(Offset.zero, ancestor: listBox);
    final sentenceTopInViewport = paraOrigin.dy + boxes.first.top;
    final desiredTopInViewport =
        _scrollController.position.viewportDimension * 0.28;
    final delta = sentenceTopInViewport - desiredTopInViewport;
    final targetOffset = (_scrollController.offset + delta).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );

    if (duration == Duration.zero) {
      _programmaticScrolling = true;
      _scrollController.jumpTo(targetOffset);
      _programmaticScrolling = false;
    } else {
      _programmaticScrolling = true;
      _scrollController
          .animateTo(
            targetOffset,
            duration: duration,
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
            _programmaticScrolling = false;
          });
    }
    return true;
  }

  bool _handleUserScroll(UserScrollNotification notification) {
    if (!_programmaticScrolling &&
        notification.direction != ScrollDirection.idle &&
        !_autoScrollPaused) {
      setState(() => _autoScrollPaused = true);
    }
    return false;
  }

  void _ensureHeaderMeasured() {
    if (_headerMeasureScheduled) return;
    _headerMeasureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _headerMeasureScheduled = false;
      if (!mounted) return;
      final box =
          _headerMeasureKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return;
      final measured = box.size.height;
      if ((measured - _headerExtent).abs() > 0.5) {
        setState(() => _headerExtent = measured);
      }
    });
  }

  Widget _buildProseItem(
    BuildContext context,
    OnasPalette palette,
    TextStyle baseStyle,
    _SheetColors sheetColors,
    bool isBookMode,
    int itemIndex,
  ) {
    if (itemIndex == 0) {
      return _buildEditorialHeader(
        context,
        palette,
        titleColor: sheetColors.titleColor,
        mutedColor: sheetColors.mutedColor,
        accentColor: sheetColors.accentColor,
        hairlineColor: sheetColors.hairlineColor,
      );
    }
    if (isBookMode) {
      final paraIndex = itemIndex - 1;
      return _buildBookParagraphItem(
        context,
        palette,
        baseStyle,
        itemIndex,
        paraIndex,
        accentColor: sheetColors.accentColor,
        mutedColor: sheetColors.mutedColor,
        hairlineColor: sheetColors.hairlineColor,
        highlightColor: sheetColors.highlightBg,
        activeTextColor: sheetColors.highlightFg,
      );
    }
    final sentenceIndex = itemIndex - 1;
    return _buildFocusSentenceItem(
      context,
      palette,
      baseStyle,
      itemIndex,
      sentenceIndex,
      accentColor: sheetColors.accentColor,
      mutedColor: sheetColors.mutedColor,
      highlightColor: sheetColors.highlightBg,
      activeTextColor: sheetColors.highlightFg,
    );
  }

  Widget _buildPausedResumeOverlay() {
    return Positioned(
      left: 16,
      right: 16,
      bottom: 16,
      child: Align(
        alignment: Alignment.bottomRight,
        child: FocusTraversalOrder(
          order: const NumericFocusOrder(0),
          child: Semantics(
            container: true,
            liveRegion: true,
            label: 'Đã tạm dừng cuộn theo câu đang phát',
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: FloatingActionButton.extended(
                heroTag: 'reader_resume_autoscroll',
                onPressed: () {
                  setState(() => _autoScrollPaused = false);
                  _scheduleScrollToActive();
                },
                icon: const Icon(Icons.my_location_rounded),
                label: const Text('Quay lại câu đang phát'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  _SheetColors _resolveSheetColors(
    OnasPalette palette,
    OnasComponentTokens tokens,
  ) {
    if (!widget.ereaderMode) {
      return (
        titleColor: palette.foreground,
        bodyColor: palette.foreground,
        mutedColor: palette.primary,
        accentColor: palette.accent,
        hairlineColor: palette.border,
        highlightBg: palette.accentSoft,
        highlightFg: palette.foreground,
      );
    }
    if (widget.lightSheet) {
      return (
        titleColor: palette.foreground,
        bodyColor: palette.foreground,
        mutedColor: palette.primary,
        accentColor: palette.secondary,
        hairlineColor: palette.border,
        highlightBg: palette.accentSoft,
        highlightFg: palette.foreground,
      );
    }
    return (
      titleColor: tokens.readerSheetText,
      bodyColor: tokens.readerSheetBody,
      mutedColor: tokens.readerSheetBody,
      accentColor: tokens.readerSheetAccent,
      hairlineColor: tokens.readerSheetHairline,
      highlightBg: tokens.readerSheetHighlightBg,
      highlightFg: tokens.readerSheetHighlightFg,
    );
  }

  TextStyle _readingBaseStyle(BuildContext context, Color bodyColor) {
    final base = Theme.of(context).textTheme.bodyLarge ?? const TextStyle();
    final styled = base.copyWith(
      fontSize: widget.fontSize,
      height: widget.viewMode == ReaderViewMode.bookPage ? 1.7 : 1.55,
      color: bodyColor,
    );
    return OnasFontResolver.prose(widget.fontFamily, base: styled);
  }

  Widget _buildEreaderToolbar(
    BuildContext context,
    Color fgColor,
    Color accentColor,
    Color hairlineColor,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(12) / 12;
              final compactToolbar =
                  constraints.maxWidth < 305 || textScale > 1.3;
              final audioBtn = IconButton(
                key: const Key('ereaderAudioToggleBtn'),
                tooltip: widget.audioVisible
                    ? 'Ẩn trình phát sách nói'
                    : 'Hiện trình phát sách nói',
                onPressed: widget.onToggleAudio,
                color: widget.audioVisible ? accentColor : fgColor,
                icon: Icon(
                  widget.audioVisible
                      ? Icons.mic_rounded
                      : Icons.mic_none_rounded,
                ),
              );
              final contrastBtn = IconButton(
                key: const Key('ereaderContrastToggleBtn'),
                tooltip: widget.lightSheet
                    ? 'Chuyển nền đọc than chì'
                    : 'Chuyển nền đọc sáng',
                onPressed: widget.onToggleContrast,
                color: fgColor,
                icon: const Icon(Icons.contrast_rounded),
              );
              final appearanceBtn = TextButton(
                key: const Key('readerAppearanceButton'),
                onPressed: widget.onOpenAppearance,
                style: TextButton.styleFrom(
                  foregroundColor: fgColor,
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
                child: Semantics(
                  button: true,
                  label: 'Cỡ chữ & kiểu đọc',
                  child: ExcludeSemantics(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Aa ⌄',
                        maxLines: 1,
                        style: OnasFontResolver.ui(
                          widget.fontFamily,
                          base: TextStyle(
                            color: fgColor,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
              final resumeAutoScrollBtn = _autoScrollPaused
                  ? Semantics(
                      liveRegion: true,
                      button: true,
                      label: 'Quay lại câu đang phát',
                      child: compactToolbar
                          ? IconButton(
                              key: const Key('ereaderResumeAutoScrollBtn'),
                              tooltip: 'Quay lại câu đang phát',
                              onPressed: () {
                                setState(() => _autoScrollPaused = false);
                                _scheduleScrollToActive();
                              },
                              color: accentColor,
                              icon: const Icon(Icons.my_location_rounded),
                            )
                          : TextButton.icon(
                              key: const Key('ereaderResumeAutoScrollBtn'),
                              onPressed: () {
                                setState(() => _autoScrollPaused = false);
                                _scheduleScrollToActive();
                              },
                              style: TextButton.styleFrom(
                                foregroundColor: accentColor,
                                minimumSize: const Size(48, 48),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                              ),
                              icon: const Icon(
                                Icons.my_location_rounded,
                                size: 18,
                              ),
                              label: Text(
                                'Quay lại câu đang phát',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: OnasFontResolver.ui(
                                  widget.fontFamily,
                                  base: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                    )
                  : null;
              if (compactToolbar) {
                return Row(
                  children: [
                    if (widget.showTocButton)
                      IconButton(
                        key: const Key('ereaderTocToolbarBtn'),
                        tooltip: 'Mục lục',
                        onPressed: widget.onOpenToc,
                        color: fgColor,
                        icon: const Icon(Icons.list_rounded),
                      ),
                    if (resumeAutoScrollBtn != null) resumeAutoScrollBtn,
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            audioBtn,
                            const SizedBox(width: 8),
                            contrastBtn,
                            const SizedBox(width: 8),
                            Flexible(child: appearanceBtn),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  if (widget.showTocButton)
                    Flexible(
                      fit: FlexFit.loose,
                      child: TextButton(
                        onPressed: widget.onOpenToc,
                        style: TextButton.styleFrom(
                          foregroundColor: fgColor,
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.list_rounded, size: 18),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Mục lục',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: OnasFontResolver.ui(
                                  widget.fontFamily,
                                  base: const TextStyle(fontSize: 13),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (resumeAutoScrollBtn != null && widget.showTocButton)
                    const SizedBox(width: 4),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: resumeAutoScrollBtn ?? const SizedBox.shrink(),
                    ),
                  ),
                  audioBtn,
                  const SizedBox(width: 8),
                  contrastBtn,
                  const SizedBox(width: 8),
                  appearanceBtn,
                ],
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: SizedBox(
            height: 1,
            width: double.infinity,
            child: ColoredBox(color: hairlineColor),
          ),
        ),
      ],
    );
  }

  Widget _buildScrollAwayEreader(
    BuildContext context, {
    required OnasPalette palette,
    required OnasComponentTokens tokens,
    required _SheetColors sheetColors,
    required TextStyle baseStyle,
    required bool isBookMode,
    required int itemCount,
  }) {
    final header = widget.ereaderScrollAwayHeader!;
    final overlay = widget.ereaderAudioOverlay;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final sheetBg = widget.lightSheet ? palette.surface : tokens.readerSheetBg;
    _ensureHeaderMeasured();

    final scrollContent = NotificationListener<UserScrollNotification>(
      key: const PageStorageKey<String>('reader_sentence_list'),
      onNotification: _handleUserScroll,
      child: CustomScrollView(
        key: ValueKey<String>(
          'reader_${widget.chapter.id}_${widget.viewMode.name}',
        ),
        controller: _scrollController,
        slivers: [
          SliverToBoxAdapter(
            child: KeyedSubtree(
              key: const Key('ereaderScrollAwayHeader'),
              child: SizedBox(key: _headerMeasureKey, child: header),
            ),
          ),
          SliverPersistentHeader(
            pinned: true,
            delegate: _EreaderCompactToolbarDelegate(
              extent: _compactToolbarExtent,
              backgroundColor: sheetBg,
              horizontalInset: 16,
              scrollController: _scrollController,
              collapseExtent: _headerExtent,
              sheetRadius: tokens.readerSheetRadius,
              disableAnimations: disableAnimations,
              badgeStrokeColor: sheetColors.hairlineColor,
              child: _buildEreaderToolbar(
                context,
                sheetColors.titleColor,
                sheetColors.accentColor,
                sheetColors.hairlineColor,
              ),
            ),
          ),
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, itemIndex) => Padding(
                padding: EdgeInsets.fromLTRB(
                  36,
                  itemIndex == 0 ? 24 : 0,
                  36,
                  0,
                ),
                child: _buildProseItem(
                  context,
                  palette,
                  baseStyle,
                  sheetColors,
                  isBookMode,
                  itemIndex,
                ),
              ),
              childCount: itemCount,
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
          const SliverFillRemaining(
            hasScrollBody: false,
            child: SizedBox(height: 0),
          ),
        ],
      ),
    );

    final scrollArea = Stack(
      children: [
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _scrollController,
            builder: (context, _) {
              final positions = _scrollController.positions;
              final offset = positions.isEmpty ? 0.0 : positions.first.pixels;
              final collapseExtent = _headerExtent <= 0 ? 1.0 : _headerExtent;
              final t = (offset / collapseExtent).clamp(0.0, 1.0);
              final cardTop = (collapseExtent - offset).clamp(
                0.0,
                collapseExtent,
              );
              final radius = ereaderSheetTopRadiusForCollapse(
                tokens.readerSheetRadius,
                t,
              );
              return Stack(
                children: [
                  Positioned(
                    left: 16,
                    right: 16,
                    top: cardTop,
                    bottom: 0,
                    child: EreaderAnimatedSheetClip(
                      clipKey: const Key('ereaderReaderSheetFrame'),
                      radius: radius,
                      child: ColoredBox(
                        color: sheetBg,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        FocusTraversalOrder(
          order: const NumericFocusOrder(1),
          child: scrollContent,
        ),
      ],
    );

    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: scrollArea),
          if (overlay != null)
            FocusTraversalOrder(
              order: const NumericFocusOrder(0),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ClipRRect(
                  borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(tokens.readerSheetRadius),
                  ),
                  child: ColoredBox(color: sheetBg, child: overlay),
                ),
              ),
            )
          else
            const SizedBox(height: 12),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    final tokens = OnasComponentTokens.of(context);
    final sheetColors = _resolveSheetColors(palette, tokens);
    final isBookMode = widget.viewMode == ReaderViewMode.bookPage;
    final baseStyle = _readingBaseStyle(context, sheetColors.bodyColor);
    final itemCount =
        1 + (isBookMode ? _paragraphs.length : widget.chapter.sentences.length);

    final listContent = FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: Stack(
        children: [
          FocusTraversalOrder(
            order: const NumericFocusOrder(1),
            child: NotificationListener<UserScrollNotification>(
              key: const PageStorageKey<String>('reader_sentence_list'),
              onNotification: _handleUserScroll,
              child: ListView.builder(
                key: ValueKey<String>(
                  'reader_${widget.chapter.id}_${widget.viewMode.name}',
                ),
                controller: _scrollController,
                padding: EdgeInsets.fromLTRB(
                  20,
                  24,
                  20,
                  widget.ereaderAudioOverlay != null ? 24 : 96,
                ),
                itemCount: itemCount,
                itemBuilder: (context, itemIndex) => _buildProseItem(
                  context,
                  palette,
                  baseStyle,
                  sheetColors,
                  isBookMode,
                  itemIndex,
                ),
              ),
            ),
          ),
          if (_autoScrollPaused) const SizedBox.shrink(),
        ],
      ),
    );

    if (widget.ereaderMode) {
      if (widget.ereaderScrollAwayHeader != null) {
        return _buildScrollAwayEreader(
          context,
          palette: palette,
          tokens: tokens,
          sheetColors: sheetColors,
          baseStyle: baseStyle,
          isBookMode: isBookMode,
          itemCount: itemCount,
        );
      }
      return Stack(
        children: [
          Positioned(
            left: -10,
            top: -12,
            child: EreaderHerringboneBadge(
              size: 78,
              strokeColor: sheetColors.hairlineColor,
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildEreaderToolbar(
                context,
                sheetColors.titleColor,
                sheetColors.accentColor,
                sheetColors.hairlineColor,
              ),
              Expanded(child: listContent),
              if (widget.ereaderAudioOverlay != null)
                widget.ereaderAudioOverlay!,
            ],
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        widget.chapter.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: palette.secondary,
                            ),
                      ),
                    ),
                    Text(
                      '${widget.book.title} — ${widget.book.author}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: palette.primary),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('readerAppearanceButton'),
                tooltip: 'Cỡ chữ & kiểu đọc',
                onPressed: widget.onOpenAppearance,
                icon: const Icon(Icons.text_fields_rounded),
              ),
              if (widget.showTocButton) ...[
                const SizedBox(width: 4),
                OutlinedButton.icon(
                  onPressed: widget.onOpenToc,
                  icon: const Icon(Icons.list_rounded),
                  label: const Text('Mục lục'),
                ),
              ],
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(child: listContent),
      ],
    );
  }

  Widget _buildEditorialHeader(
    BuildContext context,
    OnasPalette palette, {
    required Color titleColor,
    required Color mutedColor,
    required Color accentColor,
    required Color hairlineColor,
  }) {
    return Center(
      key: const Key('ereaderEditorialHeader'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  normalizeVietnameseNfc(widget.chapter.title),
                  style: OnasFontResolver.display(
                    widget.fontFamily,
                    base: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: titleColor,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 3,
                    decoration: BoxDecoration(
                      color: accentColor,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Container(height: 1, color: hairlineColor)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBookParagraphItem(
    BuildContext context,
    OnasPalette palette,
    TextStyle baseStyle,
    int itemIndex,
    int paraIndex, {
    required Color accentColor,
    required Color mutedColor,
    required Color hairlineColor,
    required Color highlightColor,
    required Color activeTextColor,
  }) {
    final block = _paragraphs[paraIndex];
    if (_isDuplicateTitleBlock(block)) {
      return SizedBox.shrink(key: _keyForItem(itemIndex));
    }
    final hasActiveSentence =
        widget.activeRangeEnd >= block.startIndex &&
        widget.activeRangeStart <= block.endIndex;
    final isHeading = block.kind == 'heading';
    final isQuote = block.kind == 'quote';
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final TextStyle blockStyle;
    if (isHeading) {
      blockStyle = baseStyle.copyWith(
        fontSize: widget.fontSize + 3,
        fontWeight: FontWeight.w700,
        height: 1.4,
        color: accentColor,
      );
    } else if (isQuote) {
      blockStyle = baseStyle.copyWith(
        fontStyle: FontStyle.italic,
        color: mutedColor,
      );
    } else {
      blockStyle = baseStyle;
    }

    final barColor = hasActiveSentence
        ? accentColor
        : (isQuote ? hairlineColor : Colors.transparent);

    return Center(
      key: _keyForItem(itemIndex),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Padding(
          padding: EdgeInsets.only(
            top: isHeading ? 12 : 0,
            bottom: isHeading ? 10 : 18,
          ),
          child: AnimatedContainer(
            duration: disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 200),
            padding: EdgeInsets.only(
              left: (hasActiveSentence || isQuote) ? 14 : 0,
            ),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: barColor, width: 3)),
            ),
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              header: isHeading,
              selected: hasActiveSentence,
              hint: 'Chạm câu để phát từ câu đó',
              child: _InteractiveParagraph(
                textKey: _keyForParagraphText(paraIndex),
                block: block,
                baseStyle: blockStyle,
                activeRangeStart: widget.activeRangeStart,
                activeRangeEnd: widget.activeRangeEnd,
                highlightColor: highlightColor,
                activeTextColor: activeTextColor,
                onSelectSentence: (sentenceIdx) {
                  if (_autoScrollPaused) {
                    setState(() => _autoScrollPaused = false);
                  }
                  widget.onSelectSentence(sentenceIdx);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFocusSentenceItem(
    BuildContext context,
    OnasPalette palette,
    TextStyle baseStyle,
    int itemIndex,
    int sentenceIndex, {
    required Color accentColor,
    required Color mutedColor,
    required Color highlightColor,
    required Color activeTextColor,
  }) {
    if (_isDuplicateTitleSentence(sentenceIndex)) {
      return SizedBox.shrink(key: _keyForItem(itemIndex));
    }
    final sentence = widget.chapter.sentences[sentenceIndex];
    final isActive =
        sentenceIndex >= widget.activeRangeStart &&
        sentenceIndex <= widget.activeRangeEnd;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return Center(
      key: _keyForItem(itemIndex),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Semantics(
            button: true,
            selected: isActive,
            label: 'Câu ${sentenceIndex + 1}: ${sentence.text}',
            child: InkWell(
              onTap: () {
                if (_autoScrollPaused) {
                  setState(() => _autoScrollPaused = false);
                }
                widget.onSelectSentence(sentenceIndex);
              },
              borderRadius: BorderRadius.circular(10),
              child: ExcludeSemantics(
                child: AnimatedContainer(
                  duration: disableAnimations
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: BoxDecoration(
                    color: isActive ? highlightColor : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: Border(
                      left: BorderSide(
                        color: isActive ? accentColor : Colors.transparent,
                        width: 3,
                      ),
                    ),
                  ),
                  child: Text(
                    sentence.text,
                    style: baseStyle.copyWith(
                      color: isActive ? activeTextColor : mutedColor,
                      fontWeight: isActive ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EreaderCompactToolbarDelegate extends SliverPersistentHeaderDelegate {
  const _EreaderCompactToolbarDelegate({
    required this.extent,
    required this.backgroundColor,
    required this.horizontalInset,
    required this.scrollController,
    required this.collapseExtent,
    required this.sheetRadius,
    required this.disableAnimations,
    required this.badgeStrokeColor,
    required this.child,
  });

  final double extent;
  final Color backgroundColor;
  final double horizontalInset;
  final ScrollController scrollController;
  final double collapseExtent;
  final double sheetRadius;
  final bool disableAnimations;
  final Color badgeStrokeColor;
  final Widget child;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return SizedBox(
      height: extent,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: horizontalInset),
        child: AnimatedBuilder(
          animation: scrollController,
          child: child,
          builder: (context, toolbarChild) {
            final positions = scrollController.positions;
            final offset = positions.isEmpty ? 0.0 : positions.first.pixels;
            final collapse = collapseExtent <= 0 ? 1.0 : collapseExtent;
            final t = (offset / collapse).clamp(0.0, 1.0);
            final radius = ereaderSheetTopRadiusForCollapse(sheetRadius, t);
            final badgeParallax = disableAnimations ? 0.0 : offset * 0.12;
            return EreaderAnimatedSheetClip(
              clipKey: const Key('ereaderCompactToolbarSurface'),
              radius: radius,
              child: ColoredBox(
                color: backgroundColor,
                child: Stack(
                  children: [
                    Positioned(
                      key: const Key('ereaderReaderBadgeParallax'),
                      left: -10,
                      top: -12 + badgeParallax,
                      child: EreaderHerringboneBadge(
                        size: 78,
                        strokeColor: badgeStrokeColor,
                      ),
                    ),
                    Align(alignment: Alignment.topCenter, child: toolbarChild),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _EreaderCompactToolbarDelegate oldDelegate) {
    return oldDelegate.extent != extent ||
        oldDelegate.backgroundColor != backgroundColor ||
        oldDelegate.horizontalInset != horizontalInset ||
        oldDelegate.scrollController != scrollController ||
        oldDelegate.collapseExtent != collapseExtent ||
        oldDelegate.sheetRadius != sheetRadius ||
        oldDelegate.disableAnimations != disableAnimations ||
        oldDelegate.badgeStrokeColor != badgeStrokeColor ||
        oldDelegate.child != child;
  }
}

class _InteractiveParagraph extends StatefulWidget {
  const _InteractiveParagraph({
    required this.textKey,
    required this.block,
    required this.baseStyle,
    required this.activeRangeStart,
    required this.activeRangeEnd,
    required this.highlightColor,
    required this.activeTextColor,
    required this.onSelectSentence,
  });

  final GlobalKey textKey;
  final _ParagraphBlock block;
  final TextStyle baseStyle;
  final int activeRangeStart;
  final int activeRangeEnd;
  final Color highlightColor;
  final Color activeTextColor;
  final ValueChanged<int> onSelectSentence;

  @override
  State<_InteractiveParagraph> createState() => _InteractiveParagraphState();
}

class _InteractiveParagraphState extends State<_InteractiveParagraph> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void initState() {
    super.initState();
    _rebuildRecognizers();
  }

  @override
  void didUpdateWidget(covariant _InteractiveParagraph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.block.sentences.length != widget.block.sentences.length ||
        oldWidget.block.startIndex != widget.block.startIndex) {
      _disposeRecognizers();
      _rebuildRecognizers();
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _rebuildRecognizers() {
    for (var i = 0; i < widget.block.sentences.length; i++) {
      final sentenceIndex = widget.block.startIndex + i;
      final recognizer = TapGestureRecognizer()
        ..onTap = () => widget.onSelectSentence(sentenceIndex);
      _recognizers.add(recognizer);
    }
  }

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    for (var i = 0; i < widget.block.sentences.length; i++) {
      if (i > 0) {
        spans.add(const TextSpan(text: ' '));
      }
      final globalIdx = widget.block.startIndex + i;
      final isActive =
          globalIdx >= widget.activeRangeStart &&
          globalIdx <= widget.activeRangeEnd;
      final sentence = widget.block.sentences[i];

      spans.add(
        TextSpan(
          text: sentence.text,
          recognizer: _recognizers[i],
          style: isActive
              ? widget.baseStyle.copyWith(
                  backgroundColor: widget.highlightColor,
                  color: widget.activeTextColor,
                  fontWeight: FontWeight.w500,
                )
              : widget.baseStyle,
        ),
      );
    }

    return Text.rich(
      TextSpan(children: spans),
      key: widget.textKey,
      style: widget.baseStyle,
    );
  }
}
