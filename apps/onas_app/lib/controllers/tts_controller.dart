import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../services/audio_player_backend.dart';
import '../services/device_compute_specs.dart';
import '../services/engine_telemetry_tracker.dart';
import '../services/openai_remote_tts_client.dart';
import '../services/speech_service.dart';
import '../services/synthesis_scheduler.dart';
import '../services/tts_asset_manager.dart';

class TtsPreset {
  const TtsPreset({required this.label, required this.text});

  final String label;
  final String text;
}

const List<TtsPreset> kDefaultPresets = [
  TtsPreset(label: 'PR#234: "Hành lý."', text: 'Hành lý.'),
  TtsPreset(label: 'PR#234: "Xin chào."', text: 'Xin chào.'),
  TtsPreset(label: 'PR#234: "Được."', text: 'Được.'),
  TtsPreset(label: 'PR#234: "Cảm ơn."', text: 'Cảm ơn.'),
  TtsPreset(
    label: 'Đoạn dài VI + EN + số',
    text:
        'Xin chào mọi người. Đây là bản thử nghiệm VieNeu TTS v3 Turbo chạy trực tiếp trên thiết bị với giọng Ngọc Huyền. Tỉ lệ giải ngân đầu tư công đạt 68,5% kế hoạch năm 2026, hỗ trợ streaming 80 millisecond mỗi frame.',
  ),
];

class TtsController extends ChangeNotifier {
  TtsController(
    this._service, {
    AudioPlayerBackend? audioPlayer,
    AudioPlayerEngine initialAudioEngine = AudioPlayerEngine.soloud,
    TtsAssetManager? assetManager,
    EngineTelemetryTracker? telemetryTracker,
    SynthesisScheduler? synthesisScheduler,
    DeviceComputeSpecs? deviceSpecs,
    int? initialThreads,
    ComputeBackendPreference initialComputeBackend = ComputeBackendPreference.cpu,
    LocalTtsEngineKind initialLocalEngine = LocalTtsEngineKind.vieNeuV3Turbo,
    String initialLocalVoice = 'ngoc_huyen',
    ViPocketScales initialViPocketScales = const ViPocketScales(
      noiseScale: 0.667,
      lengthScale: 1.0,
      noiseScaleW: 0.45,
    ),
    Future<void> Function(ComputeBackendPreference)? onComputeBackendChanged,
    Future<void> Function(int)? onThreadsChanged,
    Future<void> Function(LocalTtsEngineKind)? onLocalEngineChanged,
    Future<void> Function(String)? onLocalVoiceChanged,
    Future<void> Function({
      required double noiseScale,
      required double lengthScale,
      required double noiseScaleW,
    })? onViPocketScalesChanged,
    Future<void> Function()? onLocalVoiceOrEngineChanged,
    OpenAiRemoteTtsClient? remoteClient,
    TtsProviderMode initialProviderMode = TtsProviderMode.local,
    RemoteTtsConfig initialRemoteConfig = const RemoteTtsConfig(),
    Future<void> Function(TtsProviderMode)? onProviderModeChanged,
    Future<void> Function(RemoteTtsConfig)? onRemoteConfigChanged,
    Future<void> Function()? onRemoteVoiceOrProviderChanged,
  }) : _audioPlayer = audioPlayer,
       _audioPlayerEngine = initialAudioEngine,
       _assetManager = assetManager ?? TtsAssetManager(_service),
       _telemetryTracker = telemetryTracker ?? EngineTelemetryTracker(),
       _deviceSpecs = deviceSpecs ?? DeviceComputeSpecs.detect(),
       _computeBackend = initialComputeBackend,
       _localEngine = initialLocalEngine,
       _localVoice = _normalizeVoiceForEngine(
         initialLocalEngine,
         initialLocalVoice,
       ),
       _viPocketScales = initialViPocketScales,
       _onComputeBackendChanged = onComputeBackendChanged,
       _onThreadsChanged = onThreadsChanged,
       _onLocalEngineChanged = onLocalEngineChanged,
       _onLocalVoiceChanged = onLocalVoiceChanged,
       _onViPocketScalesChanged = onViPocketScalesChanged,
       _onLocalVoiceOrEngineChanged = onLocalVoiceOrEngineChanged,
       _remoteClient = remoteClient,
       _providerMode = initialProviderMode,
       _remoteConfig = initialRemoteConfig,
       _onProviderModeChanged = onProviderModeChanged,
       _onRemoteConfigChanged = onRemoteConfigChanged,
       _onRemoteVoiceOrProviderChanged = onRemoteVoiceOrProviderChanged {
    _threads = _deviceSpecs.clampThreads(
      initialThreads ?? _deviceSpecs.recommendedThreads,
    );
    _synthesisScheduler =
        synthesisScheduler ??
        SynthesisScheduler(
          speechService: _service,
          telemetryTracker: _telemetryTracker,
        );
    _synthesisScheduler.configureComputeProviders(
      threadsProvider: () => _threads,
      backendProvider: () => _computeBackend,
      localEngineProvider: () => _localEngine,
      localVoiceProvider: () => _localVoice,
      localAssetRootResolver: (engine) =>
          _assetManager.resolveAssetRootForEngine(engine),
    );
    _synthesisScheduler.configureRemoteProvider(
      remoteClient: _remoteClient,
      providerModeProvider: () => _providerMode,
      remoteConfigProvider: () => _remoteConfig,
    );
    _previewSub = _audioPlayer?.positionStream.listen((snap) {
      final playing = snap.isPlaying && !snap.isCompleted;
      if (_isPreviewPlaying != playing) {
        _isPreviewPlaying = playing;
        notifyListeners();
      }
    });
  }

