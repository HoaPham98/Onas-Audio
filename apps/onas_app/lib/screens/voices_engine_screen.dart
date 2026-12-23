import 'dart:async';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../controllers/player_controller.dart';
import '../controllers/prerender_queue_controller.dart';
import '../controllers/tts_controller.dart';
import '../services/audio_player_backend.dart';
import '../services/engine_telemetry_tracker.dart';
import '../services/router_telemetry_service.dart';
import '../services/speech_service.dart';
import '../services/tts_asset_manager.dart';
import '../src/rust/engine.dart';
import '../theme/onas_theme.dart';
import '../widgets/prerender_queue_card.dart';
import 'poc_home_screen.dart';

/// Engine & Settings workspace organizing production user preferences
/// (reading appearance, voice & offline model, asset pack, collapsible
/// advanced performance/audio settings) ahead of 7-tap Developer Mode tools.
class VoicesEngineScreen extends StatefulWidget {
  const VoicesEngineScreen({
    super.key,
    required this.ttsController,
    required this.themeController,
    required this.playerController,
    this.preRenderQueueController,
    this.routerTelemetryService,
    this.supportsViPocketLocalEngine,
    this.isMobilePlatform,
    this.initialDeveloperMode = false,
  });

  final TtsController ttsController;
  final ThemeController themeController;
  final PlayerController playerController;
  final PreRenderQueueController? preRenderQueueController;
  final RouterTelemetryService? routerTelemetryService;
  final bool? supportsViPocketLocalEngine;
  final bool? isMobilePlatform;
  final bool initialDeveloperMode;

  @override
  State<VoicesEngineScreen> createState() => _VoicesEngineScreenState();
}

class _VoicesEngineScreenState extends State<VoicesEngineScreen> {
  late bool _developerMode;
  int _versionTapCount = 0;
  String? _appVersion;

  @override
  void initState() {
    super.initState();
    _developerMode = widget.initialDeveloperMode;
    _loadAppVersion();
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted || info.version.isEmpty) return;
      final formatted = info.buildNumber.isNotEmpty
          ? 'v${info.version}+${info.buildNumber}'
          : 'v${info.version}';
      setState(() => _appVersion = formatted);
    } catch (_) {
      // Widget tests without a mocked PackageInfo channel keep the fallback label.
    }
  }

  void _handleVersionTap() {
    setState(() {
      _versionTapCount++;
      if (_versionTapCount >= 7) {
        _versionTapCount = 0;
        _developerMode = !_developerMode;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                _developerMode
                    ? 'Đã bật chế độ nhà phát triển'
                    : 'Đã tắt chế độ nhà phát triển',
              ),
              duration: const Duration(seconds: 2),
            ),
          );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    final isMobile =
        widget.isMobilePlatform ??
        (widget.supportsViPocketLocalEngine != null
            ? false
            : widget.ttsController.isMobilePlatform);
    final queue = widget.preRenderQueueController;

    return ListView(
      key: const PageStorageKey<String>('voices_engine_list'),
      padding: const EdgeInsets.all(16),
      children: [
        Semantics(
          header: true,
          child: Text(
            'Engine & Cài đặt',
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 12),
        _ReadingAppearanceCard(
          themeController: widget.themeController,
          palette: palette,
        ),
        const SizedBox(height: 12),
        ListenableBuilder(
          listenable: widget.ttsController,
          builder: (context, _) => _LocalEngineCard(
            ttsController: widget.ttsController,
            palette: palette,
            isMobile: isMobile,
          ),
        ),
        const SizedBox(height: 12),
        _OfflineAssetDownloadCard(ttsController: widget.ttsController),
        if (queue != null)
          ListenableBuilder(
            listenable: queue,
            builder: (context, _) {
              if (!queue.isActive) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 12),
                child: PreRenderQueueCard(queue: queue, palette: palette),
              );
            },
          ),
        const SizedBox(height: 12),
        _AdvancedSettingsCard(
          ttsController: widget.ttsController,
          playerController: widget.playerController,
          palette: palette,
          isMobile: isMobile,
        ),
        const SizedBox(height: 12),
        _AppInfoCard(
          palette: palette,
          appVersion: _appVersion,
          developerMode: _developerMode,
          onVersionTap: _handleVersionTap,
        ),
        if (_developerMode) ...[
          const SizedBox(height: 16),
          Semantics(
            header: true,
            child: Text(
              'CÔNG CỤ NHÀ PHÁT TRIỂN (DEBUG)',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: palette.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 8),
          _EngineTelemetryCard(
            ttsController: widget.ttsController,
            palette: palette,
          ),
          if (widget.routerTelemetryService != null) ...[
            const SizedBox(height: 12),
            _RouterTelemetryCard(
              service: widget.routerTelemetryService!,
              palette: palette,
            ),
          ],
          const SizedBox(height: 12),
          PocHomeBody(controller: widget.ttsController),
        ],
      ],
    );
  }
}

