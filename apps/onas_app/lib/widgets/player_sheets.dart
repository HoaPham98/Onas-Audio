import 'dart:io';

import 'package:flutter/material.dart';

import '../controllers/player_controller.dart';
import '../layout/onas_adaptive_layout.dart';
import '../models/audiobook_models.dart';
import '../services/engine_telemetry_tracker.dart';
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
        final maxSec = controller.chapterDurationSeconds.clamp(1, 360000);
        final posSec = controller.positionInChapterSeconds.clamp(0, maxSec);
        final bufSec = controller.bufferedSecondsInChapter.clamp(0, maxSec);
        final posRatio = (posSec / maxSec).clamp(0.0, 1.0);
        final bufRatio = (bufSec / maxSec).clamp(0.0, 1.0);
        final pos = PlayerController.formatDuration(posSec);
        final dur = PlayerController.formatDuration(
          controller.chapterDurationSeconds,
        );
        final isBusy =
            controller.isInitializingEngine || controller.isBuffering;
        final reduceMotion = MediaQuery.disableAnimationsOf(context);

        return Material(
          color: palette.surface,
          child: Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: palette.border)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: SizedBox(
                    height: 3,
                    width: double.infinity,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(color: palette.border.withValues(alpha: 0.4)),
                        FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: bufRatio,
                          child: ColoredBox(
                            color: palette.accent.withValues(alpha: 0.28),
                          ),
                        ),
                        FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: posRatio,
                          child: ColoredBox(color: palette.accent),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          button: true,
                          label: 'Mở trình phát đầy đủ cho ${book.title}',
                          child: InkWell(
                            onTap: onExpand,
                            borderRadius: BorderRadius.circular(10),
                            child: ExcludeSemantics(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 48),
                                child: Row(
                                  children: [
                                    _BookCoverArt(
                                      book: book,
                                      size: 40,
                                      radius: 8,
                                      iconSize: 20,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            book.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                          Text(
                                            chapter?.title ?? book.author,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                  color: palette.primary,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '$pos / $dur',
                                      style: OnasTheme.tabular(
                                        Theme.of(context)
                                                .textTheme
                                                .labelSmall ??
                                            const TextStyle(fontSize: 11),
                                      ).copyWith(color: palette.primary),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        child: IconButton(
                          onPressed: () => controller.seekBySeconds(-15),
                          tooltip: 'Tua lùi 15 giây',
                          icon: const _SkipBadgeIcon(
                            seconds: 15,
                            forward: false,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Stack(
                        alignment: Alignment.center,
                        children: [
                          if (isBusy)
                            ExcludeSemantics(
                              key: const ValueKey<String>('miniPlayerBusySpinner'),
                              child: IgnorePointer(
                                child: SizedBox(
                                  width: 46,
                                  height: 46,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    value: reduceMotion ? 0.65 : null,
                                    color: palette.accent,
                                  ),
                                ),
                              ),
                            ),
                          ConstrainedBox(
                            key: const ValueKey<String>(
                              'miniPlayerPlayPauseSlot',
                            ),
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            child: IconButton.filled(
                              onPressed: controller.togglePlayPause,
                              tooltip: controller.isPlaying
                                  ? 'Tạm dừng'
                                  : 'Phát',
                              icon: Icon(
                                controller.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                              ),
                            ),
                          ),
                        ],
                      ),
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
        title: Semantics(header: true, child: const Text('Đang phát')),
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
        _BookCoverArt(
          book: book,
          size: compactArtwork ? 96 : 152,
          radius: 18,
          iconSize: compactArtwork ? 44 : 64,
        ),
        const SizedBox(height: 14),
        Semantics(
          header: true,
          child: Text(
            book.title,
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${book.author} • ${chapter?.title ?? ''}',
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: palette.secondary),
        ),
        if (controller.isChapterPinned ||
            controller.isInitializingEngine ||
            controller.isBuffering ||
            controller.isPrerenderingChapter) ...[
          const SizedBox(height: 8),
          Semantics(
            container: true,
            liveRegion: true,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: palette.accentSoft,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: palette.border),
              ),
              child: Text(
                controller.isPrerenderingChapter
                    ? 'Đang tạo âm thanh: ${controller.prerenderDoneCount}/${controller.prerenderTotalCount} câu (${((controller.prerenderDoneCount / controller.prerenderTotalCount) * 100).round()}%)...'
                    : controller.isInitializingEngine
                    ? 'Đang khởi tạo giọng đọc offline...'
                    : controller.isBuffering
                    ? 'Đang chuẩn bị âm thanh...'
                    : 'Đã ghim chương offline',
                style: Theme.of(
                  context,
                ).textTheme.labelSmall?.copyWith(color: palette.secondary),
              ),
            ),
          ),
          if (controller.isPrerenderingChapter) ...[
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: SizedBox(
                width: double.infinity,
                child: LinearProgressIndicator(
                  key: const Key('fullPlayerPrerenderProgress'),
                  semanticsLabel: 'Tiến độ tạo âm thanh chương',
                  value:
                      controller.prerenderDoneCount /
                      controller.prerenderTotalCount,
                  minHeight: 3,
                  color: palette.accent,
                ),
              ),
            ),
          ],
        ],
        if (controller.shouldShowSlowDeviceBanner) ...[
          const SizedBox(height: 8),
          Container(
            key: const Key('fullPlayerSlowDeviceBanner'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: palette.accentSoft,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.border),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.center,
              children: [
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Text(
                    'Máy đang xử lý chậm (${controller.telemetryTracker?.avgRtf?.toStringAsFixed(2) ?? '1.3+'}x). Đã tự chuyển sang tạo trước chương.',
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: palette.secondary),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () => controller.telemetryTracker?.setPolicy(
                    PlaybackSynthesisPolicy.alwaysStream,
                  ),
                  child: const Text('Đổi sang phát thử'),
                ),
              ],
            ),
          ),
        ],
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

