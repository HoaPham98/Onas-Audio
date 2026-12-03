import 'package:flutter/material.dart';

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
          activeSentenceIndex: controller.sentenceIndex,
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

class _SentenceReaderPane extends StatelessWidget {
  const _SentenceReaderPane({
    required this.book,
    required this.chapter,
    required this.activeSentenceIndex,
    required this.showTocButton,
    required this.onOpenToc,
    required this.onSelectSentence,
  });

  final Audiobook book;
  final Chapter chapter;
  final int activeSentenceIndex;
  final bool showTocButton;
  final VoidCallback onOpenToc;
  final ValueChanged<int> onSelectSentence;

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
                        chapter.title,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: palette.secondary,
                        ),
                      ),
                    ),
                    Text(
                      '${book.title} — ${book.author}',
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: palette.primary),
                    ),
                  ],
                ),
              ),
              if (showTocButton) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: onOpenToc,
                  icon: const Icon(Icons.list_rounded),
                  label: const Text('Mục lục'),
                ),
              ],
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.separated(
            key: const PageStorageKey<String>('reader_sentence_list'),
            padding: const EdgeInsets.all(16),
            itemCount: chapter.sentences.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final sentence = chapter.sentences[index];
              final isActive = index == activeSentenceIndex;
              return Semantics(
                button: true,
                selected: isActive,
                excludeSemantics: true,
                label: 'Câu ${index + 1}: ${sentence.text}',
                child: InkWell(
                  onTap: () => onSelectSentence(index),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: isActive ? palette.accentSoft : palette.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isActive ? palette.accent : palette.border,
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
              );
            },
          ),
        ),
      ],
    );
  }
}