class _ReadingAppearanceCard extends StatelessWidget {
  const _ReadingAppearanceCard({
    required this.themeController,
    required this.palette,
  });

  final ThemeController themeController;
  final OnasPalette palette;

  @override
  Widget build(BuildContext context) {
    return Card(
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
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final useWrap =
                            constraints.maxWidth < 400 ||
                            MediaQuery.textScalerOf(context).scale(1.0) > 1.3;
                        if (useWrap) {
                          return Wrap(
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
                          );
                        }
                        return SingleChildScrollView(
                          key: const PageStorageKey<String>(
                            'computeBackendScroll',
                          ),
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
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    Semantics(
                      header: true,
                      child: Text(
                        'KIỂU CHỮ ĐỌC',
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
                      children: ReaderFontFamily.values
                          .map(
                            (family) => ChoiceChip(
                              key: Key('settingsFontFamilyChip_${family.name}'),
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
                              materialTapTargetSize:
                                  MaterialTapTargetSize.padded,
                              selected:
                                  themeController.readerFontFamily == family,
                              onSelected: (_) =>
                                  themeController.setReaderFontFamily(family),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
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
  bool _showMirrorOptions = false;

  @override
  void initState() {
    super.initState();
    _baseUrlCtrl = TextEditingController(
      text: widget.ttsController.assetManager.baseUrl,
    );
    _showMirrorOptions = _baseUrlCtrl.text.trim().isNotEmpty;
  }

  @override
  void dispose() {
    _baseUrlCtrl.dispose();
    super.dispose();
  }

  String _formatMb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    final manager = widget.ttsController.assetManager;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ListenableBuilder(
          listenable: Listenable.merge([widget.ttsController, manager]),
          builder: (context, _) {
            final phase = manager.phase;
            final isBusy = manager.isDownloading;
            final isReady = manager.isReady;
            final activeExpectedBytes = isBusy
                ? manager.totalBytes
                : TtsAssetManifest.entriesForEngine(
                    widget.ttsController.localEngine,
                  ).fold<int>(0, (sum, e) => sum + e.expectedBytes);
            final totalMb = _formatMb(activeExpectedBytes);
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
                statusText = 'Đã tạm dừng ($downloadedMb / $totalMb MB)';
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
                if (isBusy || phase == TtsAssetDownloadPhase.cancelled) ...[
                  const SizedBox(height: 10),
                  LinearProgressIndicator(
                    key: const Key('assetDownloadProgressBar'),
                    semanticsLabel: 'Tiến độ tải gói giọng đọc',
                    value: phase == TtsAssetDownloadPhase.verifying
                        ? null
                        : manager.progress,
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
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
                    TextButton.icon(
                      key: const Key('toggleMirrorUrlBtn'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => setState(
                        () => _showMirrorOptions = !_showMirrorOptions,
                      ),
                      icon: Icon(
                        _showMirrorOptions
                            ? Icons.expand_less_rounded
                            : Icons.tune_rounded,
                        size: 18,
                      ),
                      label: const Text('Tùy chọn nguồn tải'),
                    ),
                  ],
                ),
                if (_showMirrorOptions) ...[
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('assetBaseUrlField'),
                    controller: _baseUrlCtrl,
                    enabled: !isBusy,
                    decoration: const InputDecoration(
                      labelText:
                          'Mirror URL tùy chỉnh (để trống = nguồn chuẩn)',
                      hintText: 'http://192.168.x.x:8080',
                      isDense: true,
                      constraints: BoxConstraints(minHeight: 48),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: manager.setBaseUrl,
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _LocalEngineCard extends StatelessWidget {
  const _LocalEngineCard({
    required this.ttsController,
    required this.palette,
    required this.isMobile,
  });

  final TtsController ttsController;
  final OnasPalette palette;
  final bool isMobile;

  static String _engineChipLabel(LocalTtsEngineKind engine) => switch (engine) {
    LocalTtsEngineKind.vieNeuV3Turbo => 'VieNeu v3 Turbo (48 kHz)',
    LocalTtsEngineKind.viPocketV1 => 'ViPocket-TTS v1 (24 kHz)',
    LocalTtsEngineKind.viPocketV2 => 'ViPocket-TTS v2 (24 kHz)',
  };

  static String _viPocketV2VoiceLabel(String voiceId) => switch (voiceId) {
    'thien_tam_duc' => 'Thiền Tâm Đức (Nam)',
    _ => 'Ngọc Huyền (Nữ)',
  };

  @override
  Widget build(BuildContext context) {
    final activeEngine = ttsController.localEngine;
    final scales = ttsController.viPocketScales;
    final allowedEngines = isMobile
        ? const <LocalTtsEngineKind>[
            LocalTtsEngineKind.viPocketV1,
            LocalTtsEngineKind.viPocketV2,
          ]
        : LocalTtsEngineKind.values;
    final isViPocket =
        activeEngine == LocalTtsEngineKind.viPocketV1 ||
        activeEngine == LocalTtsEngineKind.viPocketV2;

    return Card(
      key: const Key('localEngineSelectorCard'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                'ENGINE OFFLINE',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: palette.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) => Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final engine in allowedEngines)
                    ChoiceChip(
                      key: Key('localEngineChip_${engine.name}'),
                      label: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: (constraints.maxWidth - 48).clamp(
                            120.0,
                            double.infinity,
                          ),
                        ),
                        child: Text(_engineChipLabel(engine), softWrap: true),
                      ),
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      selected: activeEngine == engine,
                      onSelected: ttsController.isBusy
                          ? null
                          : (_) => ttsController.setLocalEngine(engine),
                    ),
                ],
              ),
            ),
            if (activeEngine == LocalTtsEngineKind.viPocketV2) ...[
              const SizedBox(height: 14),
              Semantics(
                header: true,
                child: Text(
                  'GIỌNG ĐỌC VIPOCKET-TTS V2',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: palette.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final voice in ttsController.availableLocalVoices)
                    ChoiceChip(
                      key: Key('localVoiceChip_$voice'),
                      label: Text(_viPocketV2VoiceLabel(voice)),
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      selected: ttsController.localVoice == voice,
                      onSelected: ttsController.isBusy
                          ? null
                          : (_) => ttsController.setLocalVoice(voice),
                    ),
                ],
              ),
            ],
            if (isViPocket) ...[
              const SizedBox(height: 14),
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
                        activeEngine == LocalTtsEngineKind.viPocketV2
                            ? 'THAM SỐ VIPOCKET-TTS V2'
                            : 'THAM SỐ VIPOCKET-TTS V1',
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: palette.primary,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                    TextButton.icon(
                      key: const Key('resetViPocketScalesButton'),
                      onPressed: ttsController.isBusy
                          ? null
                          : ttsController.resetViPocketScales,
                      icon: const Icon(Icons.restart_alt_rounded, size: 18),
                      label: const Text('Mặc định'),
                    ),
                  ],
                ),
              ),
              _ScaleSliderRow(
                sliderKey: const Key('viPocketNoiseScaleSlider'),
                label: 'Noise scale (độ biến thiên)',
                value: scales.noiseScale,
                min: 0.0,
                max: 1.5,
                divisions: 30,
                enabled: !ttsController.isBusy,
                onChanged: (v) =>
                    ttsController.setViPocketScales(noiseScale: v),
              ),
              _ScaleSliderRow(
                sliderKey: const Key('viPocketNoiseScaleWSlider'),
                label: 'Noise scale W (nhịp điệu)',
                value: scales.noiseScaleW,
                min: 0.0,
                max: 1.5,
                divisions: 30,
                enabled: !ttsController.isBusy,
                onChanged: (v) =>
                    ttsController.setViPocketScales(noiseScaleW: v),
              ),
            ],
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const Key('previewVoiceSampleBtn'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: ttsController.canStop
                  ? ttsController.stop
                  : (ttsController.canSpeak
                        ? () => ttsController.speak(
                            'Xin chào, đây là giọng đọc thử nghiệm của Onas Audio.',
                          )
                        : null),
              icon: Icon(
                ttsController.canStop
                    ? Icons.stop_rounded
                    : Icons.volume_up_rounded,
              ),
              label: Text(
                ttsController.canStop ? 'Dừng nghe thử' : 'Nghe thử giọng',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScaleSliderRow extends StatelessWidget {
  const _ScaleSliderRow({
    required this.sliderKey,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.enabled,
    required this.onChanged,
  });

  final Key sliderKey;
  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final bool enabled;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final clamped = value.clamp(min, max).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              Text(
                clamped.toStringAsFixed(3),
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ],
          ),
        ),
        Semantics(
          label: label,
          child: Slider(
            key: sliderKey,
            value: clamped,
            min: min,
            max: max,
            divisions: divisions,
            semanticFormatterCallback: (val) => val.toStringAsFixed(3),
            onChanged: enabled ? onChanged : null,
          ),
        ),
      ],
    );
  }
}

class _AdvancedSettingsCard extends StatelessWidget {
  const _AdvancedSettingsCard({
    required this.ttsController,
    required this.playerController,
    required this.palette,
    required this.isMobile,
  });

  final TtsController ttsController;
  final PlayerController playerController;
  final OnasPalette palette;
  final bool isMobile;

  @override
  Widget build(BuildContext context) {
    final specs = ttsController.deviceSpecs;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: PageStorage(
        bucket: PageStorageBucket(),
        child: ExpansionTile(
          key: const Key('advancedSettingsTile'),
          initiallyExpanded: false,
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          title: Semantics(
            header: true,
            child: Text(
              'HIỆU NĂNG & NÂNG CAO',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: palette.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          subtitle: Text(
            'Chiến lược phát, backend âm thanh, số luồng CPU',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: palette.primary),
          ),
          children: [
            ListenableBuilder(
              listenable: Listenable.merge([
                ttsController,
                ttsController.telemetryTracker,
                playerController,
              ]),
              builder: (context, _) {
                final tracker = ttsController.telemetryTracker;
                final status = ttsController.engineStatus;
                final fallbackReason = status.backendFallbackReason;
                final isFallbackCpu =
                    fallbackReason != null && fallbackReason.isNotEmpty;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        'CHẾ ĐỘ PHÁT SÁCH NÓI',
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: palette.primary,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final useWrap =
                            constraints.maxWidth < 400 ||
                            MediaQuery.textScalerOf(context).scale(1.0) > 1.3;
                        if (useWrap) {
                          return Wrap(
                            key: const Key('synthesisPolicyToggle'),
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final p in PlaybackSynthesisPolicy.values)
                                ChoiceChip(
                                  label: Text(p.label),
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.padded,
                                  selected: tracker.policy == p,
                                  onSelected: (_) => tracker.setPolicy(p),
                                ),
                            ],
                          );
                        }
                        return SingleChildScrollView(
                          key: const PageStorageKey<String>(
                            'synthesisPolicyScroll',
                          ),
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
                        );
                      },
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Tự động: <0.85x phát ngay · 0.85–1.3x đệm sâu · >=1.3x tạo trước',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: palette.primary),
                    ),
                    const SizedBox(height: 14),
                    Semantics(
                      header: true,
                      child: Text(
                        'BACKEND PHÁT ÂM THANH',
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
                      children: AudioPlayerEngine.values
                          .map(
                            (engine) => ChoiceChip(
                              label: Text(engine.label),
                              materialTapTargetSize:
                                  MaterialTapTargetSize.padded,
                              selected:
                                  playerController.audioPlayerEngine == engine,
                              onSelected: (_) =>
                                  playerController.setAudioPlayerEngine(engine),
                            ),
                          )
                          .toList(),
                    ),
                    const SizedBox(height: 14),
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
                    if (!isMobile) ...[
                      const SizedBox(height: 12),
                      Semantics(
                        header: true,
                        child: Text(
                          'BACKEND TÍNH TOÁN (TTS)',
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: palette.primary,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final useWrap =
                              constraints.maxWidth < 400 ||
                              MediaQuery.textScalerOf(context).scale(1.0) > 1.3;
                          if (useWrap) {
                            return Wrap(
                              key: const Key('computeBackendToggle'),
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ChoiceChip(
                                  label: const Text('CPU'),
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.padded,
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
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.padded,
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
                            );
                          }
                          return SingleChildScrollView(
                            key: const PageStorageKey<String>(
                              'computeBackendScroll',
                            ),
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
                                        ttsController.setComputeBackend(
                                          selected.first,
                                        );
                                      }
                                    },
                            ),
                          );
                        },
                      ),
                      if (isFallbackCpu) ...[
                        const SizedBox(height: 6),
                        Semantics(
                          container: true,
                          liveRegion: true,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ExcludeSemantics(
                                child: Icon(
                                  Icons.warning_amber_rounded,
                                  size: 16,
                                  color: palette.warning,
                                ),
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
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _AppInfoCard extends StatelessWidget {
  const _AppInfoCard({
    required this.palette,
    required this.appVersion,
    required this.developerMode,
    required this.onVersionTap,
  });

  final OnasPalette palette;
  final String? appVersion;
  final bool developerMode;
  final VoidCallback onVersionTap;

  @override
  Widget build(BuildContext context) {
    final titleText = appVersion == null
        ? 'Onas Audio · Phiên bản'
        : 'Onas Audio · Phiên bản $appVersion';
    return Card(
      child: ListTile(
        key: const Key('appVersionTile'),
        minTileHeight: 48,
        onTap: onVersionTap,
        leading: const Icon(Icons.info_outline_rounded),
        title: Text(titleText),
        subtitle: Text(
          developerMode
              ? 'Chế độ nhà phát triển đang bật (nhấn 7 lần để tắt)'
              : 'Ứng dụng Sách Nói offline trên thiết bị',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: palette.primary),
        ),
      ),
    );
  }
}

class _RouterTelemetryCard extends StatelessWidget {
  const _RouterTelemetryCard({required this.service, required this.palette});

  final RouterTelemetryService service;
  final OnasPalette palette;

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final enabled = service.enabled;
        final error = service.lastError;
        final path = service.directoryPath;
        final status = enabled
            ? 'Đang ghi · ${service.segmentCount} tệp · ${_formatBytes(service.totalBytes)}'
            : 'Đang tắt';
        return Card(
          key: const Key('routerTelemetryCard'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'ROUTER TELEMETRY (CỤC BỘ)',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: palette.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                SwitchListTile(
                  key: const Key('routerTelemetryToggle'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ghi telemetry router'),
                  subtitle: const Text(
                    'Lưu JSONL v:1 vào bộ nhớ thiết bị, không gửi qua mạng',
                  ),
                  value: enabled,
                  onChanged: (value) => unawaited(service.setEnabled(value)),
                ),
                Text(
                  status,
                  key: const Key('routerTelemetryStatus'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: enabled ? palette.secondary : palette.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (path.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Thư mục: $path',
                    key: const Key('routerTelemetryPath'),
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: palette.primary),
                  ),
                ],
                if (error != null) ...[
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 16,
                        color: palette.errorText,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Lỗi ghi: $error',
                          key: const Key('routerTelemetryError'),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: palette.errorText),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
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
          'onnx_cpu' || 'onnx' => 'ONNX CPU',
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
                        onPressed: tracker.sampleCount > 0
                            ? tracker.reset
                            : null,
                        child: const Text('Đặt lại số đo'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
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
                                color: isGpu
                                    ? palette.secondary
                                    : palette.primary,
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
                      ttsController.localEngine ==
                              LocalTtsEngineKind.vieNeuV3Turbo
                          ? 'audio.cpp ${status.buildVersion} · ${status.threads} luồng'
                          : 'ONNX Runtime · ${ttsController.activeSampleRate ~/ 1000} kHz · ${status.threads} luồng',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: palette.primary),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final textScale = MediaQuery.textScalerOf(context)
                        .scale(1.0)
                        .clamp(1.0, 3.0);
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
            Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: widget.palette.primary) ??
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
    final card = Container(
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
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: palette.primary, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: OnasTheme.tabular(
              Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700) ??
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: subtitleColor),
          ),
        ],
      ),
    );
    if (value == '—') {
      return Semantics(
        container: true,
        label: '$label: $subtitle',
        child: ExcludeSemantics(child: card),
      );
    }
    return MergeSemantics(child: card);
  }
}
