import 'dart:async';

import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:onas_app/controllers/tts_controller.dart';
import 'package:onas_app/services/audio_player_backend.dart';
import 'package:onas_app/services/speech_service.dart';
import 'package:onas_app/src/rust/api.dart' as rust_api;

@GenerateMocks([SpeechEngineService, AudioPlayerBackend])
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
  late MockAudioPlayerBackend mockPlayer;
  late StreamController<EngineStatus> statusStream;
  late StreamController<StreamingMetricsEvent> metricsStream;
  late StreamController<PlaybackPositionSnapshot> posStream;
  late TtsController controller;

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
    when(mockService.checkAssets(any))
        .thenAnswer((_) async => makeAssetStatus(allReady: true));
    when(mockService.getStatus()).thenAnswer(
      (_) async => const EngineStatus(
        phase: EnginePhase.uninitialized,
        threads: 4,
        buildVersion: 'dev',
      ),
    );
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
    when(mockPlayer.stop()).thenAnswer((_) async {});

    controller = TtsController(mockService, audioPlayer: mockPlayer);
  });

  tearDown(() async {
    controller.dispose();
    await statusStream.close();
    await metricsStream.close();
    await posStream.close();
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

  test('initEngine, synthesize preview, live metrics stream, and stop', () async {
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
        buildVersion: 'dev',
      ),
    );

    await controller.initializeEngine(controller.assetRoot);
    expect(controller.canSpeak, isTrue);

    when(
      mockService.synthesizeToWav(
        text: 'Hành lý.',
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: 0,
      ),
    ).thenAnswer((inv) async {
      final wavPath = inv.namedArguments[#cacheWavPath] as String;
      statusStream.add(
        const EngineStatus(
          phase: EnginePhase.synthesizing,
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
      return rust_api.WavCacheInfo(
        filePath: wavPath,
        durationMs: BigInt.from(880),
        sizeBytes: BigInt.from(1024),
      );
    });

    await controller.speak('Hành lý.');
    await Future<void>.delayed(Duration.zero);

    expect(controller.metrics?.ttfaMs, 91.0);
    expect(controller.metrics?.frames, BigInt.from(11));
    expect(controller.phonemesPreview, 'hˈaː2ɲ lˈi4.');
    expect(controller.canSpeak, isTrue);
    verify(
      mockPlayer.setQueue(
        any,
        initialIndex: 0,
        initialPositionMs: 0,
        autoPlay: true,
      ),
    ).called(1);

    when(mockService.cancelSynthesis()).thenAnswer((_) async {});
    await controller.stop();
    verify(mockService.cancelSynthesis()).called(1);
    verify(mockPlayer.stop()).called(1);
  });
}
