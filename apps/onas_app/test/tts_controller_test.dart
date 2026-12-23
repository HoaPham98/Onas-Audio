import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:onas_app/controllers/tts_controller.dart';
import 'package:onas_app/services/audio_player_backend.dart';
import 'package:onas_app/services/device_compute_specs.dart';
import 'package:onas_app/services/engine_telemetry_tracker.dart';
import 'package:onas_app/services/speech_service.dart';
import 'package:onas_app/services/tts_asset_manager.dart';
import 'package:onas_app/src/rust/api.dart' as rust_api;
import 'package:path/path.dart' as p;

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
      'vipocket_v1:f3.1:n0.667_l1.000_w0.450',
    );
    expect(customCtrl.activeSampleRate, 24000);

    await customCtrl.setViPocketScales(lengthScale: 1.15);
    expect(customCtrl.viPocketScales.lengthScale, closeTo(1.0, 1e-6));
    expect(
      customCtrl.effectiveLocalCacheVoiceId,
      'vipocket_v1:f3.1:n0.667_l1.000_w0.450',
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
      'vipocket_v2:ngoc_huyen:f3.1:n0.667_l1.000_w0.450',
    );

    await customCtrl.setLocalVoice('thien_tam_duc');
    expect(customCtrl.localVoice, 'thien_tam_duc');
    expect(customCtrl.viPocketScales.lengthScale, closeTo(0.85, 1e-6));
    expect(
      customCtrl.effectiveLocalCacheVoiceId,
      'vipocket_v2:thien_tam_duc:f3.1:n0.667_l0.850_w0.450',
    );

    await customCtrl.setViPocketScales(noiseScale: 0.75, lengthScale: 1.3);
    expect(customCtrl.viPocketScales.noiseScale, closeTo(0.75, 1e-6));
    expect(customCtrl.viPocketScales.lengthScale, closeTo(0.85, 1e-6));
    expect(
      customCtrl.effectiveLocalCacheVoiceId,
      'vipocket_v2:thien_tam_duc:f3.1:n0.750_l0.850_w0.450',
    );

    await customCtrl.resetViPocketScales();
    expect(
      customCtrl.effectiveLocalCacheVoiceId,
      'vipocket_v2:thien_tam_duc:f3.1:n0.667_l0.850_w0.450',
    );
    expect(voiceOrEngineNotified, 5);
  });

  test('downloadAssets initializes downloaded engine with selected voice', () async {
    final tempRoot = await Directory.systemTemp.createTemp('onas_tts_ctrl_dl_');
    addTearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });
    final supportDir = Directory(p.join(tempRoot.path, 'support'));
    await supportDir.create(recursive: true);

    final payload = utf8.encode('v2-model-bytes');
    final entry = TtsAssetDescriptor(
      id: 'vipocket_v2_model',
      label: 'ViPocket-TTS v2 FP32 ONNX',
      relativePath: 'models/vipocket_tts_v2_fp32.onnx',
      defaultUrl: 'https://example.test/models/vipocket_tts_v2_fp32.onnx',
      expectedBytes: payload.length,
      sha256: sha256.convert(payload).toString(),
    );
    final client = MockClient.streaming((request, _) async {
      return http.StreamedResponse(Stream.value(payload), 200);
    });
    final assetManager = TtsAssetManager(
      mockService,
      supportDirProvider: () async => supportDir,
      clientFactory: () => client,
      entries: [entry],
      baseUrl: 'https://example.test',
    );

    when(mockService.defaultAssetRoot()).thenAnswer(
      (_) async => p.join(tempRoot.path, 'missing_dev_assets'),
    );
    when(mockService.checkAssets(any))
        .thenAnswer((_) async => makeAssetStatus(allReady: false));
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
      final voice = inv.namedArguments[#voiceId] as String;
      return EngineStatus(
        phase: EnginePhase.ready,
        assetRoot: inv.namedArguments[#assetRoot] as String,
        threads: inv.namedArguments[#threads] as int,
        buildVersion: 'dev',
        activeBackend: 'cpu',
        activeEngine: eng,
        activeVoice: voice,
        sampleRate: 24000,
      );
    });

    final downloadCtrl = TtsController(
      mockService,
      audioPlayer: mockPlayer,
      assetManager: assetManager,
      initialLocalEngine: LocalTtsEngineKind.viPocketV2,
      initialLocalVoice: 'thien_tam_duc',
      isMobilePlatform: false,
    );
    addTearDown(downloadCtrl.dispose);

    final ok = await downloadCtrl.downloadAssets();
    expect(ok, isTrue);
    expect(downloadCtrl.assetStatus?.allReady, isTrue);
    verify(
      mockService.initEngine(
        assetRoot: anyNamed('assetRoot'),
        threads: anyNamed('threads'),
        backend: anyNamed('backend'),
        engine: LocalTtsEngineKind.viPocketV2,
        voiceId: 'thien_tam_duc',
      ),
    ).called(1);
  });

  test('re-initializes voice switch during synthesizing or stopping phase', () async {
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
      final voice = inv.namedArguments[#voiceId] as String;
      return EngineStatus(
        phase: EnginePhase.ready,
        assetRoot: r'D:\assets\vieneu',
        threads: inv.namedArguments[#threads] as int,
        buildVersion: 'dev',
        activeBackend: 'cpu',
        activeEngine: eng,
        activeVoice: voice,
        sampleRate: 24000,
      );
    });

    final voiceCtrl = TtsController(
      mockService,
      audioPlayer: mockPlayer,
      initialLocalEngine: LocalTtsEngineKind.viPocketV2,
      initialLocalVoice: 'ngoc_huyen',
      isMobilePlatform: false,
    );
    addTearDown(voiceCtrl.dispose);
    await voiceCtrl.bootstrap();

    statusStream.add(
      const EngineStatus(
        phase: EnginePhase.synthesizing,
        assetRoot: r'D:\assets\vieneu',
        threads: 4,
        buildVersion: 'dev',
        activeBackend: 'cpu',
        activeEngine: LocalTtsEngineKind.viPocketV2,
        activeVoice: 'ngoc_huyen',
        sampleRate: 24000,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 1));
    expect(voiceCtrl.engineStatus.phase, EnginePhase.synthesizing);

    await voiceCtrl.setLocalVoice('thien_tam_duc');
    verify(
      mockService.initEngine(
        assetRoot: anyNamed('assetRoot'),
        threads: anyNamed('threads'),
        backend: anyNamed('backend'),
        engine: LocalTtsEngineKind.viPocketV2,
        voiceId: 'thien_tam_duc',
      ),
    ).called(1);

    statusStream.add(
      const EngineStatus(
        phase: EnginePhase.stopping,
        assetRoot: r'D:\assets\vieneu',
        threads: 4,
        buildVersion: 'dev',
        activeBackend: 'cpu',
        activeEngine: LocalTtsEngineKind.viPocketV2,
        activeVoice: 'thien_tam_duc',
        sampleRate: 24000,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 1));
    expect(voiceCtrl.engineStatus.phase, EnginePhase.stopping);

    await voiceCtrl.setLocalVoice('ngoc_huyen');
    verify(
      mockService.initEngine(
        assetRoot: anyNamed('assetRoot'),
        threads: anyNamed('threads'),
        backend: anyNamed('backend'),
        engine: LocalTtsEngineKind.viPocketV2,
        voiceId: 'ngoc_huyen',
      ),
    ).called(1);
  });

  test('invalidates readiness when assets are missing after selection', () async {
    var assetsReady = true;
    var nativeStatus = const EngineStatus(
      phase: EnginePhase.uninitialized,
      threads: 4,
      buildVersion: 'dev',
      activeEngine: LocalTtsEngineKind.vieNeuV3Turbo,
      activeVoice: 'ngoc_huyen',
      sampleRate: 48000,
    );
    when(mockService.getStatus()).thenAnswer((_) async => nativeStatus);
    when(mockService.setViPocketScales(any)).thenAnswer((_) async {});
    when(
      mockService.checkAssetsForEngine(
        assetRoot: anyNamed('assetRoot'),
        engine: anyNamed('engine'),
        voiceId: anyNamed('voiceId'),
      ),
    ).thenAnswer((_) async => makeAssetStatus(allReady: assetsReady));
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
      final voice = inv.namedArguments[#voiceId] as String;
      nativeStatus = EngineStatus(
        phase: EnginePhase.ready,
        assetRoot: inv.namedArguments[#assetRoot] as String,
        threads: inv.namedArguments[#threads] as int,
        buildVersion: 'dev',
        activeBackend: 'cpu',
        activeEngine: eng,
        activeVoice: voice,
        sampleRate: 24000,
      );
      return nativeStatus;
    });
    when(
      mockService.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    ).thenAnswer((_) async => null);

    final missingCtrl = TtsController(
      mockService,
      audioPlayer: mockPlayer,
      initialLocalEngine: LocalTtsEngineKind.viPocketV2,
      initialLocalVoice: 'ngoc_huyen',
      isMobilePlatform: false,
    );
    addTearDown(missingCtrl.dispose);
    await missingCtrl.bootstrap();
    await missingCtrl.initializeEngine(missingCtrl.assetRoot);

    assetsReady = false;
    await missingCtrl.setLocalVoice('thien_tam_duc');
    verifyNever(
      mockService.initEngine(
        assetRoot: anyNamed('assetRoot'),
        threads: anyNamed('threads'),
        backend: anyNamed('backend'),
        engine: LocalTtsEngineKind.viPocketV2,
        voiceId: 'thien_tam_duc',
      ),
    );

    await missingCtrl.speak('Xin chào.');
    expect(
      missingCtrl.logs.any((line) => line.contains('speak aborted')),
      isTrue,
    );
    verifyNever(
      mockService.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    );
  });

  test('speak ensures native engine and voice match selection before synthesizing', () async {
    when(mockService.setViPocketScales(any)).thenAnswer((_) async {});
    when(
      mockService.checkAssetsForEngine(
        assetRoot: anyNamed('assetRoot'),
        engine: anyNamed('engine'),
        voiceId: anyNamed('voiceId'),
      ),
    ).thenAnswer((_) async => makeAssetStatus(allReady: true));

    var nativeStatus = const EngineStatus(
      phase: EnginePhase.ready,
      assetRoot: r'D:\assets\vieneu',
      threads: 4,
      buildVersion: 'dev',
      activeBackend: 'cpu',
      activeEngine: LocalTtsEngineKind.viPocketV2,
      activeVoice: 'ngoc_huyen',
      sampleRate: 24000,
    );
    when(mockService.getStatus()).thenAnswer((_) async => nativeStatus);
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
      final voice = inv.namedArguments[#voiceId] as String;
      nativeStatus = EngineStatus(
        phase: EnginePhase.ready,
        assetRoot: inv.namedArguments[#assetRoot] as String,
        threads: inv.namedArguments[#threads] as int,
        buildVersion: 'dev',
        activeBackend: 'cpu',
        activeEngine: eng,
        activeVoice: voice,
        sampleRate: 24000,
      );
      return nativeStatus;
    });
    when(
      mockService.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    ).thenAnswer((inv) async {
      final wavPath = inv.namedArguments[#cacheWavPath] as String;
      await File(wavPath).parent.create(recursive: true);
      await File(wavPath).writeAsBytes(List<int>.filled(44, 1));
      return rust_api.WavCacheInfo(
        filePath: wavPath,
        durationMs: BigInt.from(500),
        sizeBytes: BigInt.from(44),
      );
    });

    final speakCtrl = TtsController(
      mockService,
      audioPlayer: mockPlayer,
      initialLocalEngine: LocalTtsEngineKind.viPocketV2,
      initialLocalVoice: 'thien_tam_duc',
      isMobilePlatform: false,
    );
    addTearDown(speakCtrl.dispose);
    await speakCtrl.bootstrap();
    await speakCtrl.speak('Xin chào.');

    verifyInOrder([
      mockService.initEngine(
        assetRoot: anyNamed('assetRoot'),
        threads: anyNamed('threads'),
        backend: anyNamed('backend'),
        engine: LocalTtsEngineKind.viPocketV2,
        voiceId: 'thien_tam_duc',
      ),
      mockService.synthesizeToWav(
        text: 'Xin chào.',
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: 0,
      ),
    ]);
  });
}
