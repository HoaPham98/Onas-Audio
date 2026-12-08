import 'package:flutter/foundation.dart';

/// User-configurable synthesis strategy for uncached audiobook chapters.
enum PlaybackSynthesisPolicy {
  auto('Tự động'),
  alwaysStream('Stream'),
  alwaysPrerender('Tạo trước');

  const PlaybackSynthesisPolicy(this.label);

  final String label;
}

/// Hybrid lookahead budget bounding prefetch by real playback seconds and
/// utterance counts.
@immutable
class PrefetchBudget {
  const PrefetchBudget({
    required this.targetRealSeconds,
    required this.minUtterances,
    required this.maxUtterances,
  });

  final int targetRealSeconds;
  final int minUtterances;
  final int maxUtterances;

  int get targetRealMs => targetRealSeconds * 1000;

  static const PrefetchBudget remoteDefault = PrefetchBudget(
    targetRealSeconds: 18,
    minUtterances: 2,
    maxUtterances: 6,
  );

  static const PrefetchBudget localNormal = PrefetchBudget(
    targetRealSeconds: 20,
    minUtterances: 2,
    maxUtterances: 6,
  );

  static const PrefetchBudget localDeepBuffer = PrefetchBudget(
    targetRealSeconds: 40,
    minUtterances: 4,
    maxUtterances: 8,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PrefetchBudget &&
          targetRealSeconds == other.targetRealSeconds &&
          minUtterances == other.minUtterances &&
          maxUtterances == other.maxUtterances;

  @override
  int get hashCode =>
      Object.hash(targetRealSeconds, minUtterances, maxUtterances);
}

/// Shared cumulative telemetry tracker for compute backend and weighted `avgRTF`
/// across both live test synthesis (`TtsController`) and audiobook playback
/// (`ChapterPlaybackCoordinator`).
class EngineTelemetryTracker extends ChangeNotifier {
  EngineTelemetryTracker({
    PlaybackSynthesisPolicy initialPolicy = PlaybackSynthesisPolicy.auto,
    int initialTotalSynthMs = 0,
    int initialTotalAudioMs = 0,
    int initialSampleCount = 0,
    double? initialLastTtfaMs,
    String? initialActiveBackend,
    Future<void> Function(PlaybackSynthesisPolicy)? onPolicyChanged,
    Future<void> Function(int synthMs, int audioMs, int samples, double? ttfaMs)?
    onTotalsChanged,
  }) : _policy = initialPolicy,
       _totalSynthMs = initialTotalSynthMs < 0 ? 0 : initialTotalSynthMs,
       _totalAudioMs = initialTotalAudioMs < 0 ? 0 : initialTotalAudioMs,
       _sampleCount = initialSampleCount < 0 ? 0 : initialSampleCount,
       _lastTtfaMs = initialLastTtfaMs,
       _activeBackend = initialActiveBackend,
       _onPolicyChanged = onPolicyChanged,
       _onTotalsChanged = onTotalsChanged;

  static const double deepBufferThresholdRtf = 0.85;
  static const double prerenderThresholdRtf = 1.30;

  final Future<void> Function(PlaybackSynthesisPolicy)? _onPolicyChanged;
  final Future<void> Function(
    int synthMs,
    int audioMs,
    int samples,
    double? ttfaMs,
  )?
  _onTotalsChanged;

  PlaybackSynthesisPolicy _policy;
  int _totalSynthMs;
  int _totalAudioMs;
  int _sampleCount;
  double? _lastTtfaMs;
  String? _activeBackend;

  PlaybackSynthesisPolicy get policy => _policy;
  int get totalSynthMs => _totalSynthMs;
  int get totalAudioMs => _totalAudioMs;
  int get sampleCount => _sampleCount;
  double? get lastTtfaMs => _lastTtfaMs;
  String? get activeBackend => _activeBackend;

  /// Weighted average Real-Time Factor (`totalSynthMs / totalAudioMs`), or `null`
  /// when no audio duration has been recorded yet.
  double? get avgRtf =>
      _totalAudioMs > 0 ? (_totalSynthMs / _totalAudioMs) : null;

  /// Resolves the hybrid time-budgeted lookahead window for the active provider
  /// mode and weighted `avgRtf`.
  PrefetchBudget effectivePrefetchBudget({required bool isRemoteMode}) {
    if (isRemoteMode) return PrefetchBudget.remoteDefault;
    if (_policy == PlaybackSynthesisPolicy.alwaysStream) {
      return PrefetchBudget.localNormal;
    }
    final rtf = avgRtf;
    if (rtf != null &&
        rtf >= deepBufferThresholdRtf &&
        rtf < prerenderThresholdRtf) {
      return PrefetchBudget.localDeepBuffer;
    }
    return PrefetchBudget.localNormal;
  }

  /// Adaptive lookahead window size for streaming chapters.
  int get effectiveLookaheadCount =>
      effectivePrefetchBudget(isRemoteMode: false).minUtterances;

  /// Whether uncached chapters should be pre-rendered to a chapter archive before
  /// starting playback.
  bool get shouldPrerenderChapter {
    if (_policy == PlaybackSynthesisPolicy.alwaysPrerender) return true;
    if (_policy == PlaybackSynthesisPolicy.alwaysStream) return false;
    final rtf = avgRtf;
    return rtf != null && _sampleCount > 0 && rtf >= prerenderThresholdRtf;
  }

  void setActiveBackend(String? backend) {
    final normalized = (backend != null && backend.trim().isNotEmpty)
        ? backend.trim().toLowerCase()
        : null;
    if (_activeBackend == normalized) return;
    _activeBackend = normalized;
    notifyListeners();
  }

  void setPolicy(PlaybackSynthesisPolicy policy) {
    if (_policy == policy) return;
    _policy = policy;
    notifyListeners();
    _onPolicyChanged?.call(policy);
  }

  void recordSynthesis({
    required int synthMs,
    required int audioMs,
    double? ttfaMs,
  }) {
    if (synthMs <= 0 || audioMs <= 0) return;
    _totalSynthMs += synthMs;
    _totalAudioMs += audioMs;
    _sampleCount += 1;
    if (ttfaMs != null && ttfaMs.isFinite && ttfaMs >= 0) {
      _lastTtfaMs = ttfaMs;
    }
    notifyListeners();
    _onTotalsChanged?.call(
      _totalSynthMs,
      _totalAudioMs,
      _sampleCount,
      _lastTtfaMs,
    );
  }

  void reset() {
    if (_totalSynthMs == 0 &&
        _totalAudioMs == 0 &&
        _sampleCount == 0 &&
        _lastTtfaMs == null) {
      return;
    }
    _totalSynthMs = 0;
    _totalAudioMs = 0;
    _sampleCount = 0;
    _lastTtfaMs = null;
    notifyListeners();
    _onTotalsChanged?.call(0, 0, 0, null);
  }
}
