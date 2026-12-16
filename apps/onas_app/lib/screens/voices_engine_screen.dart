import 'dart:io';

import 'package:flutter/material.dart';

import '../controllers/player_controller.dart';
import '../controllers/prerender_queue_controller.dart';
import '../controllers/tts_controller.dart';
import '../services/audio_player_backend.dart';
import '../services/engine_telemetry_tracker.dart';
import '../services/openai_remote_tts_client.dart';
import '../services/speech_service.dart';
import '../services/tts_asset_manager.dart';
import '../src/rust/engine.dart';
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
    this.supportsViPocketLocalEngine,
  });

  final TtsController ttsController;
  final ThemeController themeController;
  final PlayerController playerController;
  final PreRenderQueueController? preRenderQueueController;
  final bool? supportsViPocketLocalEngine;

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    final showViPocketLocalEngine =
        supportsViPocketLocalEngine ?? (Platform.isWindows || Platform.isAndroid);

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
        const SizedBox(height: 8),
        ListenableBuilder(
          listenable: ttsController,
          builder: (context, _) {
            if (ttsController.isRemoteMode) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _TtsProviderCard(
                    ttsController: ttsController,
                    palette: palette,
                  ),
                  const SizedBox(height: 8),
                  _RemoteOpenAiConfigCard(
                    ttsController: ttsController,
                    palette: palette,
                  ),
                ],
              );
            }
            return _EngineTelemetryCard(
              ttsController: ttsController,
              palette: palette,
            );
          },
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
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final useWrap =
                                constraints.maxWidth < 400 ||
                                MediaQuery.textScalerOf(context).scale(1.0) >
                                    1.3;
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
                                      selected:
                                          themeController.themeMode == opt.$1,
                                      onSelected: (_) =>
                                          themeController.setThemeMode(opt.$1),
                                    ),
                                ],
                              );
                            }
                            return SingleChildScrollView(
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
                  listenable: Listenable.merge([playerController, ttsController]),
                  builder: (context, _) {
                    final isRemote = ttsController.isRemoteMode;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: AudioPlayerEngine.values
                              .map(
                                (engine) => ChoiceChip(
                                  label: Text(engine.label),
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.padded,
                                  selected: isRemote
                                      ? engine == AudioPlayerEngine.soloud
                                      : playerController.audioPlayerEngine ==
                                            engine,
                                  onSelected: isRemote
                                      ? null
                                      : (_) => playerController
                                            .setAudioPlayerEngine(engine),
                                ),
                              )
                              .toList(),
                        ),
                        if (isRemote) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Chế độ Online tự động dùng SoLoud để phát PCM streaming trực tiếp.',
                            key: const Key('remoteSoloudRoutingHint'),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: palette.primary),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        ListenableBuilder(
          listenable: ttsController,
          builder: (context, _) {
            if (ttsController.isRemoteMode) {
              return const SizedBox.shrink();
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showViPocketLocalEngine) ...[
                  const SizedBox(height: 16),
                  _LocalEngineCard(
                    ttsController: ttsController,
                    palette: palette,
                  ),
                ],
                const SizedBox(height: 16),
                _OfflineAssetDownloadCard(ttsController: ttsController),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        PocHomeBody(controller: ttsController),
      ],
    );
  }
}

class _TtsProviderSelector extends StatelessWidget {
  const _TtsProviderSelector({
    required this.ttsController,
    required this.palette,
  });

  final TtsController ttsController;
  final OnasPalette palette;

  @override
  Widget build(BuildContext context) {
    final mode = ttsController.providerMode;
    return LayoutBuilder(
      builder: (context, constraints) {
        final useWrap =
            constraints.maxWidth < 400 ||
            MediaQuery.textScalerOf(context).scale(1.0) > 1.3;
        if (useWrap) {
          return Wrap(
            key: const Key('ttsProviderModeToggle'),
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final opt in TtsProviderMode.values)
                ChoiceChip(
                  label: Text(opt.label),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  selected: mode == opt,
                  onSelected: (_) => ttsController.setProviderMode(opt),
                ),
            ],
          );
        }
        return SegmentedButton<TtsProviderMode>(
          key: const Key('ttsProviderModeToggle'),
          segments: const [
            ButtonSegment(
              value: TtsProviderMode.local,
              icon: Icon(Icons.memory_rounded),
              label: Text('Offline (Local)'),
            ),
            ButtonSegment(
              value: TtsProviderMode.remoteOpenAi,
              icon: Icon(Icons.cloud_outlined),
              label: Text('Online (OpenAI API)'),
            ),
          ],
          selected: {mode},
          onSelectionChanged: (selected) {
            if (selected.isNotEmpty) {
              ttsController.setProviderMode(selected.first);
            }
          },
        );
      },
    );
  }
}

