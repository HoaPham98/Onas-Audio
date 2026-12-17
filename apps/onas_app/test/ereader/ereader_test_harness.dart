import 'dart:ui' show DisplayFeature;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:google_fonts/google_fonts.dart';
import 'package:mockito/mockito.dart';
import 'package:onas_app/controllers/library_controller.dart';
import 'package:onas_app/controllers/player_controller.dart';
import 'package:onas_app/controllers/tts_controller.dart';
import 'package:onas_app/layout/onas_adaptive_layout.dart';
import 'package:onas_app/main.dart';
import 'package:onas_app/models/audiobook_models.dart';
import 'package:onas_app/screens/library_screen.dart';
import 'package:onas_app/services/speech_service.dart';
import 'package:onas_app/theme/onas_theme.dart';

import '../tts_controller_test.mocks.dart';

/// Disables runtime Google Fonts fetching for the current test file.
void configureOfflineFonts() {
  GoogleFonts.config.allowRuntimeFetching = false;
}

TtsController createStubTtsController() {
  final mock = MockSpeechEngineService();
  when(mock.subscribeStatus())
      .thenAnswer((_) => const Stream<EngineStatus>.empty());
  when(mock.subscribeMetrics())
      .thenAnswer((_) => const Stream<StreamingMetricsEvent>.empty());
  when(mock.defaultAssetRoot()).thenAnswer((_) async => '/tmp/onas-assets');
  when(mock.checkAssets(any)).thenAnswer(
    (_) async =>
        const AssetStatus(root: '/tmp/onas-assets', allReady: true, items: []),
  );
  when(mock.getStatus()).thenAnswer(
    (_) async => const EngineStatus(
      phase: EnginePhase.uninitialized,
      threads: 4,
      buildVersion: '0.5.0',
      activeEngine: LocalTtsEngineKind.vieNeuV3Turbo,
      activeVoice: 'ngoc_huyen',
      sampleRate: 48000,
    ),
  );
  return TtsController(mock);
}

OnasAdaptiveSpec adaptiveSpecFor(double width, double height) {
  return OnasAdaptiveSpec.resolve(
    constraints: BoxConstraints.tightFor(width: width, height: height),
    displayFeatures: const [],
  );
}

/// Pumps the full [OnasApp] with the E.reader Cream light preset active.
Future<ThemeController> pumpEreaderApp(
  WidgetTester tester, {
  required Size size,
  List<DisplayFeature> displayFeatures = const [],
  ThemeController? themeController,
  LibraryController? libraryController,
  PlayerController? playerController,
  ReaderFontFamily fontFamily = ReaderFontFamily.beVietnamPro,
  bool useDefaultPlayer = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.view.displayFeatures = displayFeatures;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.view.resetDisplayFeatures();
  });

  final theme =
      themeController ??
      ThemeController(
        initialMode: ThemeMode.light,
        initialLightPreset: OnasLightPreset.ereaderCream,
        initialReaderFontFamily: fontFamily,
      );
  addTearDown(theme.dispose);
  final library = libraryController ?? LibraryController();
  addTearDown(library.dispose);
  final player =
      playerController ??
      (useDefaultPlayer
          ? PlayerController(initialBook: buildSampleLibrary().first)
          : PlayerController());
  addTearDown(player.dispose);

  await tester.pumpWidget(
    OnasApp(
      controller: createStubTtsController(),
      libraryController: library,
      playerController: player,
      themeController: theme,
    ),
  );
  await tester.pumpAndSettle();
  return theme;
}

/// Pumps a standalone [LibraryScreen] under the E.reader theme for focused
/// callback/status assertions.
Future<void> pumpLibraryStandalone(
  WidgetTester tester, {
  required LibraryController controller,
  required Size size,
  ReaderFontFamily fontFamily = ReaderFontFamily.beVietnamPro,
  ValueChanged<Audiobook>? onOpenBook,
  void Function(Audiobook book, int chapterIndex)? onOpenChapter,
  bool Function(String chapterId)? chapterCachedResolver,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  final spec = adaptiveSpecFor(size.width, size.height);
  await tester.pumpWidget(
    MaterialApp(
      theme: OnasTheme.light(preset: OnasLightPreset.ereaderCream),
      home: Scaffold(
        body: LibraryScreen(
          controller: controller,
          spec: spec,
          fontFamily: fontFamily,
          onOpenBook: onOpenBook ?? (_) {},
          onOpenChapter: onOpenChapter,
          chapterCachedResolver: chapterCachedResolver,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