  final SpeechEngineService _service;
  final AudioPlayerBackend? _audioPlayer;
  final TtsAssetManager _assetManager;
  final EngineTelemetryTracker _telemetryTracker;
  final DeviceComputeSpecs _deviceSpecs;
  final Future<void> Function(ComputeBackendPreference)?
  _onComputeBackendChanged;
  final Future<void> Function(int)? _onThreadsChanged;
  final Future<void> Function(LocalTtsEngineKind)? _onLocalEngineChanged;
  final Future<void> Function(String)? _onLocalVoiceChanged;
  final Future<void> Function({
    required double noiseScale,
    required double lengthScale,
    required double noiseScaleW,
  })? _onViPocketScalesChanged;
  final Future<void> Function()? _onLocalVoiceOrEngineChanged;
  final Future<void> Function(TtsProviderMode)? _onProviderModeChanged;
  final Future<void> Function(RemoteTtsConfig)? _onRemoteConfigChanged;
  final Future<void> Function()? _onRemoteVoiceOrProviderChanged;
  late final SynthesisScheduler _synthesisScheduler;
  OpenAiRemoteTtsClient? _remoteClient;
  AudioPlayerEngine _audioPlayerEngine;
  ComputeBackendPreference _computeBackend;
  LocalTtsEngineKind _localEngine;
  String _localVoice;
  ViPocketScales _viPocketScales;
  TtsProviderMode _providerMode;
  RemoteTtsConfig _remoteConfig;
  bool _isFetchingRemoteCatalog = false;
  String? _remoteDiscoveryError;
  String? _remoteStatusMessage;
  VoidCallback? _activeRemotePreviewCancel;

  OpenAiRemoteTtsClient get remoteClient =>
      _remoteClient ??= OpenAiRemoteTtsClient();
  TtsAssetManager get assetManager => _assetManager;
  EngineTelemetryTracker get telemetryTracker => _telemetryTracker;
  DeviceComputeSpecs get deviceSpecs => _deviceSpecs;
  ComputeBackendPreference get computeBackend => _computeBackend;
  LocalTtsEngineKind get localEngine => _localEngine;
  String get localVoice => _localVoice;
  ViPocketScales get viPocketScales => _viPocketScales;
  List<String> get availableLocalVoices => switch (_localEngine) {
    LocalTtsEngineKind.vieNeuV3Turbo => const <String>['ngoc_huyen'],
    LocalTtsEngineKind.viPocketV1 => const <String>['vipocket_v1'],
  };
  String get effectiveLocalCacheVoiceId => switch (_localEngine) {
    LocalTtsEngineKind.vieNeuV3Turbo => 'ngoc_huyen',
    LocalTtsEngineKind.viPocketV1 =>
      'vipocket_v1:n${_viPocketScales.noiseScale.toStringAsFixed(3)}'
          '_l${_viPocketScales.lengthScale.toStringAsFixed(3)}'
          '_w${_viPocketScales.noiseScaleW.toStringAsFixed(3)}',
  };
  int get activeSampleRate {
    if (_engineStatus.sampleRate > 0 &&
        _engineStatus.activeEngine == _localEngine) {
      return _engineStatus.sampleRate;
    }
    return _localEngine == LocalTtsEngineKind.vieNeuV3Turbo ? 48000 : 24000;
  }
  TtsProviderMode get providerMode => _providerMode;
  RemoteTtsConfig get remoteConfig => _remoteConfig;
  bool get isRemoteMode => _providerMode == TtsProviderMode.remoteOpenAi;
  bool get isFetchingRemoteCatalog => _isFetchingRemoteCatalog;
  String? get remoteDiscoveryError => _remoteDiscoveryError;
  String? get remoteStatusMessage => _remoteStatusMessage;

