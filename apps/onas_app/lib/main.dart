import 'package:flutter/material.dart';

import 'controllers/library_controller.dart';
import 'controllers/player_controller.dart';
import 'controllers/tts_controller.dart';
import 'models/audiobook_models.dart';
import 'screens/onas_shell_screen.dart';
import 'services/speech_service.dart';
import 'src/rust/frb_generated.dart';
import 'theme/onas_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  final ttsController = TtsController(FrbSpeechEngineService());
  final libraryController = LibraryController();
  final playerController = PlayerController(
    initialBook: libraryController.allBooks.isNotEmpty
        ? libraryController.allBooks.first
        : buildSampleLibrary().first,
  );
  final themeController = ThemeController();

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
