import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../controllers/player_controller.dart';
import '../layout/onas_adaptive_layout.dart';
import '../models/audiobook_models.dart';
import '../theme/onas_theme.dart';

/// Reader workspace with chapter Table of Contents and sentence-level
/// synced playback highlighting.
class ReaderScreen extends StatelessWidget {
  const ReaderScreen({super.key, required this.controller, required this.spec});

  final PlayerController controller;
  final OnasAdaptiveSpec spec;

  void _openTocSheet(BuildContext context, Audiobook book) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: _ChapterTocList(
          book: book,
          activeIndex: controller.chapterIndex,
          onSelect: (index) {
            controller.selectChapter(index);
            Navigator.of(ctx).pop();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final book = controller.activeBook;
        final chapter = controller.activeChapter;
        if (book == null || chapter == null) {
          return const Center(
            child: Text('Chọn một cuốn sách từ Thư viện để đọc.'),
          );
        }

        final tocPane = _ChapterTocList(
          book: book,
          activeIndex: controller.chapterIndex,
          onSelect: controller.selectChapter,
        );

        final readerPane = _SentenceReaderPane(
          book: book,
          chapter: chapter,
          activeRangeStart: controller.activeRangeStart,
          activeRangeEnd: controller.activeRangeEnd,
          isPlaying: controller.isPlaying,
          showTocButton: !spec.hasVerticalSplit,
          onOpenToc: () => _openTocSheet(context, book),
          onSelectSentence: controller.selectSentence,
        );

        return OnasTwoPane(spec: spec, startPane: tocPane, endPane: readerPane);
      },
    );
  }
}

class _ChapterTocList extends StatelessWidget {
  const _ChapterTocList({
    required this.book,
    required this.activeIndex,
    required this.onSelect,
  });

  final Audiobook book;
  final int activeIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Semantics(
            header: true,
            child: Text(
              'Mục lục • ${book.title}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            key: const PageStorageKey<String>('reader_toc_list'),
            itemCount: book.chapters.length,
            itemBuilder: (context, index) {
              final ch = book.chapters[index];
              final selected = index == activeIndex;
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
                trailing: Text(
                  PlayerController.formatDuration(ch.totalDurationSeconds),
                  style: OnasTheme.tabular(
                    Theme.of(context).textTheme.labelSmall ??
                        const TextStyle(fontSize: 11),
                  ).copyWith(
                    color: selected ? palette.foreground : palette.primary,
                  ),
                ),
                onTap: () => onSelect(index),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SentenceReaderPane extends StatefulWidget {
  const _SentenceReaderPane({
    required this.book,
    required this.chapter,
    required this.activeRangeStart,
    required this.activeRangeEnd,
    required this.isPlaying,
    required this.showTocButton,
    required this.onOpenToc,
    required this.onSelectSentence,
  });

  final Audiobook book;
  final Chapter chapter;
  final int activeRangeStart;
  final int activeRangeEnd;
  final bool isPlaying;
  final bool showTocButton;
  final VoidCallback onOpenToc;
  final ValueChanged<int> onSelectSentence;

  @override
  State<_SentenceReaderPane> createState() => _SentenceReaderPaneState();
}

class _SentenceReaderPaneState extends State<_SentenceReaderPane> {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _sentenceKeys = {};
  bool _autoScrollPaused = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _SentenceReaderPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.chapter.id != oldWidget.chapter.id) {
      _autoScrollPaused = false;
      _sentenceKeys.clear();
      return;
    }
    if (widget.activeRangeStart != oldWidget.activeRangeStart &&
        !_autoScrollPaused &&
        widget.isPlaying) {
      _scheduleScrollToActive();
    }
  }

  GlobalKey _keyForIndex(int index) =>
      _sentenceKeys.putIfAbsent(index, GlobalKey.new);

  void _scheduleScrollToActive() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _sentenceKeys[widget.activeRangeStart]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          alignment: 0.25,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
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
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: palette.secondary,
                        ),
                      ),
                    ),
                    Text(
                      '${widget.book.title} — ${widget.book.author}',
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: palette.primary),
                    ),
                  ],
                ),
              ),
              if (widget.showTocButton) ...[
                const SizedBox(width: 8),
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
                    onNotification: (notification) {
                      if (notification.direction != ScrollDirection.idle &&
                          !_autoScrollPaused) {
                        setState(() => _autoScrollPaused = true);
                      }
                      return false;
                    },
                    child: ListView.separated(
                      key: const PageStorageKey<String>('reader_sentence_list'),
                      controller: _scrollController,
                      padding: const EdgeInsets.all(16),
                      itemCount: widget.chapter.sentences.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final sentence = widget.chapter.sentences[index];
                        final isActive =
                            index >= widget.activeRangeStart &&
                            index <= widget.activeRangeEnd;
                        return Semantics(
                          key: _keyForIndex(index),
                          button: true,
                          selected: isActive,
                          label: 'Câu ${index + 1}: ${sentence.text}',
                          child: InkWell(
                            onTap: () {
                              if (_autoScrollPaused) {
                                setState(() => _autoScrollPaused = false);
                              }
                              widget.onSelectSentence(index);
                            },
                            borderRadius: BorderRadius.circular(10),
                            child: ExcludeSemantics(
                              child: Container(
                                constraints: const BoxConstraints(minHeight: 48),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: isActive
                                      ? palette.accentSoft
                                      : palette.surface,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: isActive
                                        ? palette.accent
                                        : palette.border,
                                    width: isActive ? 2 : 1,
                                  ),
                                ),
                                child: Text(
                                  sentence.text,
                                  style: Theme.of(
                                    context,
                                  ).textTheme.bodyLarge?.copyWith(height: 1.55),
                                ),
                              ),
                            ),
                          ),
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
}