class _PlayerControlsPane extends StatefulWidget {
  const _PlayerControlsPane({required this.controller, required this.palette});

  final PlayerController controller;
  final OnasPalette palette;

  @override
  State<_PlayerControlsPane> createState() => _PlayerControlsPaneState();
}

class _PlayerControlsPaneState extends State<_PlayerControlsPane> {
  double? _dragSeconds;

  String _sleepLabel(PlayerController c) {
    final rem = c.sleepRemainingSeconds;
    if (rem != null) return PlayerController.formatDuration(rem);
    if (c.sleepTimerMinutes == kSleepTimerEndOfChapter) return 'Hết chương';
    if (c.sleepTimerMinutes != null) return '${c.sleepTimerMinutes}p';
    return 'Hẹn giờ';
  }

  void _showSpeedSheet(BuildContext context, PlayerController controller) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListenableBuilder(
          listenable: controller,
          builder: (ctx, _) => Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Tốc độ phát • ${controller.speed.toStringAsFixed(2)}x',
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Semantics(
                  label: 'Tốc độ phát',
                  child: Slider(
                    value: controller.speed,
                    min: 0.8,
                    max: 2.0,
                    divisions: 24,
                    label: '${controller.speed.toStringAsFixed(2)}x',
                    semanticFormatterCallback: (v) =>
                        '${v.toStringAsFixed(2)}x',
                    onChanged: controller.setSpeed,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: kOnasPlaybackSpeeds
                      .map(
                        (s) => ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          child: ChoiceChip(
                            materialTapTargetSize: MaterialTapTargetSize.padded,
                            label: Text('${s}x'),
                            selected: (controller.speed - s).abs() < 0.01,
                            onSelected: (_) => controller.setSpeed(s),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showSleepTimerSheet(BuildContext context, PlayerController controller) {
    final options = <(int?, String)>[
      (null, 'Không hẹn'),
      (15, '15 phút'),
      (30, '30 phút'),
      (60, '60 phút'),
      (kSleepTimerEndOfChapter, 'Hết chương hiện tại'),
    ];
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
                  'Hẹn giờ tắt',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            for (final (value, label) in options)
              ListTile(
                minTileHeight: 48,
                leading: Icon(
                  controller.sleepTimerMinutes == value
                      ? Icons.check_circle_rounded
                      : Icons.timer_outlined,
                ),
                title: Text(label),
                selected: controller.sleepTimerMinutes == value,
                onTap: () {
                  controller.setSleepTimer(value);
                  Navigator.of(ctx).pop();
                },
              ),
          ],
        ),
      ),
    );
  }

  void _showVoiceSheet(BuildContext context, PlayerController controller) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListenableBuilder(
          listenable: controller,
          builder: (ctx, _) {
            final voices = controller.availableVoices;
            final activeId = controller.activeVoiceSelectionId;
            return ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Semantics(
                    header: true,
                    child: Text(
                      controller.isRemoteMode
                          ? 'Giọng đọc (Online API)'
                          : 'Giọng đọc (Offline)',
                      style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                if (voices.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Chưa có danh sách giọng đọc. Hãy vào tab Cài đặt để tải danh sách giọng từ endpoint.',
                    ),
                  )
                else
                  for (final v in voices)
                    ListTile(
                      minTileHeight: 48,
                      leading: Icon(
                        activeId == v.id
                            ? Icons.check_circle_rounded
                            : Icons.record_voice_over_outlined,
                      ),
                      title: Text(v.title),
                      subtitle: v.subtitle != null ? Text(v.subtitle!) : null,
                      selected: activeId == v.id,
                      onTap: () {
                        controller.selectVoiceOption(v.id);
                        Navigator.of(ctx).pop();
                      },
                    ),
              ],
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final palette = widget.palette;
    final maxSec = controller.chapterDurationSeconds.clamp(1, 360000);
    final posSec = (_dragSeconds?.round() ?? controller.positionInChapterSeconds)
        .clamp(0, maxSec);
    final bufferedSec = controller.bufferedSecondsInChapter
        .clamp(posSec, maxSec)
        .toDouble();
    final timeStyle = OnasTheme.tabular(
      Theme.of(context).textTheme.labelMedium ?? const TextStyle(fontSize: 12),
    ).copyWith(color: palette.primary);
    final isBusy = controller.isInitializingEngine || controller.isBuffering;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (controller.playbackError != null) ...[
          Material(
            color: colorScheme.errorContainer,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      Icons.error_outline_rounded,
                      color: colorScheme.onErrorContainer,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Semantics(
                      container: true,
                      liveRegion: true,
                      child: Text(
                        controller.playbackError!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: TextButton.icon(
                      onPressed: controller.retryPlayback,
                      style: TextButton.styleFrom(
                        foregroundColor: colorScheme.onErrorContainer,
                      ),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Thử lại'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        Semantics(
          label: 'Tiến độ phát chương',
          child: Slider(
            value: posSec.toDouble(),
            secondaryTrackValue: bufferedSec,
            max: maxSec.toDouble(),
            activeColor: palette.accent,
            secondaryActiveColor: palette.accent.withValues(alpha: 0.32),
            semanticFormatterCallback: (v) =>
                PlayerController.formatDuration(v.round()),
            onChanged: (v) => setState(() => _dragSeconds = v),
            onChangeEnd: (v) {
              setState(() => _dragSeconds = null);
              controller.seekBySeconds(
                v.round() - controller.positionInChapterSeconds,
              );
            },
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              PlayerController.formatDuration(posSec),
              semanticsLabel:
                  'Đã phát ${PlayerController.formatDuration(posSec)}',
              style: timeStyle,
            ),
            Text(
              PlayerController.formatDuration(maxSec),
              semanticsLabel:
                  'Tổng thời lượng ${PlayerController.formatDuration(maxSec)}',
              style: timeStyle,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            SizedBox(
              width: 48,
              height: 48,
              child: IconButton.outlined(
                onPressed: controller.hasPreviousChapter
                    ? controller.previousChapter
                    : null,
                tooltip: 'Chương trước',
                style: IconButton.styleFrom(
                  fixedSize: const Size(48, 48),
                  padding: EdgeInsets.zero,
                ),
                icon: const Icon(Icons.skip_previous_rounded),
              ),
            ),
            SizedBox(
              width: 48,
              height: 48,
              child: IconButton.outlined(
                onPressed: () => controller.seekBySeconds(-15),
                tooltip: 'Tua lùi 15 giây',
                style: IconButton.styleFrom(
                  fixedSize: const Size(48, 48),
                  padding: EdgeInsets.zero,
                ),
                icon: const _SkipBadgeIcon(seconds: 15, forward: false),
              ),
            ),
            SizedBox(
              width: 72,
              height: 72,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (isBusy)
                    ExcludeSemantics(
                      key: const ValueKey<String>('fullPlayerBusySpinner'),
                      child: IgnorePointer(
                        child: SizedBox(
                          width: 72,
                          height: 72,
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            value: reduceMotion ? 0.65 : null,
                            color: palette.accent,
                          ),
                        ),
                      ),
                    ),
                  SizedBox(
                    key: const ValueKey<String>('fullPlayerPlayPauseSlot'),
                    width: 64,
                    height: 64,
                    child: FilledButton(
                      onPressed: controller.togglePlayPause,
                      style: FilledButton.styleFrom(
                        shape: const CircleBorder(),
                        padding: EdgeInsets.zero,
                      ),
                      child: Icon(
                        controller.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 32,
                        semanticLabel: controller.isPlaying
                            ? 'Tạm dừng'
                            : 'Phát sách nói',
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 48,
              height: 48,
              child: IconButton.outlined(
                onPressed: () => controller.seekBySeconds(15),
                tooltip: 'Tua tới 15 giây',
                style: IconButton.styleFrom(
                  fixedSize: const Size(48, 48),
                  padding: EdgeInsets.zero,
                ),
                icon: const _SkipBadgeIcon(seconds: 15, forward: true),
              ),
            ),
            SizedBox(
              width: 48,
              height: 48,
              child: IconButton.outlined(
                onPressed: controller.hasNextChapter
                    ? controller.nextChapter
                    : null,
                tooltip: 'Chương sau',
                style: IconButton.styleFrom(
                  fixedSize: const Size(48, 48),
                  padding: EdgeInsets.zero,
                ),
                icon: const Icon(Icons.skip_next_rounded),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            _ActionDockButton(
              icon: Icons.speed_rounded,
              label: '${controller.speed.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}x',
              semanticLabel: 'Tốc độ phát ${controller.speed}x',
              palette: palette,
              onTap: () => _showSpeedSheet(context, controller),
            ),
            _ActionDockButton(
              icon: Icons.bedtime_outlined,
              label: _sleepLabel(controller),
              semanticLabel: 'Hẹn giờ tắt: ${_sleepLabel(controller)}',
              selected: controller.sleepTimerMinutes != null,
              palette: palette,
              onTap: () => _showSleepTimerSheet(context, controller),
            ),
            _ActionDockButton(
              key: const Key('playerVoiceButton'),
              icon: Icons.record_voice_over_outlined,
              label: controller.activeVoiceShortLabel,
              semanticLabel: 'Chọn giọng đọc: ${controller.activeVoiceShortLabel}',
              palette: palette,
              onTap: () => _showVoiceSheet(context, controller),
            ),
            _ActionDockButton(
              icon: controller.isChapterPinned
                  ? Icons.push_pin_rounded
                  : Icons.push_pin_outlined,
              label: controller.isChapterPinned ? 'Đã ghim' : 'Ghim offline',
              semanticLabel: controller.isChapterPinned
                  ? 'Bỏ ghim chương offline'
                  : 'Ghim chương offline',
              selected: controller.isChapterPinned,
              palette: palette,
              onTap: controller.toggleChapterPinned,
            ),
          ],
        ),
      ],
    );
  }
}

class _ActionDockButton extends StatelessWidget {
  const _ActionDockButton({
    super.key,
    required this.icon,
    required this.label,
    required this.semanticLabel,
    required this.palette,
    required this.onTap,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final String semanticLabel;
  final OnasPalette palette;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ExcludeSemantics(
          child: Container(
            constraints: const BoxConstraints(minWidth: 76, minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: selected ? palette.accentSoft : palette.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected
                    ? palette.accent
                    : Theme.of(context).colorScheme.outline,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: selected ? palette.accent : palette.primary,
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: OnasTheme.tabular(
                    Theme.of(context).textTheme.labelSmall ??
                        const TextStyle(fontSize: 11),
                  ).copyWith(
                    color: selected ? palette.foreground : palette.secondary,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SkipBadgeIcon extends StatelessWidget {
  const _SkipBadgeIcon({required this.seconds, required this.forward});

  final int seconds;
  final bool forward;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: 28,
        height: 28,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(
              forward ? Icons.refresh_rounded : Icons.replay_rounded,
              size: 28,
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.25,
                child: Text(
                  '$seconds',
                  style: const TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    height: 1.0,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BookCoverArt extends StatelessWidget {
  const _BookCoverArt({
    required this.book,
    required this.size,
    required this.radius,
    required this.iconSize,
  });

  final Audiobook book;
  final double size;
  final double radius;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: book.coverColor,
        borderRadius: BorderRadius.circular(radius),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.auto_stories_rounded,
        color: Colors.white,
        size: iconSize,
      ),
    );

    final path = book.coverImagePath;
    if (path == null || path.isEmpty) {
      return ExcludeSemantics(child: fallback);
    }

    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.file(
          File(path),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        ),
      ),
    );
  }
}
