import 'dart:async';

import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:onas_app/controllers/tts_controller.dart';
import 'package:onas_app/services/audio_player_backend.dart';
import 'package:onas_app/services/device_compute_specs.dart';
import 'package:onas_app/services/engine_telemetry_tracker.dart';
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
        activeEngine: LocalTtsEngineKind.vieNeuV3Turbo,
        activeVoice: 'ngoc_huyen',
        sampleRate: 48000,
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
          activeEngine: LocalTtsEngineKind.vieNeuV3Turbo,
          activeVoice: 'ngoc_huyen',
          sampleRate: 48000,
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
          activeEngine: LocalTtsEngineKind.vieNeuV3Turbo,
          activeVoice: 'ngoc_huyen',
          sampleRate: 48000,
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

    await controller.stop();
    expect(controller.isPreviewPlaying, isFalse);
    verifyNever(mockService.cancelSynthesis());
    verify(mockPlayer.stop()).called(1);
  });

  test('setComputeBackend and setThreads persist, reset telemetry, and hot-reinit', () async {
    final savedBackends = <ComputeBackendPreference>[];
    final savedThreads = <int>[];
    final tracker = EngineTelemetryTracker(
      initialTotalSynthMs: 1000,
      initialTotalAudioMs: 1000,
      initialSampleCount: 2,
      initialLastTtfaMs: 120.0,
    );
    const specs = DeviceComputeSpecs(logicalCores: 16, isApplePlatform: false);
    final customCtrl = TtsController(
      mockService,
      audioPlayer: mockPlayer,
      telemetryTracker: tracker,
      deviceSpecs: specs,
      onComputeBackendChanged: (b) async => savedBackends.add(b),
      onThreadsChanged: (t) async => savedThreads.add(t),
    );
    addTearDown(customCtrl.dispose);

    expect(customCtrl.computeBackend, ComputeBackendPreference.cpu);
    expect(customCtrl.threads, 8); // 16 ~/ 2 = 8

    when(
      mockService.initEngine(
        assetRoot: anyNamed('assetRoot'),
        threads: anyNamed('threads'),
        backend: anyNamed('backend'),
      ),
    ).thenAnswer((inv) async {
      final t = inv.namedArguments[#threads] as int;
      final b = inv.namedArguments[#backend] as ComputeBackendPreference;
      return EngineStatus(
        phase: EnginePhase.ready,
        assetRoot: r'D:\assets\vieneu',
        threads: t,
        buildVersion: 'dev',
        activeBackend: b == ComputeBackendPreference.gpu ? 'vulkan' : 'cpu',
        activeEngine: LocalTtsEngineKind.vieNeuV3Turbo,
        activeVoice: 'ngoc_huyen',
        sampleRate: 48000,
      );
    });

    await customCtrl.bootstrap();
    await customCtrl.initializeEngine(customCtrl.assetRoot);
    expect(tracker.sampleCount, 2);

    await customCtrl.setComputeBackend(ComputeBackendPreference.gpu);
    expect(savedBackends, [ComputeBackendPreference.gpu]);
    expect(tracker.sampleCount, 0);
    expect(tracker.avgRtf, isNull);
    expect(customCtrl.engineStatus.activeBackend, 'vulkan');

    tracker.recordSynthesis(synthMs: 800, audioMs: 1000, ttfaMs: 90);
    expect(tracker.sampleCount, 1);

    await customCtrl.setThreads(12);
    expect(savedThreads, [12]);
    expect(tracker.sampleCount, 0);
    expect(customCtrl.engineStatus.threads, 12);

    verify(
      mockService.initEngine(
        assetRoot: anyNamed('assetRoot'),
        threads: 12,
        backend: ComputeBackendPreference.gpu,
      ),
    ).called(1);
  });

  test('setLocalEngine and setLocalVoice namespace cache voiceId, update sample rate, and persist', () async {
    final savedEngines = <LocalTtsEngineKind>[];
    final savedVoices = <String>[];
    var voiceOrEngineNotified = 0;

    final customCtrl = TtsController(
      mockService,
      audioPlayer: mockPlayer,
      onLocalEngineChanged: (e) async => savedEngines.add(e),
      onLocalVoiceChanged: (v) async => savedVoices.add(v),
      onLocalVoiceOrEngineChanged: () async => voiceOrEngineNotified++,
    );
    addTearDown(customCtrl.dispose);

    when(mockService.setViPocketScales(any)).thenAnswer((_) async {});
    when(
      mockService.checkAssetsForEngine(
        assetRoot: anyNamed('assetRoot'),
        engine: anyNamed('engine'),
        voiceId: anyNamed('voiceId'),
      ),
    ).thenAnswer((_) async => makeAssetStatus(allReady: true));
    when(
      mockService.initEngine(
        assetRoot: anyNamed('assetRoot'),
        threads: anyNamed('threads'),
        backend: anyNamed('backend'),
        engine: anyNamed('engine'),
        voiceId: anyNamed('voiceId'),
      ),
    ).thenAnswer((inv) async {
      final eng = inv.namedArguments[#engine] as LocalTtsEngineKind;
      final v = inv.namedArguments[#voiceId] as String;
      return EngineStatus(
        phase: EnginePhase.ready,
        assetRoot: r'D:\assets\vieneu',
        threads: 4,
        buildVersion: 'dev',
        activeBackend: 'cpu',
        activeEngine: eng,
        activeVoice: v,
        sampleRate: eng == LocalTtsEngineKind.vieNeuV3Turbo ? 48000 : 24000,
      );
    });

    await customCtrl.bootstrap();
    expect(customCtrl.effectiveLocalCacheVoiceId, 'ngoc_huyen');
    expect(customCtrl.activeSampleRate, 48000);

    await customCtrl.setLocalEngine(LocalTtsEngineKind.viPocketV1);
    expect(savedEngines, [LocalTtsEngineKind.viPocketV1]);
    expect(customCtrl.localVoice, 'vipocket_v1');
    expect(
      customCtrl.effectiveLocalCacheVoiceId,
      'vipocket_v1:n0.667_l1.000_w0.450',
    );
    expect(customCtrl.activeSampleRate, 24000);

    await customCtrl.setViPocketScales(lengthScale: 1.15);
    expect(customCtrl.viPocketScales.lengthScale, closeTo(1.0, 1e-6));
    expect(
      customCtrl.effectiveLocalCacheVoiceId,
      'vipocket_v1:n0.667_l1.000_w0.450',
    );

    await customCtrl.setLocalEngine(LocalTtsEngineKind.viPocketV2);
    expect(savedEngines, [
      LocalTtsEngineKind.viPocketV1,
      LocalTtsEngineKind.viPocketV2,
    ]);
    expect(customCtrl.localVoice, 'ngoc_huyen');
    expect(customCtrl.viPocketScales.lengthScale, closeTo(1.0, 1e-6));
    expect(
      customCtrl.effectiveLocalCacheVoiceId,
      'vipocket_v2:ngoc_huyen:n0.667_l1.000_w0.450',
    );

    await customCtrl.setLocalVoice('thien_tam_duc');
    expect(customCtrl.localVoice, 'thien_tam_duc');
    expect(customCtrl.viPocketScales.lengthScale, closeTo(0.85, 1e-6));
    expect(
      customCtrl.effectiveLocalCacheVoiceId,
      'vipocket_v2:thien_tam_duc:n0.667_l0.850_w0.450',
    );

    await customCtrl.setViPocketScales(noiseScale: 0.75, lengthScale: 1.3);
    expect(customCtrl.viPocketScales.noiseScale, closeTo(0.75, 1e-6));
    expect(customCtrl.viPocketScales.lengthScale, closeTo(0.85, 1e-6));
    expect(
      customCtrl.effectiveLocalCacheVoiceId,
      'vipocket_v2:thien_tam_duc:n0.750_l0.850_w0.450',
    );

    await customCtrl.resetViPocketScales();
    expect(
      customCtrl.effectiveLocalCacheVoiceId,
      'vipocket_v2:thien_tam_duc:n0.667_l0.850_w0.450',
    );
    expect(voiceOrEngineNotified, 5);
  });
}