  StreamSubscription<EngineStatus>? _statusSub;
  StreamSubscription<StreamingMetricsEvent>? _metricsSub;
  StreamSubscription<PlaybackPositionSnapshot>? _previewSub;

  String _assetRoot = '';
  late int _threads;
  AssetStatus? _assetStatus;
  EngineStatus _engineStatus = const EngineStatus(
    phase: EnginePhase.uninitialized,
    threads: 4,
    buildVersion: 'unknown',
    activeEngine: LocalTtsEngineKind.vieNeuV3Turbo,
    activeVoice: 'ngoc_huyen',
    sampleRate: 48000,
  );
  StreamingMetricsEvent? _metrics;
  String _phonemesPreview = '(waiting)';
  final List<String> _logs = <String>[];
  bool _bootstrapped = false;
  bool _isPreviewPlaying = false;

  String get assetRoot => _assetRoot;
  int get threads => _threads;
  AssetStatus? get assetStatus => _assetStatus;
  EngineStatus get engineStatus => _engineStatus;
  StreamingMetricsEvent? get metrics => _metrics;
  String get phonemesPreview => _phonemesPreview;
  List<String> get logs => List.unmodifiable(_logs);
  bool get bootstrapped => _bootstrapped;
  bool get isPreviewPlaying => _isPreviewPlaying;
  AudioPlayerEngine get audioPlayerEngine => _audioPlayerEngine;

  Future<void> setAudioPlayerEngine(AudioPlayerEngine engine) async {
    if (_audioPlayerEngine == engine) return;
    _audioPlayerEngine = engine;
    _isPreviewPlaying = false;
    final player = _audioPlayer;
    if (player is SwitchableAudioPlayerBackend) {
      await player.switchEngine(engine);
    } else {
      await player?.stop();
    }
    notifyListeners();
  }

  bool get isBusy =>
      _engineStatus.phase == EnginePhase.initializing ||
      _engineStatus.phase == EnginePhase.synthesizing ||
      _engineStatus.phase == EnginePhase.stopping;

  bool get canInitialize => (_assetStatus?.allReady ?? false) && !isBusy;
  bool get canSpeak => isRemoteMode
      ? _remoteConfig.isConfigured && !isBusy
      : _engineStatus.phase == EnginePhase.ready;
  bool get canStop =>
      _engineStatus.phase == EnginePhase.synthesizing ||
      _isPreviewPlaying ||
      _activeRemotePreviewCancel != null;

  Future<void> bootstrap() async {
    if (_bootstrapped) return;
    _bootstrapped = true;

    _statusSub = _service.subscribeStatus().listen(
      _onStatusEvent,
      onError: (Object err) => _appendLog('Status stream error: $err'),
    );
    _metricsSub = _service.subscribeMetrics().listen(
      _onMetricsEvent,
      onError: (Object err) => _appendLog('Metrics stream error: $err'),
    );

    try {
      _assetRoot = await _assetManager.resolveAssetRootForEngine(_localEngine);
      await verifyAssets(_assetRoot);
      await _service.setViPocketScales(_viPocketScales);
      _engineStatus = await _service.getStatus();
      _telemetryTracker.setActiveBackend(_engineStatus.activeBackend);
    } catch (err) {
      _appendLog('Bootstrap failed: $err');
    }
    notifyListeners();
  }

