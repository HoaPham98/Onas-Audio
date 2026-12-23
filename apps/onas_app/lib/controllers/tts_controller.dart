import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../services/audio_player_backend.dart';
import '../services/device_compute_specs.dart';
import '../services/engine_telemetry_tracker.dart';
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
    bool? isMobilePlatform,
  }) : _audioPlayer = audioPlayer,
       _audioPlayerEngine = initialAudioEngine,
       _assetManager = assetManager ?? TtsAssetManager(_service),
       _telemetryTracker = telemetryTracker ?? EngineTelemetryTracker(),
       _deviceSpecs = deviceSpecs ?? DeviceComputeSpecs.detect(),
       _isMobilePlatform =
           isMobilePlatform ?? (Platform.isAndroid || Platform.isIOS),
       _computeBackend = initialComputeBackend,
       _localEngine = _normalizeEngineForPlatform(
         initialLocalEngine,
         isMobile: isMobilePlatform ?? (Platform.isAndroid || Platform.isIOS),
       ),
       _localVoice = _normalizeVoiceForEngine(
         _normalizeEngineForPlatform(
           initialLocalEngine,
           isMobile: isMobilePlatform ?? (Platform.isAndroid || Platform.isIOS),
         ),
         initialLocalVoice,
       ),
       _viPocketScales = ViPocketScales(
         noiseScale: initialViPocketScales.noiseScale,
         lengthScale: lockedLengthScaleFor(
           _normalizeEngineForPlatform(
             initialLocalEngine,
             isMobile: isMobilePlatform ?? (Platform.isAndroid || Platform.isIOS),
           ),
           _normalizeVoiceForEngine(
             _normalizeEngineForPlatform(
               initialLocalEngine,
               isMobile:
                   isMobilePlatform ?? (Platform.isAndroid || Platform.isIOS),
             ),
             initialLocalVoice,
           ),
         ),
         noiseScaleW: initialViPocketScales.noiseScaleW,
       ),
       _onComputeBackendChanged = onComputeBackendChanged,
       _onThreadsChanged = onThreadsChanged,
       _onLocalEngineChanged = onLocalEngineChanged,
       _onLocalVoiceChanged = onLocalVoiceChanged,
       _onViPocketScalesChanged = onViPocketScalesChanged,
       _onLocalVoiceOrEngineChanged = onLocalVoiceOrEngineChanged {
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
  final bool _isMobilePlatform;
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
  late final SynthesisScheduler _synthesisScheduler;
  AudioPlayerEngine _audioPlayerEngine;
  ComputeBackendPreference _computeBackend;
  LocalTtsEngineKind _localEngine;
  String _localVoice;
  ViPocketScales _viPocketScales;

  TtsAssetManager get assetManager => _assetManager;
  EngineTelemetryTracker get telemetryTracker => _telemetryTracker;
  DeviceComputeSpecs get deviceSpecs => _deviceSpecs;
  bool get isMobilePlatform => _isMobilePlatform;
  ComputeBackendPreference get computeBackend => _computeBackend;
  LocalTtsEngineKind get localEngine => _localEngine;
  String get localVoice => _localVoice;
  ViPocketScales get viPocketScales => _viPocketScales;
  List<String> get availableLocalVoices => switch (_localEngine) {
    LocalTtsEngineKind.vieNeuV3Turbo => const <String>['ngoc_huyen'],
    LocalTtsEngineKind.viPocketV1 => const <String>['vipocket_v1'],
    LocalTtsEngineKind.viPocketV2 => const <String>[
      'ngoc_huyen',
      'thien_tam_duc',
    ],
  };
  String get effectiveLocalCacheVoiceId {
    final n = _viPocketScales.noiseScale.toStringAsFixed(3);
    final l = lockedLengthScaleFor(
      _localEngine,
      _localVoice,
    ).toStringAsFixed(3);
    final w = _viPocketScales.noiseScaleW.toStringAsFixed(3);
    const revision = 'f3.1';
    return switch (_localEngine) {
      LocalTtsEngineKind.vieNeuV3Turbo => 'ngoc_huyen',
      LocalTtsEngineKind.viPocketV1 =>
        'vipocket_v1:$revision:n${n}_l${l}_w$w',
      LocalTtsEngineKind.viPocketV2 =>
        'vipocket_v2:$_localVoice:$revision:n${n}_l${l}_w$w',
    };
  }

  static LocalTtsEngineKind _normalizeEngineForPlatform(
    LocalTtsEngineKind engine, {
    required bool isMobile,
  }) {
    if (isMobile && engine == LocalTtsEngineKind.vieNeuV3Turbo) {
      return LocalTtsEngineKind.viPocketV1;
    }
    return engine;
  }

  static double lockedLengthScaleFor(LocalTtsEngineKind engine, String voice) {
    if (engine == LocalTtsEngineKind.viPocketV2 && voice == 'thien_tam_duc') {
      return 0.85;
    }
    return 1.0;
  }
  int get activeSampleRate {
    if (_engineStatus.sampleRate > 0 &&
        _engineStatus.activeEngine == _localEngine) {
      return _engineStatus.sampleRate;
    }
    return _localEngine == LocalTtsEngineKind.vieNeuV3Turbo ? 48000 : 24000;
  }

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
  bool get canSpeak => _engineStatus.phase == EnginePhase.ready;
  bool get canStop =>
      _engineStatus.phase == EnginePhase.synthesizing || _isPreviewPlaying;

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
  /// all required model assets are already present on disk.
  Future<void> autoInitializeIfReady() async {
    await bootstrap();
    if ((_assetStatus?.allReady ?? false) &&
        _engineStatus.phase == EnginePhase.uninitialized) {
      await initializeEngine(_assetRoot);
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
    final allReady = _assetStatus?.allReady ?? false;
    if (ok && allReady) {
      await initializeEngine(_assetRoot, forceReinit: true);
    } else if (!allReady) {
      _synthesisScheduler.invalidateEngineReady();
    }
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
    if (!(_assetStatus?.allReady ?? false)) {
      _synthesisScheduler.invalidateEngineReady();
    }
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
      case LocalTtsEngineKind.viPocketV2:
        return voice == 'thien_tam_duc' ? 'thien_tam_duc' : 'ngoc_huyen';
    }
  }

  Future<void> setLocalEngine(LocalTtsEngineKind engine) async {
    final effective = _normalizeEngineForPlatform(
      engine,
      isMobile: _isMobilePlatform,
    );
    if (_localEngine == effective) return;
    final wasInitialized = _engineStatus.phase != EnginePhase.uninitialized;
    await stop();
    _localEngine = effective;
    final nextVoice = _normalizeVoiceForEngine(effective, _localVoice);
    final voiceChanged = nextVoice != _localVoice;
    _localVoice = nextVoice;
    final lockedLength = lockedLengthScaleFor(effective, nextVoice);
    if (_viPocketScales.lengthScale != lockedLength) {
      _viPocketScales = ViPocketScales(
        noiseScale: _viPocketScales.noiseScale,
        lengthScale: lockedLength,
        noiseScaleW: _viPocketScales.noiseScaleW,
      );
      await _service.setViPocketScales(_viPocketScales);
    }
    _telemetryTracker.reset();
    _assetRoot = await _assetManager.resolveAssetRootForEngine(effective);
    await verifyAssets(_assetRoot);
    await _onLocalEngineChanged?.call(effective);
    if (voiceChanged) {
      await _onLocalVoiceChanged?.call(_localVoice);
    }
    await _onLocalVoiceOrEngineChanged?.call();
    await _reinitializeAfterSelectionIfReady(wasInitialized: wasInitialized);
  }

  Future<void> setViPocketScales({
    double? noiseScale,
    double? lengthScale,
    double? noiseScaleW,
  }) async {
    final next = ViPocketScales(
      noiseScale: (noiseScale ?? _viPocketScales.noiseScale).clamp(0.0, 5.0),
      lengthScale: lockedLengthScaleFor(_localEngine, _localVoice),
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
    lengthScale: lockedLengthScaleFor(_localEngine, _localVoice),
    noiseScaleW: 0.45,
  );

  Future<void> setLocalVoice(String voice) async {
    final normalized = _normalizeVoiceForEngine(_localEngine, voice);
    if (_localVoice == normalized) return;
    final wasInitialized = _engineStatus.phase != EnginePhase.uninitialized;
    await stop();
    _localVoice = normalized;
    final lockedLength = lockedLengthScaleFor(_localEngine, normalized);
    if (_viPocketScales.lengthScale != lockedLength) {
      _viPocketScales = ViPocketScales(
        noiseScale: _viPocketScales.noiseScale,
        lengthScale: lockedLength,
        noiseScaleW: _viPocketScales.noiseScaleW,
      );
      await _service.setViPocketScales(_viPocketScales);
    }
    _telemetryTracker.reset();
    await verifyAssets(_assetRoot);
    await _onLocalVoiceChanged?.call(normalized);
    await _onLocalVoiceOrEngineChanged?.call();
    await _reinitializeAfterSelectionIfReady(wasInitialized: wasInitialized);
  }

  Future<void> _reinitializeAfterSelectionIfReady({
    required bool wasInitialized,
  }) async {
    final allReady = _assetStatus?.allReady ?? false;
    if (!allReady) {
      _synthesisScheduler.invalidateEngineReady();
      return;
    }
    if (wasInitialized || _engineStatus.phase != EnginePhase.uninitialized) {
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
    _metrics = null;
    notifyListeners();
    try {
      final ready = await _synthesisScheduler.ensureEngineReady(
        assetRoot: _assetRoot.trim().isEmpty ? null : _assetRoot,
        threads: _threads,
        backend: _computeBackend,
        engine: _localEngine,
        voiceId: _localVoice,
        onBackendDetected: _telemetryTracker.setActiveBackend,
        onStatusResolved: (status) => _engineStatus = status,
      );
      if (!ready) {
        _appendLog(
          'speak aborted: engine is not ready for $_localEngine/$_localVoice.',
        );
        notifyListeners();
        return;
      }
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

  Future<void> stop() async {
    try {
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
