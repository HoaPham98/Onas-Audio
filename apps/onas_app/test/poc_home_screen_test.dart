import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:mockito/mockito.dart';
import 'package:onas_app/controllers/tts_controller.dart';
import 'package:onas_app/screens/poc_home_screen.dart';
import 'package:onas_app/services/audio_player_backend.dart';
import 'package:onas_app/services/device_compute_specs.dart';
import 'package:onas_app/services/speech_service.dart';
import 'package:onas_app/services/tts_asset_manager.dart';
import 'package:onas_app/src/rust/api.dart' as rust_api;
import 'package:onas_app/theme/onas_theme.dart';

import 'tts_controller_test.mocks.dart';

void main() {
  late MockSpeechEngineService mockService;
  late MockAudioPlayerBackend mockPlayer;
  late StreamController<EngineStatus> statusStream;
  late StreamController<StreamingMetricsEvent> metricsStream;
  late StreamController<PlaybackPositionSnapshot> posStream;

  setUp(() {
    mockService = MockSpeechEngineService();
    mockPlayer = MockAudioPlayerBackend();
    statusStream = StreamController<EngineStatus>.broadcast();
    metricsStream = StreamController<StreamingMetricsEvent>.broadcast();
    posStream = StreamController<PlaybackPositionSnapshot>.broadcast();

    when(mockService.subscribeStatus()).thenAnswer((_) => statusStream.stream);
    when(mockService.subscribeMetrics()).thenAnswer((_) => metricsStream.stream);
    when(mockService.defaultAssetRoot())
        .thenAnswer((_) async => r'D:\assets\vieneu');
    when(mockService.checkAssets(any)).thenAnswer(
      (_) async => const AssetStatus(
        root: r'D:\assets\vieneu',
        allReady: true,
        items: [
          AssetFileStatus(
            id: 'model',
            label: 'VieNeu-TTS v3 Turbo Q8_0 GGUF',
            path: r'D:\assets\vieneu\models\vieneu-v3-turbo-q8_0.gguf',
            ok: true,
            detail: '179.2 MB',
          ),
        ],
      ),
    );
    when(mockService.getStatus()).thenAnswer(
      (_) async => const EngineStatus(
        phase: EnginePhase.uninitialized,
        threads: 4,
        buildVersion: 'dev',
        activeEngine: LocalTtsEngineKind.vieNeuV3Turbo,
        activeVoice: 'ngoc_huyen',
        sampleRate: 48000,
      ),
    );
    when(
      mockService.initEngine(
        assetRoot: anyNamed('assetRoot'),
        threads: anyNamed('threads'),
        backend: anyNamed('backend'),
      ),
    ).thenAnswer(
      (_) async => const EngineStatus(
        phase: EnginePhase.ready,
        threads: 4,
        buildVersion: 'dev',
        activeEngine: LocalTtsEngineKind.vieNeuV3Turbo,
        activeVoice: 'ngoc_huyen',
        sampleRate: 48000,
      ),
    );
    when(
      mockService.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    ).thenAnswer((inv) async {
      final path = inv.namedArguments[#cacheWavPath] as String;
      return rust_api.WavCacheInfo(
        filePath: path,
        durationMs: BigInt.from(500),
        sizeBytes: BigInt.from(64),
      );
    });
    when(mockPlayer.positionStream).thenAnswer((_) => posStream.stream);
    when(mockPlayer.currentSnapshot).thenReturn(PlaybackPositionSnapshot.empty);
    when(
      mockPlayer.setQueue(
        any,
        initialIndex: anyNamed('initialIndex'),
        initialPositionMs: anyNamed('initialPositionMs'),
        autoPlay: anyNamed('autoPlay'),
      ),
    ).thenAnswer((_) async {});
  });

  tearDown(() async {
    await statusStream.close();
    await metricsStream.close();
    await posStream.close();
  });

  testWidgets('PocHomeScreen initializes, selects preset, and renders metrics', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final controller = TtsController(mockService, audioPlayer: mockPlayer);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: OnasTheme.dark(),
        home: PocHomeScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('UNINITIALIZED'), findsOneWidget);
    final speakBtnBefore = tester.widget<FilledButton>(
      find.byKey(const Key('speakBtn')),
    );
    expect(speakBtnBefore.onPressed, isNull);

    await tester.tap(find.byKey(const Key('initEngineBtn')));
    await tester.pumpAndSettle();

    expect(find.text('READY'), findsOneWidget);
    expect(
      find.textContaining('SoLoud (signalsmith-stretch) (file-based)'),
      findsOneWidget,
    );

    await controller.setAudioPlayerEngine(AudioPlayerEngine.justAudio);
    await tester.pump();
    expect(find.textContaining('just_audio (file-based)'), findsOneWidget);

    await tester.tap(find.text('PR#234: "Xin chào."'));
    await tester.pump();

    await tester.tap(find.byKey(const Key('speakBtn')));
    await tester.pump();
    verify(
      mockService.synthesizeToWav(
        text: 'Xin chào.',
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: 0,
      ),
    ).called(1);

    metricsStream.add(
      StreamingMetricsEvent(
        phase: 'synthesizing',
        ttfaMs: 88.0,
        frames: BigInt.from(5),
        audioDurationS: 0.40,
        elapsedS: 0.15,
        rtf: 0.375,
        phonemesPreview: 'sˈin tʃˈaː2w.',
      ),
    );
    await tester.pump();

    expect(find.text('88 ms'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('0.375'), findsOneWidget);

    final semanticsHandle = tester.ensureSemantics();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    semanticsHandle.dispose();
  });

  test('TtsController.autoInitializeIfReady initializes only when assets are ready', () async {
    final mockReady = MockSpeechEngineService();
    when(mockReady.subscribeStatus()).thenAnswer((_) => const Stream.empty());
    when(mockReady.subscribeMetrics()).thenAnswer((_) => const Stream.empty());
    when(mockReady.checkAssets(any)).thenAnswer(
      (_) async => const AssetStatus(
        root: 'assets/vieneu',
        allReady: true,
        items: [],
      ),
    );
    when(mockReady.getStatus()).thenAnswer(
      (_) async => const EngineStatus(
        phase: EnginePhase.uninitialized,
        threads: 4,
        buildVersion: '0.1.0',
        activeEngine: LocalTtsEngineKind.vieNeuV3Turbo,
        activeVoice: 'ngoc_huyen',
        sampleRate: 48000,
      ),
    );
    when(
      mockReady.initEngine(
        assetRoot: anyNamed('assetRoot'),
        threads: anyNamed('threads'),
        backend: anyNamed('backend'),
      ),
    ).thenAnswer(
      (_) async => const EngineStatus(
        phase: EnginePhase.ready,
        assetRoot: 'assets/vieneu',
        threads: 4,
        buildVersion: '0.1.0',
        activeEngine: LocalTtsEngineKind.vieNeuV3Turbo,
        activeVoice: 'ngoc_huyen',
        sampleRate: 48000,
      ),
    );

    final readyController = TtsController(
      mockReady,
      assetManager: TtsAssetManager(
        mockReady,
        supportDirProvider: () async => Directory.systemTemp,
      ),
    );
    await readyController.autoInitializeIfReady();
    verify(
      mockReady.initEngine(
        assetRoot: anyNamed('assetRoot'),
        threads: anyNamed('threads'),
        backend: ComputeBackendPreference.cpu,
      ),
    ).called(1);
    expect(readyController.engineStatus.phase, EnginePhase.ready);
    readyController.dispose();

    final mockMissing = MockSpeechEngineService();
    when(mockMissing.subscribeStatus()).thenAnswer((_) => const Stream.empty());
    when(mockMissing.subscribeMetrics()).thenAnswer((_) => const Stream.empty());
    when(mockMissing.checkAssets(any)).thenAnswer(
      (_) async => const AssetStatus(
        root: 'assets/vieneu',
        allReady: false,
        items: [],
      ),
    );
    when(mockMissing.getStatus()).thenAnswer(
      (_) async => const EngineStatus(
        phase: EnginePhase.uninitialized,
        threads: 4,
        buildVersion: '0.1.0',
        activeEngine: LocalTtsEngineKind.vieNeuV3Turbo,
        activeVoice: 'ngoc_huyen',
        sampleRate: 48000,
      ),
    );

    final missingController = TtsController(
      mockMissing,
      assetManager: TtsAssetManager(
        mockMissing,
        supportDirProvider: () async => Directory.systemTemp,
      ),
    );
    await missingController.autoInitializeIfReady();
    verifyNever(
      mockMissing.initEngine(
        assetRoot: anyNamed('assetRoot'),
        threads: anyNamed('threads'),
        backend: anyNamed('backend'),
      ),
    );
    expect(missingController.engineStatus.phase, EnginePhase.uninitialized);
    missingController.dispose();
  });

  testWidgets('PocHomeBody populates threadsDropdown dynamically from DeviceComputeSpecs', (
    WidgetTester tester,
  ) async {
    const specs = DeviceComputeSpecs(logicalCores: 12, isApplePlatform: false);
    final controller = TtsController(
      mockService,
      audioPlayer: mockPlayer,
      deviceSpecs: specs,
    );
    addTearDown(controller.dispose);

    expect(controller.threads, 6); // 12 ~/ 2

    await tester.pumpWidget(
      MaterialApp(
        theme: OnasTheme.light(),
        home: PocHomeScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    final dropdown = tester.widget<DropdownButton<int>>(
      find.byKey(const Key('threadsDropdown')),
    );
    expect(dropdown.value, 6);
    expect(
      dropdown.items!.map((item) => item.value).toList(),
      List<int>.generate(12, (i) => i + 1),
    );

    for (final theme in [
      OnasTheme.light(preset: OnasLightPreset.ivoryOnSand),
      OnasTheme.light(preset: OnasLightPreset.tonalStone),
      OnasTheme.dark(),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: PocHomeScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      final semanticsHandle = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      semanticsHandle.dispose();
    }
  });
}