class _TtsProviderCard extends StatelessWidget {
  const _TtsProviderCard({
    required this.ttsController,
    required this.palette,
  });

  final TtsController ttsController;
  final OnasPalette palette;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('ttsProviderCard'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                'NGUỒN TỔNG HỢP GIỌNG ĐỌC (TTS)',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: palette.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 8),
            _TtsProviderSelector(
              ttsController: ttsController,
              palette: palette,
            ),
            const SizedBox(height: 6),
            Text(
              'Streaming raw PCM qua SoLoud · Không nạp model offline vào RAM (phù hợp máy yếu).',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: palette.primary),
            ),
          ],
        ),
      ),
    );
  }
}

class _RemoteOpenAiConfigCard extends StatefulWidget {
  const _RemoteOpenAiConfigCard({
    required this.ttsController,
    required this.palette,
  });

  final TtsController ttsController;
  final OnasPalette palette;

  @override
  State<_RemoteOpenAiConfigCard> createState() =>
      _RemoteOpenAiConfigCardState();
}

class _RemoteOpenAiConfigCardState extends State<_RemoteOpenAiConfigCard> {
  late final TextEditingController _baseUrlCtrl;
  late final TextEditingController _apiKeyCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _voiceCtrl;
  bool _obscureApiKey = true;

  @override
  void initState() {
    super.initState();
    final cfg = widget.ttsController.remoteConfig;
    _baseUrlCtrl = TextEditingController(text: cfg.baseUrl);
    _apiKeyCtrl = TextEditingController(text: cfg.apiKey);
    _modelCtrl = TextEditingController(text: cfg.model);
    _voiceCtrl = TextEditingController(text: cfg.voice);
    widget.ttsController.addListener(_syncFromController);
  }

  void _syncFromController() {
    final cfg = widget.ttsController.remoteConfig;
    if (_baseUrlCtrl.text != cfg.baseUrl && cfg.baseUrl.isNotEmpty) {
      _baseUrlCtrl.text = cfg.baseUrl;
    }
    if (_modelCtrl.text != cfg.model) {
      _modelCtrl.text = cfg.model;
    }
    if (_voiceCtrl.text != cfg.voice) {
      _voiceCtrl.text = cfg.voice;
    }
  }

