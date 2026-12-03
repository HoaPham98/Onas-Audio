import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:mockito/mockito.dart';
import 'package:onas_app/controllers/tts_controller.dart';
import 'package:onas_app/screens/poc_home_screen.dart';
import 'package:onas_app/services/speech_service.dart';
import 'package:onas_app/theme/onas_theme.dart';

import 'tts_controller_test.mocks.dart';

void main() {
  late MockSpeechEngineService mockService;
  late StreamController<EngineStatus> statusStream;
  late StreamController<StreamingMetricsEvent> metricsStream;

  setUp(() {
    mockService = MockSpeechEngineService();
    statusStream = StreamController<EngineStatus>.broadcast();
    metricsStream = StreamController<StreamingMetricsEvent>.broadcast();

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
      ),
    );
    when(
      mockService.initEngine(
        assetRoot: anyNamed('assetRoot'),
        threads: anyNamed('threads'),
      ),
    ).thenAnswer(
      (_) async => const EngineStatus(
        phase: EnginePhase.ready,
        threads: 4,
        audioDevice: 'Headphones (48kHz)',
        audioSampleRate: 48000,
        audioChannels: 2,
        buildVersion: 'dev',
      ),
    );
    when(mockService.speak(any)).thenAnswer((_) async {});
  });

  tearDown(() async {
    await statusStream.close();
    await metricsStream.close();
  });

  testWidgets('PocHomeScreen initializes, selects preset, and renders metrics', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final controller = TtsController(mockService);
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

    await tester.tap(find.text('PR#234: "Xin chào."'));
    await tester.pump();

    await tester.tap(find.byKey(const Key('speakBtn')));
    await tester.pump();
    verify(mockService.speak('Xin chào.')).called(1);

    metricsStream.add(
      StreamingMetricsEvent(
        phase: 'streaming',
        ttfaMs: 88.0,
        frames: BigInt.from(5),
        audioDurationS: 0.40,
        elapsedS: 0.15,
        rtf: 0.375,
        underruns: BigInt.zero,
        phonemesPreview: 'sˈin tʃˈaː2w.',
      ),
    );
    await tester.pump();

    expect(find.text('88 ms'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('0.375'), findsOneWidget);
  });
}
