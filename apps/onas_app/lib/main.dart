import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';

import 'controllers/library_controller.dart';
import 'controllers/player_controller.dart';
import 'controllers/tts_controller.dart';
import 'data/audio_cache_manager.dart';
import 'data/audiobook_repository.dart';
import 'data/onas_database.dart';
import 'models/audiobook_models.dart';
import 'screens/onas_shell_screen.dart';
import 'services/audio_player_backend.dart';
import 'services/speech_service.dart';
import 'src/rust/frb_generated.dart';
import 'theme/onas_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  JustAudioMediaKit.ensureInitialized();
  try {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.speech());
  } catch (_) {}

  await RustLib.init();

  final db = await OnasDatabase.openDefault();
  final repo = AudiobookRepository(db);
  final settings = await repo.loadAppSettings();
  await repo.seedIfEmpty(packingConfig: settings.packingConfig);

  final books = await repo.watchBooks().first;
  final activeBook = books.isEmpty
      ? buildSampleLibrary().first
      : books.firstWhere(
          (b) => b.id == settings.activeBookId,
          orElse: () => books.first,
        );

  final speechService = FrbSpeechEngineService();
  final cacheManager = AudioCacheManager(db);
  final playerAudioBackend = SwitchableAudioPlayerBackend(
    initialEngine: settings.audioPlayerEngine,
  );
  final ttsAudioBackend = SwitchableAudioPlayerBackend(
    initialEngine: settings.audioPlayerEngine,
  );
  final ttsController = TtsController(
    speechService,
    audioPlayer: ttsAudioBackend,
    initialAudioEngine: settings.audioPlayerEngine,
  );
  final libraryController = LibraryController(
    initialBooks: books,
    repository: repo,
  );
  final playerController = PlayerController(
    initialBook: activeBook,
    repository: repo,
    speechService: speechService,
    cacheManager: cacheManager,
    audioPlayer: playerAudioBackend,
    initialSpeed: settings.playbackSpeed,
    initialVoice: settings.selectedVoice,
    initialAudioEngine: settings.audioPlayerEngine,
    onAudioEngineChanged: ttsController.setAudioPlayerEngine,
  );
  final themeController = ThemeController(
    initialMode: settings.themeMode,
    initialLightPreset: settings.lightPreset,
    onThemeModeChanged: repo.saveThemeMode,
    onLightPresetChanged: repo.saveLightPreset,
  );

  runApp(
    OnasApp(
      controller: ttsController,
      libraryController: libraryController,
      playerController: playerController,
      themeController: themeController,
    ),
  );
}

class OnasApp extends StatelessWidget {
  OnasApp({
    super.key,
    required this.controller,
    LibraryController? libraryController,
    PlayerController? playerController,
    ThemeController? themeController,
  }) : libraryController = libraryController ?? LibraryController(),
       playerController =
           playerController ??
           PlayerController(initialBook: buildSampleLibrary().first),
       themeController = themeController ?? ThemeController();

  final TtsController controller;
  final LibraryController libraryController;
  final PlayerController playerController;
  final ThemeController themeController;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: themeController,
      builder: (context, _) {
        return MaterialApp(
          title: 'Onas — Sách Nói',
          theme: OnasTheme.light(preset: themeController.lightPreset),
          darkTheme: OnasTheme.dark(),
          themeMode: themeController.themeMode,
          home: OnasShellScreen(
            libraryController: libraryController,
            playerController: playerController,
            ttsController: controller,
            themeController: themeController,
          ),
        );
      },
    );
  }
}