  @override
  void dispose() {
    widget.ttsController.removeListener(_syncFromController);
    _baseUrlCtrl.dispose();
    _apiKeyCtrl.dispose();
    _modelCtrl.dispose();
    _voiceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final ctrl = widget.ttsController;

    return Card(
      key: const Key('remoteOpenAiConfigCard'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ListenableBuilder(
          listenable: ctrl,
          builder: (context, _) {
            final cfg = ctrl.remoteConfig;
            final isFetching = ctrl.isFetchingRemoteCatalog;
            final models = cfg.cachedModels;
            final voices = cfg.cachedVoices;
            final selectedModel = models.contains(cfg.model) ? cfg.model : null;
            final selectedVoice = voices.any((v) => v.id == cfg.voice)
                ? cfg.voice
                : null;
            final errText = ctrl.remoteDiscoveryError;
            final statusMsg = ctrl.remoteStatusMessage;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'CẤU HÌNH ENDPOINT OPENAI-COMPATIBLE',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: palette.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('remoteBaseUrlField'),
                  controller: _baseUrlCtrl,
                  enabled: !isFetching,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Base URL (ví dụ https://api.example.com)',
                    hintText: 'https://api.example.com',
                    isDense: true,
                    constraints: BoxConstraints(minHeight: 48),
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (val) => ctrl.updateRemoteConfig(
                    cfg.copyWith(baseUrl: val.trim()),
                    notifyVoiceChange: true,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('remoteApiKeyField'),
                  controller: _apiKeyCtrl,
                  enabled: !isFetching,
                  obscureText: _obscureApiKey,
                  decoration: InputDecoration(
                    labelText: 'API Key (tùy chọn)',
                    hintText: 'Để trống nếu server không yêu cầu',
                    isDense: true,
                    constraints: const BoxConstraints(minHeight: 48),
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      key: const Key('toggleApiKeyVisibilityBtn'),
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      tooltip: _obscureApiKey ? 'Hiện API Key' : 'Ẩn API Key',
                      onPressed: () =>
                          setState(() => _obscureApiKey = !_obscureApiKey),
                      icon: Icon(
                        _obscureApiKey
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                  onChanged: (val) => ctrl.updateRemoteConfig(
                    cfg.copyWith(apiKey: val.trim()),
                  ),
                ),
                const SizedBox(height: 12),
                Semantics(
                  label: 'Tần số mẫu PCM',
                  child: DropdownButtonFormField<int>(
                    key: const Key('remoteSampleRateDropdown'),
                    initialValue: kRemoteTtsSampleRates.contains(cfg.sampleRate)
                        ? cfg.sampleRate
                        : 24000,
                    isExpanded: true,
                    itemHeight: null,
                    decoration: const InputDecoration(
                      labelText: 'Tần số mẫu PCM (Sample Rate)',
                      isDense: true,
                      constraints: BoxConstraints(minHeight: 48),
                      border: OutlineInputBorder(),
                    ),
                    items: kRemoteTtsSampleRates
                        .map(
                          (rate) => DropdownMenuItem<int>(
                            value: rate,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  rate == 24000
                                      ? '$rate Hz (Mặc định chuẩn OpenAI)'
                                      : '$rate Hz',
                                ),
                              ),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: isFetching
                        ? null
                        : (rate) {
                            if (rate != null) {
                              ctrl.updateRemoteConfig(
                                cfg.copyWith(sampleRate: rate),
                              );
                            }
                          },
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const Key('fetchRemoteCatalogBtn'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: isFetching ? null : ctrl.fetchRemoteCatalog,
                  icon: isFetching
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync_rounded),
                  label: Text(
                    isFetching
                        ? 'Đang tải Model & Giọng...'
                        : 'Kiểm tra & Tải Model / Giọng',
                  ),
                ),
                if (errText != null || statusMsg != null) ...[
                  const SizedBox(height: 10),
                  Semantics(
                    container: true,
                    liveRegion: true,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ExcludeSemantics(
                          child: Icon(
                            errText != null
                                ? Icons.error_outline_rounded
                                : Icons.check_circle_outline_rounded,
                            size: 18,
                            color: errText != null
                                ? palette.errorText
                                : palette.success,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            errText ?? statusMsg!,
                            key: const Key('remoteCatalogStatusText'),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: errText != null
                                      ? palette.errorText
                                      : palette.success,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                if (models.isNotEmpty)
                  Semantics(
                    label: 'Model TTS',
                    child: DropdownButtonFormField<String>(
                      key: const Key('remoteModelDropdown'),
                      initialValue: selectedModel,
                      hint: const Text('Chọn model TTS'),
                      isExpanded: true,
                      itemHeight: null,
                      decoration: const InputDecoration(
                        labelText: 'Model TTS',
                        isDense: true,
                        constraints: BoxConstraints(minHeight: 48),
                        border: OutlineInputBorder(),
                      ),
                      items: models
                          .map(
                            (m) => DropdownMenuItem<String>(
                              value: m,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 48),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(m),
                                ),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: isFetching
                          ? null
                          : (val) {
                              if (val != null) {
                                ctrl.updateRemoteConfig(
                                  cfg.copyWith(model: val),
                                  notifyVoiceChange: true,
                                );
                              }
                            },
                    ),
                  )
                else
                  TextField(
                    key: const Key('remoteModelField'),
                    controller: _modelCtrl,
                    enabled: !isFetching,
                    decoration: const InputDecoration(
                      labelText: 'Model TTS (nhập tay hoặc bấm Tải)',
                      hintText: 'vieneu-v3-turbo / tts-1',
                      isDense: true,
                      constraints: BoxConstraints(minHeight: 48),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (val) => ctrl.updateRemoteConfig(
                      cfg.copyWith(model: val.trim()),
                      notifyVoiceChange: true,
                    ),
                  ),
                const SizedBox(height: 12),
                if (voices.isNotEmpty)
                  Semantics(
                    label: 'Giọng đọc',
                    child: DropdownButtonFormField<String>(
                      key: const Key('remoteVoiceDropdown'),
                      initialValue: selectedVoice,
                      hint: const Text('Chọn giọng đọc'),
                      isExpanded: true,
                      itemHeight: null,
                      decoration: const InputDecoration(
                        labelText: 'Giọng đọc (Voice)',
                        isDense: true,
                        constraints: BoxConstraints(minHeight: 48),
                        border: OutlineInputBorder(),
                      ),
                      items: voices
                          .map(
                            (v) => DropdownMenuItem<String>(
                              value: v.id,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 48),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(v.displayLabel),
                                ),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: isFetching
                          ? null
                          : (val) {
                              if (val != null) {
                                ctrl.updateRemoteConfig(
                                  cfg.copyWith(voice: val),
                                  notifyVoiceChange: true,
                                );
                              }
                            },
                    ),
                  )
                else
                  TextField(
                    key: const Key('remoteVoiceField'),
                    controller: _voiceCtrl,
                    enabled: !isFetching,
                    decoration: const InputDecoration(
                      labelText: 'Giọng đọc (Voice ID, tùy chọn)',
                      hintText: 'ngoc_huyen / alloy',
                      isDense: true,
                      constraints: BoxConstraints(minHeight: 48),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (val) => ctrl.updateRemoteConfig(
                      cfg.copyWith(voice: val.trim()),
                      notifyVoiceChange: true,
                    ),
                  ),
              ],
            );
          },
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

class _LocalEngineCard extends StatelessWidget {
  const _LocalEngineCard({
    required this.ttsController,
    required this.palette,
  });

  final TtsController ttsController;
  final OnasPalette palette;

  static String _engineChipLabel(LocalTtsEngineKind engine) => switch (engine) {
    LocalTtsEngineKind.vieNeuV3Turbo => 'VieNeu v3 Turbo (48 kHz)',
    LocalTtsEngineKind.viPocketV1 => 'ViPocket-TTS v1 (24 kHz)',
  };

  @override
  Widget build(BuildContext context) {
    final activeEngine = ttsController.localEngine;
    final scales = ttsController.viPocketScales;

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
                  for (final engine in LocalTtsEngineKind.values)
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
            if (activeEngine == LocalTtsEngineKind.viPocketV1) ...[
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'THAM SỐ VIPOCKET-TTS V1',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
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
              _ScaleSliderRow(
                sliderKey: const Key('viPocketNoiseScaleSlider'),
                label: 'Noise scale (độ biến thiên)',
                value: scales.noiseScale,
                min: 0.0,
                max: 1.5,
                divisions: 30,
                enabled: !ttsController.isBusy,
                onChanged: (v) => ttsController.setViPocketScales(noiseScale: v),
              ),
              _ScaleSliderRow(
                sliderKey: const Key('viPocketLengthScaleSlider'),
                label: 'Length scale (độ dài / chậm)',
                value: scales.lengthScale,
                min: 0.5,
                max: 2.0,
                divisions: 30,
                enabled: !ttsController.isBusy,
                onChanged: (v) => ttsController.setViPocketScales(lengthScale: v),
              ),
              _ScaleSliderRow(
                sliderKey: const Key('viPocketNoiseScaleWSlider'),
                label: 'Noise scale W (nhịp điệu)',
                value: scales.noiseScaleW,
                min: 0.0,
                max: 1.5,
                divisions: 30,
                enabled: !ttsController.isBusy,
                onChanged: (v) => ttsController.setViPocketScales(noiseScaleW: v),
              ),
            ],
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
        Row(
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
        Semantics(
          label: label,
          value: clamped.toStringAsFixed(3),
          child: Slider(
            key: sliderKey,
            value: clamped,
            min: min,
            max: max,
            divisions: divisions,
            onChanged: enabled ? onChanged : null,
          ),
        ),
      ],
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
                        onPressed:
                            tracker.sampleCount > 0 ? tracker.reset : null,
                        child: const Text('Đặt lại số đo'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Semantics(
                  container: true,
                  label: 'Nguồn tổng hợp giọng đọc (TTS)',
                  child: _TtsProviderSelector(
                    ttsController: ttsController,
                    palette: palette,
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
                      ttsController.localEngine ==
                              LocalTtsEngineKind.vieNeuV3Turbo
                          ? 'audio.cpp ${status.buildVersion} · ${status.threads} luồng'
                          : 'ONNX Runtime · ${ttsController.activeSampleRate ~/ 1000} kHz · ${status.threads} luồng',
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
                const SizedBox(height: 8),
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
                      );
                    }
                    return SingleChildScrollView(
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
                const SizedBox(height: 8),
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
                const SizedBox(height: 8),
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
                const SizedBox(height: 8),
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