  /// Automatically initializes the offline TTS engine in the background when
  /// [TtsProviderMode.local] is active and all required model assets are already
  /// present on disk. Skips local initialization completely in remote mode.
  Future<void> autoInitializeIfReady() async {
    if (isRemoteMode) {
      _appendLog('Remote OpenAI mode active: skipped local GGUF auto-init.');
      return;
    }
    await bootstrap();
    if ((_assetStatus?.allReady ?? false) &&
        _engineStatus.phase == EnginePhase.uninitialized) {
      await initializeEngine(_assetRoot);
    }
  }

  Future<void> setProviderMode(TtsProviderMode mode) async {
    if (_providerMode == mode) return;
    await stop();
    _providerMode = mode;
    final player = _audioPlayer;
    if (player is SwitchableAudioPlayerBackend) {
      await player.setPreferSoLoudOverride(isRemoteMode);
    }
    notifyListeners();
    await _onProviderModeChanged?.call(mode);
    await _onRemoteVoiceOrProviderChanged?.call();
  }

  Future<void> updateRemoteConfig(
    RemoteTtsConfig config, {
    bool notifyVoiceChange = false,
  }) async {
    _remoteConfig = config;
    _remoteDiscoveryError = null;
    notifyListeners();
    await _onRemoteConfigChanged?.call(config);
    if (notifyVoiceChange) {
      await _onRemoteVoiceOrProviderChanged?.call();
    }
  }

  Future<bool> fetchRemoteCatalog() async {
    if (OpenAiEndpointUrls.tryResolve(_remoteConfig.baseUrl) == null) {
      _remoteDiscoveryError = 'URL endpoint không hợp lệ.';
      _remoteStatusMessage = null;
      notifyListeners();
      return false;
    }

    _isFetchingRemoteCatalog = true;
    _remoteDiscoveryError = null;
    _remoteStatusMessage = null;
    notifyListeners();

    try {
      final client = remoteClient;
      final models = await client.fetchModels(_remoteConfig);
      final catalog = await client.fetchVoices(_remoteConfig);

      final currentModel = _remoteConfig.model.trim();
      final nextModel =
          (currentModel.isNotEmpty &&
              (models.isEmpty || models.contains(currentModel)))
          ? currentModel
          : (models.isNotEmpty ? models.first : currentModel);

      final currentVoice = _remoteConfig.voice.trim();
      final hasCurrentVoice =
          currentVoice.isNotEmpty &&
          (catalog.voices.isEmpty ||
              catalog.voices.any((v) => v.id == currentVoice));
      final nextVoice = hasCurrentVoice
          ? currentVoice
          : ((catalog.defaultVoiceId != null &&
                    catalog.defaultVoiceId!.isNotEmpty)
                ? catalog.defaultVoiceId!
                : (catalog.voices.isNotEmpty
                      ? catalog.voices.first.id
                      : currentVoice));

      _remoteConfig = _remoteConfig.copyWith(
        model: nextModel,
        voice: nextVoice,
        cachedModels: models,
        cachedVoices: catalog.voices,
      );
      _remoteStatusMessage =
          'Đã tải ${models.length} model và ${catalog.voices.length} giọng đọc.';
      _appendLog(_remoteStatusMessage!);
      await _onRemoteConfigChanged?.call(_remoteConfig);
      await _onRemoteVoiceOrProviderChanged?.call();
      return true;
    } on RemoteTtsException catch (err) {
      _remoteDiscoveryError = err.message;
      _appendLog('Remote discovery failed: ${err.message}');
      return false;
    } catch (err) {
      _remoteDiscoveryError = 'Lỗi kết nối endpoint: $err';
      _appendLog('Remote discovery error: $err');
      return false;
    } finally {
      _isFetchingRemoteCatalog = false;
      notifyListeners();
    }
  }

  Future<bool> downloadAssets({String? baseUrl}) async {
    final target = _assetRoot.isNotEmpty
        ? _assetRoot
        : await _assetManager.resolveAssetRootForEngine(_localEngine);
    final ok = await _assetManager.downloadMissingAssets(
      engine: _localEngine,
      targetRoot: target,
      baseUrlOverride: baseUrl,
    );
    await verifyAssets(target);
    return ok;
  }

