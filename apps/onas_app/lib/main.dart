import 'package:flutter/material.dart';

import 'controllers/tts_controller.dart';
import 'screens/poc_home_screen.dart';
import 'services/speech_service.dart';
import 'src/rust/frb_generated.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  final controller = TtsController(FrbSpeechEngineService());
  runApp(OnasApp(controller: controller));
}

class OnasApp extends StatelessWidget {
  const OnasApp({super.key, required this.controller});

  final TtsController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Onas Audio — VieNeu-TTS v3 Turbo',
      theme: ThemeData.dark(useMaterial3: true),
      home: PocHomeScreen(controller: controller),
    );
  }
}
