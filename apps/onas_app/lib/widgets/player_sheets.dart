import 'dart:io';

import 'package:flutter/material.dart';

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
                            child: ExcludeSemantics(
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
                                    const SizedBox(width: 8),
                                    Text(
                                      '$pos / $dur',
                                      style: isEreader
                                          ? OnasTheme.tabular(
                                              OnasFontResolver.display(
                                                fontFamily,
                                                base: timeTextStyle,
                                              ),
                                            )
                                          : timeTextStyle,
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
                style: Theme.of(
                  ctx,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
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

/// Compact inline audio scrubber embedded inside the E.reader charcoal sheet.
class EreaderInlineAudioBar extends StatefulWidget {
  const EreaderInlineAudioBar({
    super.key,
    required this.controller,
    this.fontFamily = ReaderFontFamily.beVietnamPro,
  });

  final PlayerController controller;
  final ReaderFontFamily fontFamily;

  @override
  State<EreaderInlineAudioBar> createState() => _EreaderInlineAudioBarState();
}

class _EreaderInlineAudioBarState extends State<EreaderInlineAudioBar> {
  double? _dragSeconds;

  @override
  Widget build(BuildContext context) {
    final tokens = OnasComponentTokens.of(context);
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
          activeTrackColor: tokens.readerSheetAccent,
          inactiveTrackColor: tokens.audioScrubberTrack,
          secondaryActiveTrackColor: tokens.readerSheetBody.withValues(
            alpha: 0.35,
          ),
          thumbColor: tokens.readerSheetAccent,
          overlayColor: tokens.readerSheetAccent.withValues(alpha: 0.16),
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 20),
        );
        return Container(
          key: const Key('ereaderInlineAudioBar'),
          padding: const EdgeInsets.fromLTRB(6, 2, 6, 2),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(
                color: tokens.readerToolbarDivider.withValues(alpha: 0.55),
                width: 1,
              ),
            ),
          ),
          child: Row(
            children: [
              IconButton(
                key: const Key('ereaderInlineRewindBtn'),
                tooltip: 'Tua lùi 15 giây',
                onPressed: () => controller.seekBySeconds(-15),
                color: tokens.readerSheetText,
                icon: const _SkipBadgeIcon(seconds: 15, forward: false),
              ),
              Expanded(
                child: Semantics(
                  label: 'Tiến độ phát chương',
                  child: SliderTheme(
                    data: sliderTheme,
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
              const SizedBox(width: 4),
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
                            color: tokens.readerSheetAccent,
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
              IconButton(
                key: const Key('ereaderInlineForwardBtn'),
                tooltip: 'Tua tới 15 giây',
                onPressed: () => controller.seekBySeconds(15),
                color: tokens.readerSheetText,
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
    this.fontFamily = ReaderFontFamily.beVietnamPro,
  });

  final PlayerController controller;
  final ReaderFontFamily fontFamily;

  String _formatSpeed(double speed) =>
      speed.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final palette = OnasThemeExtension.of(context);
        final tokens = OnasComponentTokens.of(context);
        final maxSec = controller.chapterDurationSeconds.clamp(1, 360000);
        final posSec = controller.positionInChapterSeconds.clamp(0, maxSec);
        final remainingSec = (maxSec - posSec).clamp(0, maxSec);
        final uiBase =
            Theme.of(context).textTheme.labelSmall ??
            const TextStyle(fontSize: 11);
        final speedStyle = OnasFontResolver.ui(
          fontFamily,
          base: uiBase.copyWith(
            color: palette.foreground,
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            height: 1.35,
          ),
        );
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
        return Container(
          key: const Key('ereaderCompactAudioFooter'),
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Semantics(
                      button: true,
                      label:
                          'Đổi tốc độ phát, hiện tại ${_formatSpeed(controller.speed)}x',
                      onTap: () => _showPlaybackSpeedSheet(context, controller),
                      child: ExcludeSemantics(
                        child: Material(
                          color: palette.surface,
                          shape: StadiumBorder(
                            side: BorderSide(
                              color: tokens.chromeHairline.withValues(
                                alpha: 0.28,
                              ),
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            key: const Key('ereaderFooterSpeedBtn'),
                            onTap: () =>
                                _showPlaybackSpeedSheet(context, controller),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 6,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.speed_rounded,
                                      size: 16,
                                      color: palette.secondary,
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        'Tốc độ: ${_formatSpeed(controller.speed)}×',
                                        key: const Key(
                                          'ereaderFooterSpeedText',
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: speedStyle,
                                      ),
                                    ),
                                    const SizedBox(width: 3),
                                    Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 16,
                                      color: palette.primary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    _EreaderDockPill(
                      key: const Key('ereaderFooterSleepBtn'),
                      icon: Icons.bedtime_outlined,
                      label: sleepText,
                      semanticLabel: 'Hẹn giờ tắt: $sleepText',
                      selected: sleepActive,
                      fontFamily: fontFamily,
                      onTap: () => _showSleepTimerSheet(context, controller),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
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
              ),
            ],
          ),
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
    this.fontFamily = ReaderFontFamily.beVietnamPro,
  });

  final PlayerController controller;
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
    final fontFamily = widget.fontFamily;

    return ListenableBuilder(
      listenable: controller,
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
          inactiveTrackColor: palette.accent.withValues(alpha: 0.16),
          secondaryActiveTrackColor: palette.accent.withValues(alpha: 0.34),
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

        return Container(
          key: const Key('ereaderAudioDock'),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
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
                  Semantics(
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
                                  ?.copyWith(color: colorScheme.onErrorContainer),
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: controller.retryPlayback,
                          style: TextButton.styleFrom(
                            foregroundColor: colorScheme.onErrorContainer,
                            minimumSize: const Size(48, 40),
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
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    onPressed: controller.hasPreviousChapter
                        ? controller.previousChapter
                        : null,
                    tooltip: 'Chương trước',
                    color: palette.foreground,
                    disabledColor: palette.primary.withValues(alpha: 0.4),
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    icon: const Icon(Icons.skip_previous_rounded, size: 22),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    onPressed: () => controller.seekBySeconds(-15),
                    tooltip: 'Tua lùi 15 giây',
                    color: palette.foreground,
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    icon: const _SkipBadgeIcon(seconds: 15, forward: false),
                  ),
                  const SizedBox(width: 10),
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
                  const SizedBox(width: 10),
                  IconButton(
                    onPressed: () => controller.seekBySeconds(15),
                    tooltip: 'Tua tới 15 giây',
                    color: palette.foreground,
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    icon: const _SkipBadgeIcon(seconds: 15, forward: true),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    onPressed: controller.hasNextChapter
                        ? controller.nextChapter
                        : null,
                    tooltip: 'Chương sau',
                    color: palette.foreground,
                    disabledColor: palette.primary.withValues(alpha: 0.4),
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    icon: const Icon(Icons.skip_next_rounded, size: 22),
                  ),
                ],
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
                    onTap: () => _showPlaybackSpeedSheet(context, controller),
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
                ],
              ),
            ],
          ),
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
                    Text(label, style: labelStyle),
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
