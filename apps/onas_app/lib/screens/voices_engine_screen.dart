import 'package:flutter/material.dart';

import '../controllers/player_controller.dart';
import '../controllers/prerender_queue_controller.dart';
import '../controllers/tts_controller.dart';
import '../services/audio_player_backend.dart';
import '../services/engine_telemetry_tracker.dart';
import '../services/speech_service.dart';
import '../services/tts_asset_manager.dart';
import '../theme/onas_theme.dart';
import '../widgets/prerender_queue_card.dart';
import 'poc_home_screen.dart';

/// Engine & Settings workspace integrating [TtsController] compute telemetry,
/// adaptive synthesis policy, pre-render queue status, and theme preferences.
class VoicesEngineScreen extends StatelessWidget {
  const VoicesEngineScreen({
    super.key,
    required this.ttsController,
    required this.themeController,
    required this.playerController,
    this.preRenderQueueController,
  });

  final TtsController ttsController;
  final ThemeController themeController;
  final PlayerController playerController;
  final PreRenderQueueController? preRenderQueueController;

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);

    return ListView(
      key: const PageStorageKey<String>('voices_engine_list'),
      padding: const EdgeInsets.all(16),
      children: [
        Semantics(
          header: true,
          child: Text(
            'Engine & Cài đặt',
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 12),
        _EngineTelemetryCard(
          ttsController: ttsController,
          palette: palette,
        ),
        if (preRenderQueueController != null) ...[
          const SizedBox(height: 8),
          PreRenderQueueCard(
            queue: preRenderQueueController!,
            palette: palette,
          ),
        ],
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'GIAO DIỆN ĐỌC',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: palette.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                ListenableBuilder(
                  listenable: themeController,
                  builder: (context, _) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (MediaQuery.textScalerOf(context).scale(1.0) > 1.3)
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final opt in const [
                                (ThemeMode.system, 'Hệ thống'),
                                (ThemeMode.light, 'Sáng'),
                                (ThemeMode.dark, 'Tối'),
                              ])
                                ChoiceChip(
                                  label: Text(opt.$2),
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.padded,
                                  selected: themeController.themeMode == opt.$1,
                                  onSelected: (_) =>
                                      themeController.setThemeMode(opt.$1),
                                ),
                            ],
                          )
                        else
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: SegmentedButton<ThemeMode>(
                              segments: const [
                                ButtonSegment(
                                  value: ThemeMode.system,
                                  icon: Icon(Icons.brightness_auto_rounded),
                                  label: Text('Hệ thống'),
                                ),
                                ButtonSegment(
                                  value: ThemeMode.light,
                                  icon: Icon(Icons.light_mode_rounded),
                                  label: Text('Sáng'),
                                ),
                                ButtonSegment(
                                  value: ThemeMode.dark,
                                  icon: Icon(Icons.dark_mode_rounded),
                                  label: Text('Tối'),
                                ),
                              ],
                              selected: {themeController.themeMode},
                              onSelectionChanged: (modes) {
                                if (modes.isNotEmpty) {
                                  themeController.setThemeMode(modes.first);
                                }
                              },
                            ),
                          ),
                        const SizedBox(height: 12),
                        Semantics(
                          header: true,
                          child: Text(
                            'BẢNG MÀU SÁNG',
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  color: palette.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: OnasLightPreset.values
                              .map(
                                (preset) => ChoiceChip(
                                  label: Text(preset.label),
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.padded,
                                  selected:
                                      themeController.lightPreset == preset,
                                  onSelected: (_) =>
                                      themeController.setLightPreset(
                                        preset,
                                        activateLight: true,
                                      ),
                                ),
                              )
                              .toList(),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),
                Semantics(
                  header: true,
                  child: Text(
                    'BACKEND PHÁT ÂM THANH',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: palette.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                ListenableBuilder(
                  listenable: playerController,
                  builder: (context, _) {
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: AudioPlayerEngine.values
                          .map(
                            (engine) => ChoiceChip(
                              label: Text(engine.label),
                              materialTapTargetSize:
                                  MaterialTapTargetSize.padded,
                              selected:
                                  playerController.audioPlayerEngine == engine,
                              onSelected: (_) => playerController
                                  .setAudioPlayerEngine(engine),
                            ),
                          )
                          .toList(),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        _OfflineAssetDownloadCard(ttsController: ttsController),
        const SizedBox(height: 16),
        PocHomeBody(controller: ttsController),
      ],
    );
  }
}

class _OfflineAssetDownloadCard extends StatefulWidget {
  const _OfflineAssetDownloadCard({required this.ttsController});

  final TtsController ttsController;

  @override
  State<_OfflineAssetDownloadCard> createState() =>
      _OfflineAssetDownloadCardState();
}

class _OfflineAssetDownloadCardState extends State<_OfflineAssetDownloadCard> {
  late final TextEditingController _baseUrlCtrl;

  @override
  void initState() {
    super.initState();
    _baseUrlCtrl = TextEditingController(
      text: widget.ttsController.assetManager.baseUrl,
    );
  }

  @override
  void dispose() {
    _baseUrlCtrl.dispose();
    super.dispose();
  }

  String _formatMb(int bytes) =>
      (bytes / (1024 * 1024)).toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    final manager = widget.ttsController.assetManager;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ListenableBuilder(
          listenable: manager,
          builder: (context, _) {
            final phase = manager.phase;
            final isBusy = manager.isDownloading;
            final isReady = manager.isReady;
            final totalMb = _formatMb(manager.totalBytes);
            final downloadedMb = _formatMb(manager.downloadedBytes);

            final String statusText;
            switch (phase) {
              case TtsAssetDownloadPhase.ready:
                statusText = 'Sẵn sàng ($totalMb MB)';
                break;
              case TtsAssetDownloadPhase.downloading:
                statusText =
                    'Đang tải ${manager.currentFileLabel} ($downloadedMb / $totalMb MB)';
                break;
              case TtsAssetDownloadPhase.verifying:
                statusText = 'Đang kiểm tra SHA-256...';
                break;
              case TtsAssetDownloadPhase.cancelled:
                statusText =
                    'Đã tạm dừng ($downloadedMb / $totalMb MB)';
                break;
              case TtsAssetDownloadPhase.error:
                statusText = manager.errorMessage ?? 'Lỗi tải dữ liệu';
                break;
              case TtsAssetDownloadPhase.idle:
                statusText = isReady
                    ? 'Sẵn sàng ($totalMb MB)'
                    : 'Chưa tải gói giọng đọc offline (~$totalMb MB)';
                break;
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'GÓI DỮ LIỆU GIỌNG ĐỌC OFFLINE',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: palette.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Text(
                    statusText,
                    key: const Key('assetDownloadStatusText'),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: phase == TtsAssetDownloadPhase.error
                          ? palette.errorText
                          : null,
                    ),
                  ),
                ),
                if (isBusy ||
                    phase == TtsAssetDownloadPhase.cancelled) ...[
                  const SizedBox(height: 10),
                  LinearProgressIndicator(
                    key: const Key('assetDownloadProgressBar'),
                    semanticsLabel: 'Tiến độ tải gói giọng đọc',
                    value: phase == TtsAssetDownloadPhase.verifying
                        ? null
                        : manager.progress,
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  key: const Key('assetBaseUrlField'),
                  controller: _baseUrlCtrl,
                  enabled: !isBusy,
                  decoration: const InputDecoration(
                    labelText: 'Mirror URL tùy chỉnh (để trống = nguồn chuẩn)',
                    hintText: 'http://192.168.x.x:8080',
                    isDense: true,
                    constraints: BoxConstraints(minHeight: 48),
                    border: OutlineInputBorder(),
                  ),
                  onChanged: manager.setBaseUrl,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (!isReady && !isBusy)
                      FilledButton.icon(
                        key: const Key('downloadAssetsButton'),
                        onPressed: () {
                          widget.ttsController.downloadAssets(
                            baseUrl: _baseUrlCtrl.text,
                          );
                        },
                        icon: const Icon(Icons.download_rounded),
                        label: Text(
                          phase == TtsAssetDownloadPhase.cancelled ||
                                  phase == TtsAssetDownloadPhase.error
                              ? 'Tiếp tục / Thử lại'
                              : 'Tải gói giọng đọc (~$totalMb MB)',
                        ),
                      ),
                    if (isBusy)
                      OutlinedButton.icon(
                        key: const Key('cancelDownloadButton'),
                        onPressed: manager.cancelDownload,
                        icon: const Icon(Icons.close_rounded),
                        label: const Text('Hủy tải'),
                      ),
                    if (isReady && !isBusy)
                      OutlinedButton.icon(
                        key: const Key('deleteAssetsButton'),
                        onPressed: widget.ttsController.deleteDownloadedAssets,
                        icon: const Icon(Icons.delete_outline_rounded),
                        label: const Text('Xóa dữ liệu đã tải'),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _EngineTelemetryCard extends StatelessWidget {
  const _EngineTelemetryCard({
    required this.ttsController,
    required this.palette,
  });

  final TtsController ttsController;
  final OnasPalette palette;

  @override
  Widget build(BuildContext context) {
    final tracker = ttsController.telemetryTracker;
    return ListenableBuilder(
      listenable: Listenable.merge([ttsController, tracker]),
      builder: (context, _) {
        final status = ttsController.engineStatus;
        final specs = ttsController.deviceSpecs;
        final backend = (tracker.activeBackend ?? status.activeBackend ?? '')
            .toLowerCase();
        final fallbackReason = status.backendFallbackReason;
        final isFallbackCpu =
            backend == 'cpu' &&
            fallbackReason != null &&
            fallbackReason.trim().isNotEmpty;
        final isGpu = backend == 'vulkan' || backend == 'metal';
        final backendLabel = switch (backend) {
          'vulkan' => 'Vulkan (GPU)',
          'metal' => 'Metal (GPU)',
          'cpu' => isFallbackCpu ? 'CPU (Fallback)' : 'CPU',
          _ =>
            status.phase == EnginePhase.ready
                ? 'Đang hoạt động'
                : 'Chưa khởi tạo',
        };
        final backendIcon = isGpu
            ? Icons.bolt_rounded
            : Icons.developer_board_rounded;

        final rtf = tracker.avgRtf;
        final rtfValue = rtf != null ? '${rtf.toStringAsFixed(2)}x' : '—';
        final String rtfSubtitle;
        final Color rtfColor;
        if (rtf == null) {
          rtfSubtitle = 'Chưa có mẫu đo';
          rtfColor = palette.primary;
        } else if (rtf < EngineTelemetryTracker.deepBufferThresholdRtf) {
          rtfSubtitle = 'Mượt (Stream)';
          rtfColor = palette.secondary;
        } else if (rtf < EngineTelemetryTracker.prerenderThresholdRtf) {
          rtfSubtitle = 'Đệm sâu (4 câu)';
          rtfColor = palette.secondary;
        } else {
          rtfSubtitle = 'Chậm (Nên tạo trước)';
          rtfColor = palette.errorText;
        }

        final ttfa = tracker.lastTtfaMs;
        final ttfaValue = ttfa != null ? '${ttfa.round()} ms' : '—';

        return Card(
          key: const Key('engineTelemetryCard'),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'HIỆU NĂNG XỬ LÝ (AI TTS)',
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: palette.primary,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                      TextButton(
                        key: const Key('resetTelemetryBtn'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed:
                            tracker.sampleCount > 0 ? tracker.reset : null,
                        child: const Text('Đặt lại số đo'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Semantics(
                      label: 'Backend đang hoạt động: $backendLabel',
                      child: ExcludeSemantics(
                        child: Container(
                          key: const Key('computeBackendBadge'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: isGpu ? palette.accentSoft : palette.surface,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: isGpu
                                  ? palette.accent
                                  : Theme.of(context).colorScheme.outline,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                backendIcon,
                                size: 16,
                                color: isGpu ? palette.accent : palette.primary,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  backendLabel,
                                  style: Theme.of(context).textTheme.labelMedium
                                      ?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: isGpu
                                            ? palette.secondary
                                            : palette.foreground,
                                      ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Text(
                      'audio.cpp ${status.buildVersion} · ${status.threads} luồng',
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: palette.primary),
                    ),
                  ],
                ),
                if (isFallbackCpu) ...[
                  const SizedBox(height: 6),
                  Semantics(
                    container: true,
                    liveRegion: true,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 16,
                          color: palette.warning,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'GPU không khả dụng ($fallbackReason), đã tự chuyển về CPU.',
                            key: const Key('gpuFallbackWarningText'),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: palette.warning),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Semantics(
                  header: true,
                  child: Text(
                    'BACKEND TÍNH TOÁN (TTS)',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: palette.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (MediaQuery.textScalerOf(context).scale(1.0) > 1.3)
                  Wrap(
                    key: const Key('computeBackendToggle'),
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('CPU'),
                        materialTapTargetSize: MaterialTapTargetSize.padded,
                        selected:
                            ttsController.computeBackend ==
                            ComputeBackendPreference.cpu,
                        onSelected: ttsController.isBusy
                            ? null
                            : (_) => ttsController.setComputeBackend(
                                ComputeBackendPreference.cpu,
                              ),
                      ),
                      ChoiceChip(
                        label: Text(specs.platformGpuLabel),
                        materialTapTargetSize: MaterialTapTargetSize.padded,
                        selected:
                            ttsController.computeBackend ==
                            ComputeBackendPreference.gpu,
                        onSelected: ttsController.isBusy
                            ? null
                            : (_) => ttsController.setComputeBackend(
                                ComputeBackendPreference.gpu,
                              ),
                      ),
                    ],
                  )
                else
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SegmentedButton<ComputeBackendPreference>(
                      key: const Key('computeBackendToggle'),
                      segments: [
                        const ButtonSegment(
                          value: ComputeBackendPreference.cpu,
                          icon: Icon(Icons.memory_rounded),
                          label: Text('CPU'),
                        ),
                        ButtonSegment(
                          value: ComputeBackendPreference.gpu,
                          icon: const Icon(Icons.bolt_rounded),
                          label: Text(specs.platformGpuLabel),
                        ),
                      ],
                      selected: {ttsController.computeBackend},
                      onSelectionChanged: ttsController.isBusy
                          ? null
                          : (selected) {
                              if (selected.isNotEmpty) {
                                ttsController.setComputeBackend(selected.first);
                              }
                            },
                    ),
                  ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'SỐ LUỒNG CPU',
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: palette.primary,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                      TextButton(
                        key: const Key('resetThreadsBtn'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed:
                            !ttsController.isBusy &&
                                ttsController.threads !=
                                    specs.recommendedThreads
                            ? () => ttsController.setThreads(
                                specs.recommendedThreads,
                              )
                            : null,
                        child: const Text('Mặc định'),
                      ),
                    ],
                  ),
                ),
                _CpuThreadsSlider(
                  threads: ttsController.threads,
                  maxCores: specs.logicalCores,
                  recommendedThreads: specs.recommendedThreads,
                  enabled: !ttsController.isBusy && specs.logicalCores > 1,
                  palette: palette,
                  onCommitted: ttsController.setThreads,
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final textScale = MediaQuery.textScalerOf(
                      context,
                    ).scale(1.0).clamp(1.0, 3.0);
                    final effectiveWidth = constraints.maxWidth / textScale;
                    final tileWidth = effectiveWidth >= 420
                        ? (constraints.maxWidth - 16) / 3
                        : (effectiveWidth >= 280
                              ? (constraints.maxWidth - 8) / 2
                              : constraints.maxWidth);
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        SizedBox(
                          width: tileWidth,
                          child: _TelemetryStatTile(
                            key: const Key('avgRtfMetricTile'),
                            label: 'RTF TRUNG BÌNH',
                            value: rtfValue,
                            subtitle: rtfSubtitle,
                            subtitleColor: rtfColor,
                            palette: palette,
                          ),
                        ),
                        SizedBox(
                          width: tileWidth,
                          child: _TelemetryStatTile(
                            label: 'PHẢN HỒI (TTFA)',
                            value: ttfaValue,
                            subtitle: ttfa != null
                                ? 'Câu gần nhất'
                                : 'Đang chờ',
                            subtitleColor: palette.primary,
                            palette: palette,
                          ),
                        ),
                        SizedBox(
                          width: tileWidth,
                          child: _TelemetryStatTile(
                            label: 'ĐÃ ĐO',
                            value: '${tracker.sampleCount} câu',
                            subtitle: 'Cộng dồn',
                            subtitleColor: palette.primary,
                            palette: palette,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 14),
                Semantics(
                  header: true,
                  child: Text(
                    'CHẾ ĐỘ PHÁT SÁCH NÓI',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: palette.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (MediaQuery.textScalerOf(context).scale(1.0) > 1.3)
                  Wrap(
                    key: const Key('synthesisPolicyToggle'),
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final p in PlaybackSynthesisPolicy.values)
                        ChoiceChip(
                          label: Text(p.label),
                          materialTapTargetSize: MaterialTapTargetSize.padded,
                          selected: tracker.policy == p,
                          onSelected: (_) => tracker.setPolicy(p),
                        ),
                    ],
                  )
                else
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SegmentedButton<PlaybackSynthesisPolicy>(
                      key: const Key('synthesisPolicyToggle'),
                      segments: [
                        for (final p in PlaybackSynthesisPolicy.values)
                          ButtonSegment(value: p, label: Text(p.label)),
                      ],
                      selected: {tracker.policy},
                      onSelectionChanged: (selected) {
                        if (selected.isNotEmpty) {
                          tracker.setPolicy(selected.first);
                        }
                      },
                    ),
                  ),
                const SizedBox(height: 6),
                Text(
                  'Tự động: <0.85x phát ngay · 0.85–1.3x đệm sâu · >=1.3x tạo trước',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: palette.primary),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CpuThreadsSlider extends StatefulWidget {
  const _CpuThreadsSlider({
    required this.threads,
    required this.maxCores,
    required this.recommendedThreads,
    required this.enabled,
    required this.palette,
    required this.onCommitted,
  });

  final int threads;
  final int maxCores;
  final int recommendedThreads;
  final bool enabled;
  final OnasPalette palette;
  final ValueChanged<int> onCommitted;

  @override
  State<_CpuThreadsSlider> createState() => _CpuThreadsSliderState();
}

class _CpuThreadsSliderState extends State<_CpuThreadsSlider> {
  double? _draftValue;

  @override
  void didUpdateWidget(covariant _CpuThreadsSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.threads != widget.threads) {
      _draftValue = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxCores = widget.maxCores < 1 ? 1 : widget.maxCores;
    final current = (_draftValue ?? widget.threads.toDouble()).clamp(
      1.0,
      maxCores.toDouble(),
    );
    final rounded = current.round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$rounded / $maxCores luồng (Khuyến nghị: ${widget.recommendedThreads})',
          key: const Key('cpuThreadsSummaryText'),
          style: OnasTheme.tabular(
            Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: widget.palette.primary) ??
                TextStyle(color: widget.palette.primary, fontSize: 12),
          ),
        ),
        Semantics(
          label: 'Số luồng CPU',
          child: Slider(
            key: const Key('cpuThreadsSlider'),
            value: current,
            min: 1,
            max: maxCores.toDouble(),
            divisions: maxCores > 1 ? maxCores - 1 : null,
            label: '$rounded luồng',
            semanticFormatterCallback: (val) =>
                '${val.round()} trên $maxCores luồng CPU',
            onChanged: widget.enabled
                ? (val) => setState(() => _draftValue = val)
                : null,
            onChangeEnd: widget.enabled
                ? (val) {
                    setState(() => _draftValue = null);
                    widget.onCommitted(val.round());
                  }
                : null,
          ),
        ),
      ],
    );
  }
}

class _TelemetryStatTile extends StatelessWidget {
  const _TelemetryStatTile({
    super.key,
    required this.label,
    required this.value,
    required this.subtitle,
    required this.subtitleColor,
    required this.palette,
  });

  final String label;
  final String value;
  final String subtitle;
  final Color subtitleColor;
  final OnasPalette palette;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: palette.background,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: palette.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: palette.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: OnasTheme.tabular(
                Theme.of(
                      context,
                    ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700) ??
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: subtitleColor),
            ),
          ],
        ),
      ),
    );
  }
}
