import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/speech_service.dart';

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
  TtsController(this._service);

  final SpeechEngineService _service;

  StreamSubscription<EngineStatus>? _statusSub;
  StreamSubscription<StreamingMetricsEvent>? _metricsSub;

  String _assetRoot = '';
  int _threads = 4;
  AssetStatus? _assetStatus;
  EngineStatus _engineStatus = const EngineStatus(
    phase: EnginePhase.uninitialized,
    threads: 4,
    buildVersion: 'unknown',
  );
  StreamingMetricsEvent? _metrics;
  String _phonemesPreview = '(waiting)';
  final List<String> _logs = <String>[];
  bool _bootstrapped = false;

  String get assetRoot => _assetRoot;
  int get threads => _threads;
  AssetStatus? get assetStatus => _assetStatus;
  EngineStatus get engineStatus => _engineStatus;
  StreamingMetricsEvent? get metrics => _metrics;
  String get phonemesPreview => _phonemesPreview;
  List<String> get logs => List.unmodifiable(_logs);
  bool get bootstrapped => _bootstrapped;

  bool get isBusy =>
      _engineStatus.phase == EnginePhase.initializing ||
      _engineStatus.phase == EnginePhase.speaking ||
      _engineStatus.phase == EnginePhase.stopping;

  bool get canInitialize => (_assetStatus?.allReady ?? false) && !isBusy;
  bool get canSpeak => _engineStatus.phase == EnginePhase.ready;
  bool get canStop => _engineStatus.phase == EnginePhase.speaking;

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
      _assetRoot = await _service.defaultAssetRoot();
      await verifyAssets(_assetRoot);
      _engineStatus = await _service.getStatus();
    } catch (err) {
      _appendLog('Bootstrap failed: $err');
    }
    notifyListeners();
  }

  Future<void> verifyAssets(String root) async {
    _assetRoot = root.trim();
    try {
      _assetStatus = await _service.checkAssets(_assetRoot);
    } catch (err) {
      _appendLog('checkAssets failed: $err');
    }
    notifyListeners();
  }

  void setThreads(int value) {
    _threads = value;
    notifyListeners();
  }

  Future<void> initializeEngine(String root) async {
    _assetRoot = root.trim();
    _appendLog('Initializing engine (threads=$_threads)...');
    _engineStatus = EngineStatus(
      phase: EnginePhase.initializing,
      assetRoot: _assetRoot,
      threads: _threads,
      buildVersion: _engineStatus.buildVersion,
    );
    notifyListeners();

    try {
      _engineStatus = await _service.initEngine(
        assetRoot: _assetRoot,
        threads: _threads,
      );
      _appendLog('Engine initialized and warm.');
    } catch (err) {
      _appendLog('initEngine failed: $err');
      try {
        _engineStatus = await _service.getStatus();
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> speak(String text) async {
    _metrics = null;
    notifyListeners();
    try {
      await _service.speak(text);
    } catch (err) {
      _appendLog('speak failed: $err');
      notifyListeners();
    }
  }

  Future<void> stop() async {
    try {
      _engineStatus = await _service.stop();
      _appendLog('Stop requested: audio ring buffer flushed.');
    } catch (err) {
      _appendLog('stop failed: $err');
    }
    notifyListeners();
  }

  void _onStatusEvent(EngineStatus status) {
    _engineStatus = status;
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
    if (event.phase == 'completed' || event.phase == 'stopped') {
      final ttfa = event.ttfaMs?.toStringAsFixed(0) ?? '—';
      final rtf = event.rtf?.toStringAsFixed(3) ?? '—';
      _appendLog(
        'Run ${event.phase}: TTFA=${ttfa}ms, frames=${event.frames}, '
        'audio=${event.audioDurationS.toStringAsFixed(2)}s, '
        'elapsed=${event.elapsedS.toStringAsFixed(2)}s, '
        'RTF=$rtf, underruns=${event.underruns}',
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
    super.dispose();
  }
}
