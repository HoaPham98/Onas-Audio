import 'dart:async';

import 'package:flutter/material.dart';

import '../controllers/prerender_queue_controller.dart';
import '../theme/onas_theme.dart';

/// Live progress and pause/resume/cancel controls for [PreRenderQueueController].
class PreRenderQueueCard extends StatelessWidget {
  const PreRenderQueueCard({
    super.key,
    required this.queue,
    required this.palette,
  });

  final PreRenderQueueController queue;
  final OnasPalette palette;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: queue,
      builder: (context, _) {
        if (!queue.isActive && queue.errorMessage == null) {
          return const SizedBox.shrink();
        }
        final pct = (queue.overallProgress * 100).round();
        final reduceMotion = MediaQuery.disableAnimationsOf(context);
        final subtitle = queue.errorMessage != null
            ? queue.errorMessage!
            : 'Chương ${queue.completedChapters + (queue.isRunning ? 1 : 0)}/${queue.totalChapters}'
                  '${queue.currentChapterTitle != null ? ' · ${queue.currentChapterTitle}' : ''}'
                  '${queue.currentUttTotal > 0 ? ' · Câu ${queue.currentUttDone}/${queue.currentUttTotal}' : ''}';

        return Card(
          key: const Key('preRenderQueueCard'),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    queue.isPaused
                        ? 'Đã tạm dừng chuẩn bị offline: ${queue.bookTitle}'
                        : 'Đang chuẩn bị offline: ${queue.bookTitle}',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Semantics(
                  container: true,
                  liveRegion: queue.errorMessage != null,
                  child: Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: queue.errorMessage != null
                          ? palette.errorText
                          : palette.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: LinearProgressIndicator(
                        key: const Key('preRenderQueueProgressBar'),
                        semanticsLabel: 'Tiến độ chuẩn bị chương offline',
                        value: reduceMotion
                            ? queue.overallProgress
                            : queue.overallProgress,
                        minHeight: 4,
                        color: palette.accent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '$pct%',
                      style: OnasTheme.tabular(
                        Theme.of(context).textTheme.labelMedium ??
                            const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (queue.isRunning)
                      OutlinedButton.icon(
                        key: const Key('preRenderPauseBtn'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: queue.pause,
                        icon: const Icon(Icons.pause_rounded),
                        label: const Text('Tạm dừng'),
                      ),
                    if (queue.isPaused)
                      FilledButton.icon(
                        key: const Key('preRenderResumeBtn'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: () => unawaited(queue.resume()),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Tiếp tục'),
                      ),
                    TextButton.icon(
                      key: const Key('preRenderCancelBtn'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        foregroundColor: palette.errorText,
                      ),
                      onPressed: queue.cancel,
                      icon: const Icon(Icons.close_rounded),
                      label: const Text('Hủy'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
