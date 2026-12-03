import 'package:flutter/material.dart';

import '../controllers/player_controller.dart';
import '../layout/onas_adaptive_layout.dart';
import '../theme/onas_theme.dart';

/// Persistent Mini-Player dock displayed above bottom nav (Compact) or at the
/// bottom of the workspace (Medium/Expanded).
class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({
    super.key,
    required this.controller,
    required this.onExpand,
  });

  final PlayerController controller;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final book = controller.activeBook;
        if (book == null) return const SizedBox.shrink();

        final palette = OnasThemeExtension.of(context);
        final chapter = controller.activeChapter;
        final pos = PlayerController.formatDuration(
          controller.positionInChapterSeconds,
        );
        final dur = PlayerController.formatDuration(
          controller.chapterDurationSeconds,
        );

        return Material(
          color: palette.surface,
          child: Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: palette.border)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    button: true,
                    excludeSemantics: true,
                    label: 'Mở trình phát đầy đủ cho ${book.title}',
                    child: InkWell(
                      onTap: onExpand,
                      borderRadius: BorderRadius.circular(10),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: book.coverColor,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              alignment: Alignment.center,
                              child: const Icon(
                                Icons.menu_book_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    book.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  Text(
                                    chapter?.title ?? book.author,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(color: palette.primary),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '$pos / $dur',
                              style: OnasTheme.tabular(
                                Theme.of(context).textTheme.labelSmall ??
                                    const TextStyle(fontSize: 11),
                              ).copyWith(color: palette.primary),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: controller.togglePlayPause,
                  tooltip: controller.isPlaying ? 'Tạm dừng' : 'Phát',
                  icon: Icon(
                    controller.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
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

/// Full Player sheet/page supporting portrait, short-landscape (`height < 500`),
/// and half-opened foldable tabletop posture.
class FullPlayerView extends StatelessWidget {
  const FullPlayerView({super.key, required this.controller});

  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    final displayFeatures = MediaQuery.displayFeaturesOf(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Đang phát'),
        leading: IconButton(
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
          tooltip: 'Đóng trình phát',
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final book = controller.activeBook;
            if (book == null) {
              return const Center(child: Text('Chưa chọn sách để phát.'));
            }

            return LayoutBuilder(
              builder: (context, constraints) {
                final spec = OnasAdaptiveSpec.resolve(
                  constraints: constraints,
                  displayFeatures: displayFeatures,
                );

                final contextPane = _PlayerContextPane(
                  controller: controller,
                  palette: palette,
                  compactArtwork: spec.isShortLandscape || spec.isTabletop,
                );
                final controlsPane = _PlayerControlsPane(
                  controller: controller,
                  palette: palette,
                );

                if (spec.isTabletop) {
                  final hinge = spec.horizontalHalfOpenedHinge!;
                  final topHeight = hinge.bounds.top.clamp(
                    0.0,
                    spec.height * 0.6,
                  );
                  final gap = hinge.bounds.height.clamp(0.0, 48.0);
                  return Column(
                    children: [
                      SizedBox(
                        height: topHeight,
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: contextPane,
                        ),
                      ),
                      SizedBox(height: gap),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: controlsPane,
                        ),
                      ),
                    ],
                  );
                }

                if (spec.isShortLandscape) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: contextPane,
                        ),
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: controlsPane,
                        ),
                      ),
                    ],
                  );
                }

                return SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          contextPane,
                          const SizedBox(height: 20),
                          controlsPane,
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _PlayerContextPane extends StatelessWidget {
  const _PlayerContextPane({
    required this.controller,
    required this.palette,
    required this.compactArtwork,
  });

  final PlayerController controller;
  final OnasPalette palette;
  final bool compactArtwork;

  @override
  Widget build(BuildContext context) {
    final book = controller.activeBook!;
    final chapter = controller.activeChapter;
    final sentence = controller.activeSentence;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: compactArtwork ? 96 : 152,
          height: compactArtwork ? 96 : 152,
          decoration: BoxDecoration(
            color: book.coverColor,
            borderRadius: BorderRadius.circular(18),
          ),
          alignment: Alignment.center,
          child: Icon(
            Icons.auto_stories_rounded,
            size: compactArtwork ? 44 : 64,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          book.title,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          '${book.author} • ${chapter?.title ?? ''}',
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: palette.secondary),
        ),
        if (sentence != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: palette.accentSoft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.border),
            ),
            child: Text(
              sentence.text,
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ],
    );
  }
}

