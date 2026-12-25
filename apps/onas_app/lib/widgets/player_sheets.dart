import 'dart:io';

import 'package:flutter/material.dart';

import '../controllers/background_music_controller.dart';
import '../controllers/player_controller.dart';
import '../models/audiobook_models.dart';
import '../theme/onas_theme.dart';

/// Persistent Mini-Player dock displayed above bottom nav (Compact) or at the
/// bottom of the workspace (Medium/Expanded).
class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({
    super.key,
    required this.controller,
    required this.onExpand,
    this.fontFamily = ReaderFontFamily.beVietnamPro,
  });

  final PlayerController controller;
  final VoidCallback onExpand;
  final ReaderFontFamily fontFamily;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final book = controller.activeBook;
        if (book == null) return const SizedBox.shrink();

        final palette = OnasThemeExtension.of(context);
        final tokens = OnasComponentTokens.of(context);
        final isEreader = tokens.usesEreaderLayout;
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

        final titleStyle = Theme.of(context).textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: isEreader ? palette.foreground : null,
        );
        final subtitleStyle = Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: palette.primary);
        final timeTextStyle = OnasTheme.tabular(
          Theme.of(context).textTheme.labelSmall ??
              const TextStyle(fontSize: 11),
        ).copyWith(color: isEreader ? palette.foreground : palette.primary);
        final progressTrack = isEreader
            ? palette.primary.withValues(alpha: 0.22)
            : palette.border.withValues(alpha: 0.4);
        final progressFill = isEreader
            ? tokens.audioScrubberFill
            : palette.accent;

        return Material(
          key: isEreader ? const Key('ereaderMiniPlayerBar') : null,
          color: isEreader ? palette.background : palette.surface,
          child: Container(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: isEreader
                      ? tokens.chromeHairline.withValues(alpha: 0.28)
                      : palette.border,
                ),
              ),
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
                        ColoredBox(color: progressTrack),
                        FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: bufRatio,
                          child: ColoredBox(
                            color: progressFill.withValues(alpha: 0.28),
                          ),
                        ),
                        FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: posRatio,
                          child: ColoredBox(color: progressFill),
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
                          label: 'Mở Đọc & Nghe cho ${book.title}',
                          child: InkWell(
                            onTap: onExpand,
                            borderRadius: BorderRadius.circular(10),
                            child: LayoutBuilder(
                              builder: (context, leftConstraints) {
                                final showTime =
                                    leftConstraints.maxWidth >= 190;
                                final maxTimeWidth =
                                    (leftConstraints.maxWidth * 0.42).clamp(
                                      56.0,
                                      110.0,
                                    );
                                return ExcludeSemantics(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minHeight: 48,
                                    ),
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
                                                style: isEreader
                                                    ? OnasFontResolver.ui(
                                                        fontFamily,
                                                        base: titleStyle,
                                                      )
                                                    : titleStyle,
                                              ),
                                              Text(
                                                chapter?.title ?? book.author,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: isEreader
                                                    ? OnasFontResolver.ui(
                                                        fontFamily,
                                                        base: subtitleStyle,
                                                      )
                                                    : subtitleStyle,
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (showTime) ...[
                                          const SizedBox(width: 8),
                                          ConstrainedBox(
                                            constraints: BoxConstraints(
                                              maxWidth: maxTimeWidth,
                                            ),
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              alignment: Alignment.centerRight,
                                              child: Text(
                                                '$pos / $dur',
                                                maxLines: 1,
                                                style: isEreader
                                                    ? OnasTheme.tabular(
                                                        OnasFontResolver.display(
                                                          fontFamily,
                                                          base: timeTextStyle,
                                                        ),
                                                      )
                                                    : timeTextStyle,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                );
                              },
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
                          color: isEreader ? palette.foreground : null,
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
                              key: const ValueKey<String>(
                                'miniPlayerBusySpinner',
                              ),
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
                              style: isEreader
                                  ? IconButton.styleFrom(
                                      backgroundColor: tokens.audioPlayButtonBg,
                                      foregroundColor: tokens.audioPlayButtonFg,
                                    )
                                  : null,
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

String _formatSpeedLabel(double speed) =>
    '${speed.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}×';

String _sleepTimerLabel(PlayerController c) {
  final rem = c.sleepRemainingSeconds;
  if (rem != null) return PlayerController.formatDuration(rem);
  if (c.sleepTimerMinutes == kSleepTimerEndOfChapter) return 'Hết chương';
  if (c.sleepTimerMinutes != null) return '${c.sleepTimerMinutes}p';
  return 'Hẹn giờ';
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
                style: Theme.of(ctx).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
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

String _bgmPillLabel(BackgroundMusicController bgm) {
  if (!bgm.enabled) return 'Nhạc nền';
  return bgm.selectedTrack?.title ?? 'Nhạc nền';
}

void _showBackgroundMusicSheet(
  BuildContext context,
  BackgroundMusicController bgm,
) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: ListenableBuilder(
        listenable: bgm,
        builder: (ctx, _) {
          final pct = (bgm.volume * 100).round();
          final palette = OnasThemeExtension.of(ctx);
          return ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Semantics(
                  header: true,
                  child: Text(
                    'Nhạc nền',
                    style: Theme.of(ctx).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              if (bgm.lastError != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: Semantics(
                    container: true,
                    liveRegion: true,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ExcludeSemantics(
                          child: Icon(
                            Icons.error_outline_rounded,
                            size: 18,
                            color: Theme.of(ctx).colorScheme.error,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            bgm.lastError!,
                            style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                              color: Theme.of(ctx).colorScheme.error,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Semantics(
                inMutuallyExclusiveGroup: true,
                selected: !bgm.enabled,
                child: ListTile(
                  key: const Key('bgmOptionOff'),
                  minTileHeight: 48,
                  leading: Icon(
                    !bgm.enabled
                        ? Icons.check_circle_rounded
                        : Icons.music_off_rounded,
                  ),
                  title: const Text('Tắt'),
                  selected: !bgm.enabled,
                  onTap: () => bgm.selectTrack(null),
                ),
              ),
              if (!bgm.hasTracks)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Text(
                    'Chưa có nhạc nền nào. Thêm file .ogg hoặc .mp3 từ máy của bạn.',
                    key: const Key('bgmEmptyState'),
                    style: Theme.of(ctx).textTheme.bodyMedium
                        ?.copyWith(color: palette.primary),
                  ),
                )
              else
                for (final track in bgm.tracks)
                  Semantics(
                    inMutuallyExclusiveGroup: true,
                    selected: bgm.enabled && bgm.selectedTrackId == track.id,
                    child: ListTile(
                      key: Key('bgmOption_${track.id}'),
                      minTileHeight: 48,
                      leading: Icon(
                        bgm.enabled && bgm.selectedTrackId == track.id
                            ? Icons.check_circle_rounded
                            : Icons.music_note_rounded,
                      ),
                      title: Text(track.title),
                      subtitle: track.subtitle != null
                          ? Text(track.subtitle!)
                          : null,
                      trailing: IconButton(
                        key: Key('bgmDelete_${track.id}'),
                        tooltip: 'Xóa nhạc nền ${track.title}',
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: () => bgm.deleteTrack(track.id),
                        icon: const Icon(Icons.delete_outline_rounded),
                      ),
                      selected: bgm.enabled && bgm.selectedTrackId == track.id,
                      onTap: () => bgm.selectTrack(track.id),
                    ),
                  ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('bgmImportBtn'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: bgm.isImporting
                        ? null
                        : bgm.importTrackFromPicker,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Thêm nhạc nền'),
                  ),
                ),
              ),
              const Divider(height: 20),
              ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'Âm lượng nhạc nền',
                          style: Theme.of(ctx).textTheme.labelLarge,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$pct%',
                        key: const Key('bgmVolumeLabel'),
                        style: OnasTheme.tabular(
                          Theme.of(ctx).textTheme.labelLarge ??
                              const TextStyle(fontSize: 14),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Semantics(
                label: 'Âm lượng nhạc nền',
                hint: bgm.enabled
                    ? null
                    : 'Chọn một bản nhạc nền để điều chỉnh âm lượng',
                child: Slider(
                  key: const Key('bgmVolumeSlider'),
                  value: bgm.volume,
                  min: 0.0,
                  max: 1.0,
                  divisions: 20,
                  label: '$pct%',
                  semanticFormatterCallback: (v) => '${(v * 100).round()}%',
                  onChanged: bgm.enabled ? bgm.setVolume : null,
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

void _showPlaybackSpeedSheet(
  BuildContext context,
  PlayerController controller,
) {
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
                  style: Theme.of(ctx).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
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
                  semanticFormatterCallback: (v) => '${v.toStringAsFixed(2)}x',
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

/// Compact inline audio scrubber embedded inside the E.reader charcoal sheet.
class EreaderInlineAudioBar extends StatefulWidget {
  const EreaderInlineAudioBar({
    super.key,
    required this.controller,
    this.fontFamily = ReaderFontFamily.beVietnamPro,
    this.lightSheet = false,
  });

  final PlayerController controller;
  final ReaderFontFamily fontFamily;
  final bool lightSheet;

  @override
  State<EreaderInlineAudioBar> createState() => _EreaderInlineAudioBarState();
}

class _EreaderInlineAudioBarState extends State<EreaderInlineAudioBar> {
  double? _dragSeconds;

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    final tokens = OnasComponentTokens.of(context);
    final fgColor = widget.lightSheet
        ? palette.foreground
        : tokens.readerSheetText;
    final accentColor = widget.lightSheet
        ? palette.secondary
        : tokens.readerSheetAccent;
    final trackColor = widget.lightSheet
        ? palette.foreground.withValues(alpha: 0.6)
        : tokens.audioScrubberTrack;
    final bufferedColor = widget.lightSheet
        ? palette.secondary.withValues(alpha: 0.75)
        : tokens.readerSheetBody.withValues(alpha: 0.35);
    final dividerColor = widget.lightSheet
        ? palette.border
        : tokens.readerToolbarDivider.withValues(alpha: 0.55);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        final maxSec = controller.chapterDurationSeconds.clamp(1, 360000);
        final posSec =
            (_dragSeconds?.round() ?? controller.positionInChapterSeconds)
                .clamp(0, maxSec);
        final bufferedSec = controller.bufferedSecondsInChapter
            .clamp(posSec, maxSec)
            .toDouble();
        final isBusy =
            controller.isInitializingEngine || controller.isBuffering;
        final reduceMotion = MediaQuery.disableAnimationsOf(context);
        final sliderTheme = SliderTheme.of(context).copyWith(
          trackHeight: 2.5,
          activeTrackColor: accentColor,
          inactiveTrackColor: trackColor,
          secondaryActiveTrackColor: bufferedColor,
          thumbColor: accentColor,
          overlayColor: accentColor.withValues(alpha: 0.16),
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        );
        return Container(
          key: const Key('ereaderInlineAudioBar'),
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 2),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: dividerColor, width: 1)),
          ),
          child: Row(
            children: [
              IconButton(
                key: const Key('ereaderInlineRewindBtn'),
                tooltip: 'Tua lùi 15 giây',
                onPressed: () => controller.seekBySeconds(-15),
                color: fgColor,
                icon: const _SkipBadgeIcon(seconds: 15, forward: false),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  label: 'Tiến độ phát chương',
                  child: SliderTheme(
                    data: sliderTheme,
                    child: SizedBox(
                      height: 48,
                      child: Slider(
                        key: const Key('ereaderInlineScrubber'),
                        value: posSec.toDouble(),
                        secondaryTrackValue: bufferedSec,
                        max: maxSec.toDouble(),
                        semanticFormatterCallback: (value) =>
                            PlayerController.formatDuration(value.round()),
                        onChanged: (value) =>
                            setState(() => _dragSeconds = value),
                        onChangeEnd: (value) {
                          setState(() => _dragSeconds = null);
                          controller.seekBySeconds(
                            value.round() - controller.positionInChapterSeconds,
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Stack(
                alignment: Alignment.center,
                children: [
                  if (isBusy)
                    ExcludeSemantics(
                      key: const ValueKey<String>('ereaderInlineBusySpinner'),
                      child: IgnorePointer(
                        child: SizedBox(
                          width: 52,
                          height: 52,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            value: reduceMotion ? 0.65 : null,
                            color: accentColor,
                          ),
                        ),
                      ),
                    ),
                  Semantics(
                    button: true,
                    label: controller.isPlaying ? 'Tạm dừng' : 'Phát',
                    onTap: controller.togglePlayPause,
                    child: ExcludeSemantics(
                      child: Material(
                        color: tokens.audioPlayButtonBg,
                        shape: const CircleBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: const Key('ereaderInlinePlayBtn'),
                          onTap: controller.togglePlayPause,
                          customBorder: const CircleBorder(),
                          child: SizedBox(
                            width: 48,
                            height: 48,
                            child: Icon(
                              controller.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: tokens.audioPlayButtonFg,
                              size: 24,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 8),
              IconButton(
                key: const Key('ereaderInlineForwardBtn'),
                tooltip: 'Tua tới 15 giây',
                onPressed: () => controller.seekBySeconds(15),
                color: fgColor,
                icon: const _SkipBadgeIcon(seconds: 15, forward: true),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Cream credits + tabular elapsed/remaining timer footer for compact E.reader.
class EreaderCompactAudioFooter extends StatelessWidget {
  const EreaderCompactAudioFooter({
    super.key,
    required this.controller,
    this.backgroundMusicController,
    this.fontFamily = ReaderFontFamily.beVietnamPro,
  });

  final PlayerController controller;
  final BackgroundMusicController? backgroundMusicController;
  final ReaderFontFamily fontFamily;

  @override
  Widget build(BuildContext context) {
    final bgm = backgroundMusicController;
    final listenable = bgm != null
        ? Listenable.merge([controller, bgm])
        : controller;
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final palette = OnasThemeExtension.of(context);
        final maxSec = controller.chapterDurationSeconds.clamp(1, 360000);
        final posSec = controller.positionInChapterSeconds.clamp(0, maxSec);
        final remainingSec = (maxSec - posSec).clamp(0, maxSec);
        final speedLabel = _formatSpeedLabel(controller.speed);
        final elapsedStyle = OnasTheme.tabular(
          OnasFontResolver.display(
            fontFamily,
            base: TextStyle(
              color: palette.foreground,
              fontSize: 20,
              fontWeight: FontWeight.w400,
              height: 1.1,
            ),
          ),
        );
        final remainingStyle = OnasTheme.tabular(
          OnasFontResolver.display(
            fontFamily,
            base: TextStyle(
              color: palette.secondary,
              fontSize: 12,
              fontWeight: FontWeight.w500,
              height: 1.25,
            ),
          ),
        );
        final sleepText = _sleepTimerLabel(controller);
        final sleepActive = controller.sleepTimerMinutes != null;
        final elapsed = PlayerController.formatDuration(posSec);
        final remaining = PlayerController.formatDuration(remainingSec);
        final timerColumn = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              elapsed,
              key: const Key('ereaderElapsedTimer'),
              semanticsLabel: 'Đã phát $elapsed',
              style: elapsedStyle,
            ),
            const SizedBox(height: 1),
            Text(
              '-$remaining',
              key: const Key('ereaderRemainingTimer'),
              semanticsLabel: 'Còn lại $remaining',
              style: remainingStyle,
            ),
          ],
        );
        final speedPill = _EreaderDockPill(
          key: const Key('ereaderFooterSpeedBtn'),
          icon: Icons.speed_rounded,
          label: speedLabel,
          semanticLabel: 'Đổi tốc độ phát, hiện tại $speedLabel',
          fontFamily: fontFamily,
          onTap: () => _showPlaybackSpeedSheet(context, controller),
        );
        final sleepPill = _EreaderDockPill(
          key: const Key('ereaderFooterSleepBtn'),
          icon: Icons.bedtime_outlined,
          label: sleepText,
          semanticLabel: 'Hẹn giờ tắt: $sleepText',
          selected: sleepActive,
          fontFamily: fontFamily,
          onTap: () => _showSleepTimerSheet(context, controller),
        );
        final bgmActive = bgm?.enabled ?? false;
        final bgmTrackTitle = bgm?.selectedTrack?.title;
        final bgmIconBtn = bgm != null
            ? IconButton(
                key: const Key('ereaderFooterBgmBtn'),
                isSelected: bgmActive,
                tooltip: bgmActive && bgmTrackTitle != null
                    ? 'Nhạc nền: $bgmTrackTitle'
                    : (bgmActive ? 'Nhạc nền đang bật' : 'Nhạc nền'),
                onPressed: () => _showBackgroundMusicSheet(context, bgm),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                color: palette.secondary,
                selectedIcon: const Icon(Icons.music_note_rounded, size: 20),
                icon: const Icon(Icons.music_off_rounded, size: 20),
              )
            : null;
        return LayoutBuilder(
          builder: (context, constraints) {
            final textScale = MediaQuery.textScalerOf(context).scale(12) / 12;
            final stackedFooter = textScale > 1.2 || constraints.maxWidth < 320;
            if (stackedFooter) {
              return Container(
                key: const Key('ereaderCompactAudioFooter'),
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [speedPill, sleepPill, ?bgmIconBtn],
                    ),
                    const SizedBox(height: 8),
                    Align(alignment: Alignment.centerRight, child: timerColumn),
                  ],
                ),
              );
            }
            return Container(
              key: const Key('ereaderCompactAudioFooter'),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        speedPill,
                        const SizedBox(width: 8),
                        Flexible(child: sleepPill),
                        if (bgmIconBtn != null) ...[
                          const SizedBox(width: 4),
                          bgmIconBtn,
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  timerColumn,
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// Cream side Audio Dock used on Expanded, vertical-hinge Foldable, and the
/// lower pane of Tabletop E.reader layouts.
class EreaderAudioDock extends StatefulWidget {
  const EreaderAudioDock({
    super.key,
    required this.controller,
    this.backgroundMusicController,
    this.fontFamily = ReaderFontFamily.beVietnamPro,
  });

  final PlayerController controller;
  final BackgroundMusicController? backgroundMusicController;
  final ReaderFontFamily fontFamily;

  @override
  State<EreaderAudioDock> createState() => _EreaderAudioDockState();
}

class _EreaderAudioDockState extends State<EreaderAudioDock> {
  double? _dragSeconds;

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    final tokens = OnasComponentTokens.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final controller = widget.controller;
    final bgm = widget.backgroundMusicController;
    final fontFamily = widget.fontFamily;
    final listenable = bgm != null
        ? Listenable.merge([controller, bgm])
        : controller;

    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final maxSec = controller.chapterDurationSeconds.clamp(1, 360000);
        final posSec =
            (_dragSeconds?.round() ?? controller.positionInChapterSeconds)
                .clamp(0, maxSec);
        final bufferedSec = controller.bufferedSecondsInChapter
            .clamp(posSec, maxSec)
            .toDouble();
        final isBusy =
            controller.isInitializingEngine || controller.isBuffering;
        final elapsed = PlayerController.formatDuration(posSec);
        final total = PlayerController.formatDuration(maxSec);
        final speedText = _formatSpeedLabel(controller.speed);
        final sleepText = _sleepTimerLabel(controller);
        final sleepActive = controller.sleepTimerMinutes != null;

        final sliderTheme = SliderTheme.of(context).copyWith(
          trackHeight: 2.5,
          activeTrackColor: palette.accent,
          inactiveTrackColor: palette.primary.withValues(alpha: 0.7),
          secondaryActiveTrackColor: palette.accent.withValues(alpha: 0.85),
          thumbColor: palette.accent,
          overlayColor: palette.accent.withValues(alpha: 0.14),
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
        );

        final elapsedStyle = OnasTheme.tabular(
          OnasFontResolver.display(
            fontFamily,
            base: TextStyle(
              color: palette.foreground,
              fontSize: 16,
              fontWeight: FontWeight.w500,
              height: 1.1,
            ),
          ),
        );
        final totalStyle = OnasTheme.tabular(
          OnasFontResolver.display(
            fontFamily,
            base: TextStyle(
              color: palette.primary,
              fontSize: 12.5,
              fontWeight: FontWeight.w400,
              height: 1.1,
            ),
          ),
        );

        return LayoutBuilder(
          builder: (context, dockConstraints) {
            // Medium two-pane end panes (e.g. 600-768dp wide) leave ~300dp for
            // the dock; trim horizontal chrome while keeping all five controls
            // at >= 48dp hit targets and >= 8dp gaps without overflowing.
            final compactDock = dockConstraints.maxWidth < 320;
            final horizontalPadding = compactDock ? 8.0 : 16.0;
            final smallGap = 8.0;
            final largeGap = compactDock ? 8.0 : 10.0;
            return Container(
              key: const Key('ereaderAudioDock'),
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                14,
                horizontalPadding,
                14,
              ),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: tokens.chromeHairline.withValues(alpha: 0.22),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      ExcludeSemantics(
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: palette.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            'ĐIỀU KHIỂN ÂM THANH',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: OnasFontResolver.ui(
                              fontFamily,
                              base: TextStyle(
                                color: palette.primary,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.1,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 180),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Semantics(
                            label: 'Đã phát $elapsed trên $total',
                            child: ExcludeSemantics(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Text(elapsed, style: elapsedStyle),
                                  Text(' / $total', style: totalStyle),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (controller.playbackError != null) ...[
                    const SizedBox(height: 10),
                    Material(
                      color: colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            ExcludeSemantics(
                              child: Icon(
                                Icons.error_outline_rounded,
                                size: 18,
                                color: colorScheme.onErrorContainer,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Semantics(
                                container: true,
                                liveRegion: true,
                                child: Text(
                                  controller.playbackError!,
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: colorScheme.onErrorContainer,
                                      ),
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: controller.retryPlayback,
                              style: TextButton.styleFrom(
                                foregroundColor: colorScheme.onErrorContainer,
                                minimumSize: const Size(48, 48),
                              ),
                              child: const Text('Thử lại'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Semantics(
                    label: 'Tiến độ phát chương',
                    child: SliderTheme(
                      data: sliderTheme,
                      child: Slider(
                        key: const Key('ereaderDockScrubber'),
                        value: posSec.toDouble(),
                        secondaryTrackValue: bufferedSec,
                        max: maxSec.toDouble(),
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
                  ),
                  const SizedBox(height: 2),
                  Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            onPressed: controller.hasPreviousChapter
                                ? controller.previousChapter
                                : null,
                            tooltip: 'Chương trước',
                            color: palette.foreground,
                            disabledColor: palette.primary.withValues(
                              alpha: 0.4,
                            ),
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            icon: const Icon(
                              Icons.skip_previous_rounded,
                              size: 22,
                            ),
                          ),
                          SizedBox(width: smallGap),
                          IconButton(
                            onPressed: () => controller.seekBySeconds(-15),
                            tooltip: 'Tua lùi 15 giây',
                            color: palette.foreground,
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            icon: const _SkipBadgeIcon(
                              seconds: 15,
                              forward: false,
                            ),
                          ),
                          SizedBox(width: largeGap),
                          SizedBox(
                            width: 60,
                            height: 60,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                if (isBusy)
                                  ExcludeSemantics(
                                    key: const ValueKey<String>(
                                      'ereaderDockBusySpinner',
                                    ),
                                    child: IgnorePointer(
                                      child: SizedBox(
                                        width: 60,
                                        height: 60,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.2,
                                          value: reduceMotion ? 0.65 : null,
                                          color: palette.accent,
                                        ),
                                      ),
                                    ),
                                  ),
                                Semantics(
                                  button: true,
                                  label: controller.isPlaying
                                      ? 'Tạm dừng'
                                      : 'Phát sách nói',
                                  onTap: controller.togglePlayPause,
                                  child: ExcludeSemantics(
                                    child: Material(
                                      key: const ValueKey<String>(
                                        'ereaderDockPlayPauseSlot',
                                      ),
                                      color: tokens.audioPlayButtonBg,
                                      shape: const CircleBorder(),
                                      clipBehavior: Clip.antiAlias,
                                      child: InkWell(
                                        onTap: controller.togglePlayPause,
                                        customBorder: const CircleBorder(),
                                        child: SizedBox(
                                          width: 52,
                                          height: 52,
                                          child: Icon(
                                            controller.isPlaying
                                                ? Icons.pause_rounded
                                                : Icons.play_arrow_rounded,
                                            color: tokens.audioPlayButtonFg,
                                            size: 28,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: largeGap),
                          IconButton(
                            onPressed: () => controller.seekBySeconds(15),
                            tooltip: 'Tua tới 15 giây',
                            color: palette.foreground,
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            icon: const _SkipBadgeIcon(
                              seconds: 15,
                              forward: true,
                            ),
                          ),
                          SizedBox(width: smallGap),
                          IconButton(
                            onPressed: controller.hasNextChapter
                                ? controller.nextChapter
                                : null,
                            tooltip: 'Chương sau',
                            color: palette.foreground,
                            disabledColor: palette.primary.withValues(
                              alpha: 0.4,
                            ),
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            icon: const Icon(Icons.skip_next_rounded, size: 22),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: tokens.chromeHairline.withValues(alpha: 0.14),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _EreaderDockPill(
                        key: const Key('ereaderDockSpeedBtn'),
                        icon: Icons.speed_rounded,
                        label: speedText,
                        trailingIcon: Icons.keyboard_arrow_down_rounded,
                        semanticLabel: 'Đổi tốc độ phát, hiện tại $speedText',
                        fontFamily: fontFamily,
                        onTap: () =>
                            _showPlaybackSpeedSheet(context, controller),
                      ),
                      _EreaderDockPill(
                        key: const Key('ereaderDockSleepBtn'),
                        icon: Icons.bedtime_outlined,
                        label: sleepText,
                        semanticLabel: 'Hẹn giờ tắt: $sleepText',
                        selected: sleepActive,
                        fontFamily: fontFamily,
                        onTap: () => _showSleepTimerSheet(context, controller),
                      ),
                      _EreaderDockPill(
                        key: const Key('ereaderDockPinBtn'),
                        icon: controller.isChapterPinned
                            ? Icons.push_pin_rounded
                            : Icons.push_pin_outlined,
                        label: controller.isChapterPinned
                            ? 'Đã ghim'
                            : 'Ghim offline',
                        semanticLabel: controller.isChapterPinned
                            ? 'Bỏ ghim chương offline'
                            : 'Ghim chương offline',
                        selected: controller.isChapterPinned,
                        fontFamily: fontFamily,
                        onTap: controller.toggleChapterPinned,
                      ),
                      if (bgm != null)
                        _EreaderDockPill(
                          key: const Key('ereaderDockBgmBtn'),
                          icon: bgm.enabled
                              ? Icons.music_note_rounded
                              : Icons.music_off_rounded,
                          label: _bgmPillLabel(bgm),
                          semanticLabel: bgm.enabled
                              ? 'Nhạc nền: ${bgm.selectedTrack?.title ?? 'đang bật'}'
                              : 'Mở chọn nhạc nền',
                          selected: bgm.enabled,
                          fontFamily: fontFamily,
                          onTap: () => _showBackgroundMusicSheet(context, bgm),
                        ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _EreaderDockPill extends StatelessWidget {
  const _EreaderDockPill({
    super.key,
    required this.icon,
    required this.label,
    required this.semanticLabel,
    required this.fontFamily,
    required this.onTap,
    this.trailingIcon,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final String semanticLabel;
  final ReaderFontFamily fontFamily;
  final VoidCallback onTap;
  final IconData? trailingIcon;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    final tokens = OnasComponentTokens.of(context);
    final labelStyle = OnasTheme.tabular(
      OnasFontResolver.ui(
        fontFamily,
        base: TextStyle(
          fontSize: 12.5,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          color: selected ? palette.foreground : palette.secondary,
        ),
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Material(
          color: selected ? palette.accentSoft : palette.background,
          shape: StadiumBorder(
            side: BorderSide(
              color: selected
                  ? palette.accent
                  : tokens.chromeHairline.withValues(alpha: 0.22),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: 16,
                      color: selected ? palette.secondary : palette.primary,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: labelStyle,
                      ),
                    ),
                    if (trailingIcon != null) ...[
                      const SizedBox(width: 2),
                      Icon(trailingIcon, size: 16, color: palette.primary),
                    ],
                  ],
                ),
              ),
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
    final iconColor = IconTheme.of(context).color;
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
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    height: 1.0,
                    color: iconColor,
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