  Future<void> deleteDownloadedAssets() async {
    final target = _assetRoot.isNotEmpty
        ? _assetRoot
        : await _assetManager.resolveAssetRootForEngine(_localEngine);
    await _assetManager.deleteDownloadedAssets(
      engine: _localEngine,
      targetRoot: target,
    );
    await verifyAssets(target);
  }

  Future<void> verifyAssets(String root) async {
    _assetRoot = root.trim();
    try {
      _assetStatus = await _assetManager.checkAssetsForEngine(
        engine: _localEngine,
        voiceId: _localVoice,
        customRoot: _assetRoot,
      );
    } catch (err) {
      _appendLog('checkAssets failed: $err');
    }
    notifyListeners();
  }

  /// Re-resolves the local asset root for the active engine and refreshes
  /// on-disk readiness.
  Future<void> refreshLocalAssets() async {
    try {
      _assetRoot = await _assetManager.resolveAssetRootForEngine(_localEngine);
    } catch (err) {
      _appendLog('resolveAssetRootForEngine failed: $err');
    }
    await verifyAssets(_assetRoot);
  }

  static String _normalizeVoiceForEngine(
    LocalTtsEngineKind engine,
    String voice,
  ) {
    switch (engine) {
      case LocalTtsEngineKind.vieNeuV3Turbo:
        return 'ngoc_huyen';
      case LocalTtsEngineKind.viPocketV1:
        return 'vipocket_v1';
    }
  }

  Future<void> setLocalEngine(LocalTtsEngineKind engine) async {
    if (_localEngine == engine) return;
    await stop();
    final wasInitialized = _engineStatus.phase == EnginePhase.ready;
    _localEngine = engine;
    final nextVoice = _normalizeVoiceForEngine(engine, _localVoice);
    final voiceChanged = nextVoice != _localVoice;
    _localVoice = nextVoice;
    _telemetryTracker.reset();
    _assetRoot = await _assetManager.resolveAssetRootForEngine(engine);
    await verifyAssets(_assetRoot);
    await _onLocalEngineChanged?.call(engine);
    if (voiceChanged) {
      await _onLocalVoiceChanged?.call(_localVoice);
    }
    await _onLocalVoiceOrEngineChanged?.call();
    if (wasInitialized && (_assetStatus?.allReady ?? false)) {
      await initializeEngine(_assetRoot, forceReinit: true);
    }
  }

  Future<void> setViPocketScales({
    double? noiseScale,
    double? lengthScale,
    double? noiseScaleW,
  }) async {
    final next = ViPocketScales(
      noiseScale: (noiseScale ?? _viPocketScales.noiseScale).clamp(0.0, 5.0),
      lengthScale: (lengthScale ?? _viPocketScales.lengthScale).clamp(0.25, 4.0),
      noiseScaleW: (noiseScaleW ?? _viPocketScales.noiseScaleW).clamp(0.0, 5.0),
    );
    if (next == _viPocketScales) return;
    _viPocketScales = next;
    notifyListeners();
    await _service.setViPocketScales(next);
    await _onViPocketScalesChanged?.call(
      noiseScale: next.noiseScale,
      lengthScale: next.lengthScale,
      noiseScaleW: next.noiseScaleW,
    );
    await _onLocalVoiceOrEngineChanged?.call();
  }

  Future<void> resetViPocketScales() => setViPocketScales(
    noiseScale: 0.667,
    lengthScale: 1.0,
    noiseScaleW: 0.45,
  );

  Future<void> setLocalVoice(String voice) async {
    final normalized = _normalizeVoiceForEngine(_localEngine, voice);
    if (_localVoice == normalized) return;
    await stop();
    final wasInitialized = _engineStatus.phase == EnginePhase.ready;
    _localVoice = normalized;
    _telemetryTracker.reset();
    await verifyAssets(_assetRoot);
    await _onLocalVoiceChanged?.call(normalized);
    await _onLocalVoiceOrEngineChanged?.call();
    if (wasInitialized && (_assetStatus?.allReady ?? false)) {
      await initializeEngine(_assetRoot, forceReinit: true);
    }
  }

