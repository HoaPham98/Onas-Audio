import 'package:flutter/material.dart';

import '../controllers/player_controller.dart';
import '../controllers/tts_controller.dart';
import '../services/audio_player_backend.dart';
import '../services/tts_asset_manager.dart';
import '../theme/onas_theme.dart';
import 'poc_home_screen.dart';

/// Voices, Theme, and Offline Engine Manager workspace integrating [TtsController]
/// diagnostics alongside theme and voice preset preferences.
class VoicesEngineScreen extends StatelessWidget {
  const VoicesEngineScreen({
    super.key,
    required this.ttsController,
    required this.themeController,
    required this.playerController,
  });

  final TtsController ttsController;
  final ThemeController themeController;
  final PlayerController playerController;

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
            'Giọng đọc & Engine Offline',
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 12),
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
                        Semantics(
                          container: true,
                          explicitChildNodes: true,
                          label: 'Chế độ giao diện đọc',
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
                    'GIỌNG ĐỌC MẶC ĐỊNH',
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
                    return Semantics(
                      container: true,
                      explicitChildNodes: true,
                      label: 'Chọn giọng đọc mặc định',
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: kOnasVoicePresets
                            .map(
                              (voice) => ChoiceChip(
                                label: Text(voice),
                                materialTapTargetSize:
                                    MaterialTapTargetSize.padded,
                                selected:
                                    playerController.selectedVoice == voice,
                                onSelected: (_) =>
                                    playerController.setVoice(voice),
                              ),
                            )
                            .toList(),
                      ),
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
                    return Semantics(
                      container: true,
                      explicitChildNodes: true,
                      label: 'Chọn backend phát âm thanh',
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: AudioPlayerEngine.values
                            .map(
                              (engine) => ChoiceChip(
                                label: Text(engine.label),
                                materialTapTargetSize:
                                    MaterialTapTargetSize.padded,
                                selected:
                                    playerController.audioPlayerEngine ==
                                    engine,
                                onSelected: (_) => playerController
                                    .setAudioPlayerEngine(engine),
                              ),
                            )
                            .toList(),
                      ),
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
                Text(
                  statusText,
                  key: const Key('assetDownloadStatusText'),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: phase == TtsAssetDownloadPhase.error
                        ? Theme.of(context).colorScheme.error
                        : null,
                  ),
                ),
                if (isBusy ||
                    phase == TtsAssetDownloadPhase.cancelled) ...[
                  const SizedBox(height: 10),
                  LinearProgressIndicator(
                    key: const Key('assetDownloadProgressBar'),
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
