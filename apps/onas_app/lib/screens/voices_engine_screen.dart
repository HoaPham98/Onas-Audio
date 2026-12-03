import 'package:flutter/material.dart';

import '../controllers/player_controller.dart';
import '../controllers/tts_controller.dart';
import '../services/audio_player_backend.dart';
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
        PocHomeBody(controller: ttsController),
      ],
    );
  }
}