  Future<void> setThreads(int value) async {
    final clamped = _deviceSpecs.clampThreads(value);
    if (_threads == clamped) return;
    _threads = clamped;
    _telemetryTracker.reset();
    notifyListeners();
    await _onThreadsChanged?.call(clamped);
    await _reinitIfInitialized();
  }

  Future<void> setComputeBackend(ComputeBackendPreference backend) async {
    if (_computeBackend == backend) return;
    _computeBackend = backend;
    _telemetryTracker.reset();
    notifyListeners();
    await _onComputeBackendChanged?.call(backend);
    await _reinitIfInitialized();
  }

  Future<void> _reinitIfInitialized() async {
    if (!(_assetStatus?.allReady ?? false)) return;
    if (_engineStatus.phase == EnginePhase.uninitialized) return;
    final targetRoot = _assetRoot.isNotEmpty
        ? _assetRoot
        : await _assetManager.resolveAssetRoot();
    await initializeEngine(targetRoot, forceReinit: true);
  }

  Future<void> initializeEngine(
    String root, {
    bool forceReinit = false,
  }) async {
    _assetRoot = root.trim();
    final wasReady = _engineStatus.phase == EnginePhase.ready;
    _appendLog(
      'Initializing engine (backend=${_computeBackend.name}, threads=$_threads)...',
    );
    _engineStatus = EngineStatus(
      phase: EnginePhase.initializing,
      assetRoot: _assetRoot,
      threads: _threads,
      buildVersion: _engineStatus.buildVersion,
      activeBackend: _engineStatus.activeBackend,
      backendFallbackReason: _engineStatus.backendFallbackReason,
      activeEngine: _engineStatus.activeEngine,
      activeVoice: _engineStatus.activeVoice,
      sampleRate: _engineStatus.sampleRate,
    );
    notifyListeners();

    try {
      final shouldReinit =
          forceReinit ||
          wasReady ||
          _telemetryTracker.activeBackend != null ||
          _engineStatus.activeEngine != _localEngine ||
          _engineStatus.activeVoice != _localVoice;
      final ready = shouldReinit
          ? await _synthesisScheduler.reinitEngine(
              assetRoot: _assetRoot,
              threads: _threads,
              backend: _computeBackend,
              engine: _localEngine,
              voiceId: _localVoice,
              onBackendDetected: _telemetryTracker.setActiveBackend,
              onStatusResolved: (status) => _engineStatus = status,
            )
          : await _synthesisScheduler.ensureEngineReady(
              assetRoot: _assetRoot,
              threads: _threads,
              backend: _computeBackend,
              engine: _localEngine,
              voiceId: _localVoice,
              onBackendDetected: _telemetryTracker.setActiveBackend,
              onStatusResolved: (status) => _engineStatus = status,
            );
      _appendLog(
        ready ? 'Engine initialized and warm.' : 'Engine init incomplete.',
      );
    } catch (err) {
      _appendLog('initEngine failed: $err');
      try {
        _engineStatus = await _service.getStatus();
        _telemetryTracker.setActiveBackend(_engineStatus.activeBackend);
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> speak(String text) async {
    if (isRemoteMode) {
      await _speakRemote(text);
      return;
    }
    _metrics = null;
    notifyListeners();
    try {
      final previewPath = p.join(
        Directory.systemTemp.path,
        'onas_tts_preview.wav',
      );
      final sw = Stopwatch()..start();
      final wav = await _synthesisScheduler.synthesizeToWav(
        ownerId: 'preview',
        priority: SynthesisPriority.high,
        text: text,
        cacheWavPath: previewPath,
        trailingPauseMs: 0,
      );
      sw.stop();
      if (wav != null && wav.durationMs > BigInt.zero) {
        _telemetryTracker.recordSynthesis(
          synthMs: sw.elapsedMilliseconds.clamp(1, 1 << 30),
          audioMs: wav.durationMs.toInt(),
          ttfaMs: _metrics?.ttfaMs,
        );
      }
      if (wav != null && _audioPlayer != null) {
        await _audioPlayer.setQueue(
          [
            AudioQueueItem(
              filePath: wav.filePath,
              tag: const PlaybackSegmentTag(segmentId: 'tts_preview'),
            ),
          ],
          initialIndex: 0,
          initialPositionMs: 0,
          autoPlay: true,
        );
      }
    } catch (err) {
      _appendLog('speak failed: $err');
      notifyListeners();
    }
  }

  Future<void> _speakRemote(String text) async {
    await stop();
    if (!_remoteConfig.isConfigured) {
      _appendLog('Remote TTS chưa được cấu hình endpoint/model.');
      notifyListeners();
      return;
    }
    final player = _audioPlayer;
    if (player == null) return;

    try {
      final sw = Stopwatch()..start();
      final stream = await remoteClient.streamSpeechPcm(
        config: _remoteConfig,
        text: text,
      );
      _activeRemotePreviewCancel = stream.cancel;
      _isPreviewPlaying = true;
      notifyListeners();

      await player.setQueue(
        [
          AudioQueueItem(
            tag: const PlaybackSegmentTag(segmentId: 'tts_remote_preview'),
            pcmStream: PcmAudioStreamSpec(
              pcmStream: stream.pcmChunks,
              sampleRate: stream.sampleRate,
              channels: stream.channels,
              onCancel: () {
                _activeRemotePreviewCancel = null;
                stream.cancel();
              },
              onStreamComplete: (totalBytes) {
                sw.stop();
                _activeRemotePreviewCancel = null;
                final bytesPerSec = stream.sampleRate * stream.channels * 2;
                final durSec = bytesPerSec > 0 ? totalBytes / bytesPerSec : 0.0;
                _appendLog(
                  'Remote preview streamed: ${durSec.toStringAsFixed(2)}s '
                  'in ${sw.elapsedMilliseconds}ms',
                );
                notifyListeners();
              },
              onError: (err) {
                _activeRemotePreviewCancel = null;
                _isPreviewPlaying = false;
                _appendLog('Remote preview error: $err');
                notifyListeners();
              },
            ),
          ),
        ],
        initialIndex: 0,
        initialPositionMs: 0,
        autoPlay: true,
      );
    } catch (err) {
      _activeRemotePreviewCancel = null;
      _isPreviewPlaying = false;
      _appendLog('Remote speak failed: $err');
      notifyListeners();
    }
  }

  Future<void> stop() async {
    try {
      final remoteCancel = _activeRemotePreviewCancel;
      _activeRemotePreviewCancel = null;
      remoteCancel?.call();
      _synthesisScheduler.cancelOwner('preview');
      await _audioPlayer?.stop();
      _isPreviewPlaying = false;
      _appendLog('Stop requested: synthesis cancelled and preview stopped.');
    } catch (err) {
      _appendLog('stop failed: $err');
    }
    notifyListeners();
  }

  void _onStatusEvent(EngineStatus status) {
    _engineStatus = status;
    _telemetryTracker.setActiveBackend(status.activeBackend);
    if (status.lastError != null && status.lastError!.isNotEmpty) {
      _appendLog('ERROR: ${status.lastError}');
    }
    notifyListeners();
  }

  void _onMetricsEvent(StreamingMetricsEvent event) {
    _metrics = event;
    if (event.phonemesPreview != null && event.phonemesPreview!.isNotEmpty) {
      _phonemesPreview = event.phonemesPreview!;
    }
    if (event.phase == 'completed' || event.phase == 'cancelled') {
      final ttfa = event.ttfaMs?.toStringAsFixed(0) ?? '—';
      final rtf = event.rtf?.toStringAsFixed(3) ?? '—';
      _appendLog(
        'Run ${event.phase}: TTFA=${ttfa}ms, frames=${event.frames}, '
        'audio=${event.audioDurationS.toStringAsFixed(2)}s, '
        'elapsed=${event.elapsedS.toStringAsFixed(2)}s, '
        'RTF=$rtf',
      );
    }
    if (event.error != null && event.error!.isNotEmpty) {
      _appendLog('ERROR: ${event.error}');
    }
    notifyListeners();
  }

  void _appendLog(String message) {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final ss = now.second.toString().padLeft(2, '0');
    _logs.insert(0, '[$hh:$mm:$ss] $message');
    if (_logs.length > 50) {
      _logs.removeLast();
    }
  }

  @override
  void dispose() {
    _statusSub?.cancel();
    _metricsSub?.cancel();
    _previewSub?.cancel();
    super.dispose();
  }
}