class _PlayerControlsPane extends StatelessWidget {
  const _PlayerControlsPane({required this.controller, required this.palette});

  final PlayerController controller;
  final OnasPalette palette;

  @override
  Widget build(BuildContext context) {
    final maxSec = controller.chapterDurationSeconds.clamp(1, 360000);
    final posSec = controller.positionInChapterSeconds.clamp(0, maxSec);
    final timeStyle = OnasTheme.tabular(
      Theme.of(context).textTheme.labelMedium ?? const TextStyle(fontSize: 12),
    ).copyWith(color: palette.primary);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: 'Tiến độ phát chương',
          child: Slider(
            value: posSec.toDouble(),
            max: maxSec.toDouble(),
            activeColor: palette.accent,
            semanticFormatterCallback: (v) =>
                PlayerController.formatDuration(v.round()),
            onChanged: (v) => controller.seekBySeconds(v.round() - posSec),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(PlayerController.formatDuration(posSec), style: timeStyle),
            Text(PlayerController.formatDuration(maxSec), style: timeStyle),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton.outlined(
              onPressed: () => controller.seekBySeconds(-15),
              tooltip: 'Tua lùi 15 giây',
              icon: const Icon(Icons.fast_rewind_rounded),
            ),
            const SizedBox(width: 12),
            Semantics(
              button: true,
              excludeSemantics: true,
              label: controller.isPlaying ? 'Tạm dừng' : 'Phát sách nói',
              child: SizedBox(
                width: 64,
                height: 64,
                child: FilledButton(
                  onPressed: controller.togglePlayPause,
                  style: FilledButton.styleFrom(shape: const CircleBorder()),
                  child: Icon(
                    controller.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: 32,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            IconButton.outlined(
              onPressed: () => controller.seekBySeconds(15),
              tooltip: 'Tua tới 15 giây',
              icon: const Icon(Icons.fast_forward_rounded),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            Semantics(
              label: 'Tốc độ phát',
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                child: DropdownButton<double>(
                  value: controller.speed,
                  onChanged: (v) {
                    if (v != null) controller.setSpeed(v);
                  },
                  items: kOnasPlaybackSpeeds
                      .map(
                        (s) => DropdownMenuItem(
                          value: s,
                          child: Text(
                            '${s}x',
                            style: OnasTheme.tabular(
                              const TextStyle(fontSize: 14),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
            Semantics(
              label: 'Chọn giọng đọc',
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: 48,
                  minWidth: 48,
                  maxWidth: 240,
                ),
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: controller.selectedVoice,
                  onChanged: (v) {
                    if (v != null) controller.setVoice(v);
                  },
                  items: kOnasVoicePresets
                      .map(
                        (voice) => DropdownMenuItem(
                          value: voice,
                          child: Text(voice, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
            Semantics(
              label: 'Hẹn giờ tắt',
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                child: DropdownButton<int?>(
                  value: controller.sleepTimerMinutes,
                  hint: const Text('Hẹn giờ tắt'),
                  onChanged: controller.setSleepTimer,
                  items: const [
                    DropdownMenuItem<int?>(
                      value: null,
                      child: Text('Không hẹn'),
                    ),
                    DropdownMenuItem<int?>(value: 15, child: Text('15 phút')),
                    DropdownMenuItem<int?>(value: 30, child: Text('30 phút')),
                    DropdownMenuItem<int?>(value: 60, child: Text('60 phút')),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
