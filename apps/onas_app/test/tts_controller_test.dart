import 'dart:async';

import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:onas_app/controllers/tts_controller.dart';
import 'package:onas_app/services/speech_service.dart';

@GenerateMocks([SpeechEngineService])
import 'tts_controller_test.mocks.dart';

AssetStatus makeAssetStatus({required bool allReady}) => AssetStatus(
  root: r'D:\assets\vieneu',
  allReady: allReady,
  items: [
    AssetFileStatus(
      id: 'model',
      label: 'VieNeu-TTS v3 Turbo Q8_0 GGUF',
      path: r'D:\assets\vieneu\models\vieneu-v3-turbo-q8_0.gguf',
      ok: allReady,
      detail: allReady ? '179.2 MB' : 'File not found',
    ),
  ],
);

void main() {
  late MockSpeechEngineService mockService;
  late StreamController<EngineStatus> statusStream;
  late StreamController<StreamingMetricsEvent> metricsStream;
  late TtsController controller;

  setUp(() {
    mockService = MockSpeechEngineService();
    statusStream = StreamController<EngineStatus>.broadcast();
    metricsStream = StreamController<StreamingMetricsEvent>.broadcast();

    when(mockService.subscribeStatus()).thenAnswer((_) => statusStream.stream);
    when(mockService.subscribeMetrics()).thenAnswer((_) => metricsStream.stream);
    when(mockService.defaultAssetRoot())
        .thenAnswer((_) async => r'D:\assets\vieneu');
    when(mockService.checkAssets(any))
        .thenAnswer((_) async => makeAssetStatus(allReady: true));
    when(mockService.getStatus()).thenAnswer(
      (_) async => const EngineStatus(
        phase: EnginePhase.uninitialized,
        threads: 4,
        buildVersion: 'dev',
      ),
    );

    controller = TtsController(mockService);
  });

  tearDown(() async {
    controller.dispose();
    await statusStream.close();
    await metricsStream.close();
  });

  test('bootstrap loads default asset root and enables init when ready', () async {
    await controller.bootstrap();
    expect(controller.assetRoot, r'D:\assets\vieneu');
    expect(controller.canInitialize, isTrue);
    expect(controller.canSpeak, isFalse);
  });

  test('missing assets disable initialize and speak', () async {
    when(mockService.checkAssets(any))
        .thenAnswer((_) async => makeAssetStatus(allReady: false));
    await controller.bootstrap();
    expect(controller.canInitialize, isFalse);
    expect(controller.canSpeak, isFalse);
  });

  test('initEngine, speak, live metrics stream, and stop', () async {
    await controller.bootstrap();
    when(
      mockService.initEngine(
        assetRoot: anyNamed('assetRoot'),
        threads: anyNamed('threads'),
      ),
    ).thenAnswer(
      (_) async => const EngineStatus(
        phase: EnginePhase.ready,
        threads: 4,
        audioDevice: 'Test Speakers',
        audioSampleRate: 48000,
        audioChannels: 2,
        buildVersion: 'dev',
      ),
    );

    await controller.initializeEngine(controller.assetRoot);
    expect(controller.canSpeak, isTrue);

    when(mockService.speak('Hành lý.')).thenAnswer((_) async {
      statusStream.add(
        const EngineStatus(
          phase: EnginePhase.speaking,
          threads: 4,
          buildVersion: 'dev',
        ),
      );
      metricsStream.add(
        StreamingMetricsEvent(
          phase: 'completed',
          ttfaMs: 91.0,
          frames: BigInt.from(11),
          audioDurationS: 0.88,
          elapsedS: 0.36,
          rtf: 0.409,
          underruns: BigInt.zero,
          phonemesPreview: 'hˈaː2ɲ lˈi4.',
        ),
      );
      statusStream.add(
        const EngineStatus(
          phase: EnginePhase.ready,
          threads: 4,
          buildVersion: 'dev',
        ),
      );
    });

    await controller.speak('Hành lý.');
    await Future<void>.delayed(Duration.zero);

    expect(controller.metrics?.ttfaMs, 91.0);
    expect(controller.metrics?.frames, BigInt.from(11));
    expect(controller.phonemesPreview, 'hˈaː2ɲ lˈi4.');
    expect(controller.canSpeak, isTrue);

    when(mockService.stop()).thenAnswer(
      (_) async => const EngineStatus(
        phase: EnginePhase.ready,
        threads: 4,
        buildVersion: 'dev',
      ),
    );
    await controller.stop();
    verify(mockService.stop()).called(1);
  });
}
