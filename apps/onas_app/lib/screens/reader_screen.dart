import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_fonts/google_fonts.dart';

import '../controllers/player_controller.dart';
import '../controllers/prerender_queue_controller.dart';
import '../layout/onas_adaptive_layout.dart';
import '../models/audiobook_models.dart';
import '../theme/onas_theme.dart';
import '../utils/vietnamese_nfc.dart';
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.controller, _themeController]),
      builder: (context, _) {
        final book = widget.controller.activeBook;
        final chapter = widget.controller.activeChapter;
        if (book == null || chapter == null) {
          return const Center(
            child: Text('Chọn một cuốn sách từ Thư viện để đọc.'),
          );
        }

        final tocPane = _ChapterTocList(
          book: book,
          activeIndex: widget.controller.chapterIndex,
          preRenderQueueController: widget.preRenderQueueController,
          onSelect: widget.controller.selectChapter,
        );

        final readerPane = _SentenceReaderPane(
          book: book,
          chapter: chapter,
          chapterNumber: widget.controller.chapterIndex + 1,
          activeRangeStart: widget.controller.activeRangeStart,
          activeRangeEnd: widget.controller.activeRangeEnd,
          isPlaying: widget.controller.isPlaying,
          showTocButton: !widget.spec.hasVerticalSplit,
          viewMode: _themeController.readerViewMode,
          fontFamily: _themeController.readerFontFamily,
          fontSize: _themeController.readerFontSize,
          onOpenToc: () => _openTocSheet(context, book),
          onOpenAppearance: () => _openAppearanceSheet(context),
          onSelectSentence: widget.controller.selectSentence,
        );

        return OnasTwoPane(
          spec: widget.spec,
          startPane: tocPane,
          endPane: readerPane,
        );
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
  });

  final Audiobook book;
  final int activeIndex;
  final ValueChanged<int> onSelect;
  final PreRenderQueueController? preRenderQueueController;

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
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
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
              title: Text(
                'Tất cả chương còn lại (${remaining.length} chương)',
              ),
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
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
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
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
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
        Expanded(
          child: queue != null
              ? ListenableBuilder(
                  listenable: queue,
                  builder: (context, _) => _buildChapterListView(palette, queue),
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
    return ListView.builder(
      key: const PageStorageKey<String>('reader_toc_list'),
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
                style: OnasTheme.tabular(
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
                  style: Theme.of(
                    context,
                  ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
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
              SegmentedButton<ReaderFontFamily>(
                key: const Key('readerFontFamilyToggle'),
                segments: const [
                  ButtonSegment(
                    value: ReaderFontFamily.serif,
                    label: Text('Serif (Sách giấy)'),
                  ),
                  ButtonSegment(
                    value: ReaderFontFamily.sans,
                    label: Text('Sans (Hiện đại)'),
                  ),
                ],
                selected: {themeController.readerFontFamily},
                onSelectionChanged: (families) {
                  if (families.isNotEmpty) {
                    themeController.setReaderFontFamily(families.first);
                  }
                },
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

  @override
  State<_SentenceReaderPane> createState() => _SentenceReaderPaneState();
}

class _SentenceReaderPaneState extends State<_SentenceReaderPane> {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _itemKeys = {};
  final Map<int, GlobalKey> _paragraphTextKeys = {};
  late List<_ParagraphBlock> _paragraphs;

  bool _autoScrollPaused = false;
  bool _programmaticScrolling = false;
  int _scrollToken = 0;

  @override
  void initState() {
    super.initState();
    _paragraphs = _groupParagraphs(widget.chapter.sentences);
    if (widget.activeRangeStart > 0 || widget.isPlaying) {
      _scheduleScrollToActive(immediate: true);
    }
  }

  @override
  void didUpdateWidget(covariant _SentenceReaderPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    final chapterChanged = widget.chapter.id != oldWidget.chapter.id;
    if (chapterChanged ||
        widget.chapter.sentences.length != oldWidget.chapter.sentences.length) {
      _paragraphs = _groupParagraphs(widget.chapter.sentences);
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
    final desiredTopInViewport = _scrollController.position.viewportDimension * 0.28;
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

  TextStyle _readingBaseStyle(BuildContext context, OnasPalette palette) {
    final base = Theme.of(context).textTheme.bodyLarge ?? const TextStyle();
    final styled = base.copyWith(
      fontSize: widget.fontSize,
      height: widget.viewMode == ReaderViewMode.bookPage ? 1.7 : 1.55,
      color: palette.foreground,
    );
    return widget.fontFamily == ReaderFontFamily.serif
        ? GoogleFonts.lora(textStyle: styled)
        : GoogleFonts.inter(textStyle: styled);
  }

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    final isBookMode = widget.viewMode == ReaderViewMode.bookPage;
    final baseStyle = _readingBaseStyle(context, palette);
    final itemCount =
        1 + (isBookMode ? _paragraphs.length : widget.chapter.sentences.length);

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
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: palette.secondary,
                        ),
                      ),
                    ),
                    Text(
                      '${widget.book.title} — ${widget.book.author}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: palette.primary),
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
        Expanded(
          child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: Stack(
              children: [
                FocusTraversalOrder(
                  order: const NumericFocusOrder(1),
                  child: NotificationListener<UserScrollNotification>(
                    key: const PageStorageKey<String>('reader_sentence_list'),
                    onNotification: (notification) {
                      if (!_programmaticScrolling &&
                          notification.direction != ScrollDirection.idle &&
                          !_autoScrollPaused) {
                        setState(() => _autoScrollPaused = true);
                      }
                      return false;
                    },
                    child: ListView.builder(
                      key: ValueKey<String>(
                        'reader_${widget.chapter.id}_${widget.viewMode.name}',
                      ),
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 96),
                      itemCount: itemCount,
                      itemBuilder: (context, itemIndex) {
                        if (itemIndex == 0) {
                          return _buildEditorialHeader(context, palette);
                        }
                        if (isBookMode) {
                          final paraIndex = itemIndex - 1;
                          return _buildBookParagraphItem(
                            context,
                            palette,
                            baseStyle,
                            itemIndex,
                            paraIndex,
                          );
                        }
                        final sentenceIndex = itemIndex - 1;
                        return _buildFocusSentenceItem(
                          context,
                          palette,
                          baseStyle,
                          itemIndex,
                          sentenceIndex,
                        );
                      },
                    ),
                  ),
                ),
                if (_autoScrollPaused)
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 16,
                    child: Align(
                      alignment: Alignment.bottomRight,
                      child: FocusTraversalOrder(
                        order: const NumericFocusOrder(0),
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
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEditorialHeader(BuildContext context, OnasPalette palette) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'CHƯƠNG ${widget.chapterNumber} • ${widget.book.title.toUpperCase()}',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: palette.primary,
                  letterSpacing: 1.1,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                normalizeVietnameseNfc(widget.chapter.title),
                style:
                    (widget.fontFamily == ReaderFontFamily.serif
                            ? GoogleFonts.lora
                            : GoogleFonts.inter)(
                      textStyle: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: palette.foreground,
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
                      color: palette.accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(height: 1, color: palette.border),
                  ),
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
    int paraIndex,
  ) {
    final block = _paragraphs[paraIndex];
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
        color: palette.secondary,
      );
    } else if (isQuote) {
      blockStyle = baseStyle.copyWith(
        fontStyle: FontStyle.italic,
        color: palette.primary,
      );
    } else {
      blockStyle = baseStyle;
    }

    final barColor = hasActiveSentence
        ? palette.accent
        : (isQuote ? palette.border : Colors.transparent);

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
              border: Border(
                left: BorderSide(color: barColor, width: 3),
              ),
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
                highlightColor: palette.accentSoft,
                activeTextColor: palette.foreground,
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
    int sentenceIndex,
  ) {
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
                    color: isActive ? palette.accentSoft : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: Border(
                      left: BorderSide(
                        color: isActive ? palette.accent : Colors.transparent,
                        width: 3,
                      ),
                    ),
                  ),
                  child: Text(
                    sentence.text,
                    style: baseStyle.copyWith(
                      color: isActive ? palette.foreground : palette.primary,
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
