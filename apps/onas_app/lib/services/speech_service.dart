import '../src/rust/api.dart' as rust_api;
import '../src/rust/engine.dart';
import '../src/rust/vipocket_onnx.dart';

export '../src/rust/engine.dart'
    show
        AssetFileStatus,
        AssetStatus,
        ComputeBackendPreference,
        EnginePhase,
        EngineStatus,
        LocalTtsEngineKind,
        StreamingMetricsEvent;
export '../src/rust/vipocket_onnx.dart' show ViPocketScales;

/// Abstract contract for the pure 1x speech synthesis engine, allowing `mockito`
/// injection in unit and widget tests without loading native libraries.
abstract class SpeechEngineService {
  Future<String> defaultAssetRoot();

  Future<void> setViPocketScales(ViPocketScales scales);

  Future<AssetStatus> checkAssets(String assetRoot);

  Future<AssetStatus> checkAssetsForEngine({
    required String assetRoot,
    required LocalTtsEngineKind engine,
    required String voiceId,
  });

  Future<EngineStatus> getStatus();

  Future<EngineStatus> initEngine({
    required String assetRoot,
    required int threads,
    ComputeBackendPreference backend = ComputeBackendPreference.cpu,
    LocalTtsEngineKind engine = LocalTtsEngineKind.vieNeuV3Turbo,
    String voiceId = 'ngoc_huyen',
  });

  Future<rust_api.WavCacheInfo?> synthesizeToWav({
    required String text,
    required String cacheWavPath,
    int trailingPauseMs = 0,
  });

  Future<void> cancelSynthesis();

  Future<rust_api.WavCacheInfo> writeSilenceWav({
    required String outputPath,
    required int durationMs,
    int sampleRate = 48000,
  });

  Future<rust_api.MergedChapterInfo> mergeChapterWav({
    required List<rust_api.MergeSegmentRequest> segments,
    required String outputPath,
    required int defaultSampleRate,
  });

  Stream<EngineStatus> subscribeStatus();

  Stream<StreamingMetricsEvent> subscribeMetrics();

  Future<void> setRouterTelemetryEnabled({
    required bool enabled,
    bool includePhonemes = false,
  });

  Stream<String> subscribeRouterTelemetry();
}

class FrbSpeechEngineService implements SpeechEngineService {
  @override
  Future<String> defaultAssetRoot() => rust_api.defaultAssetRoot();

  @override
  Future<void> setViPocketScales(ViPocketScales scales) =>
      rust_api.setVipocketScales(scales: scales);

  @override
  Future<AssetStatus> checkAssets(String assetRoot) =>
      rust_api.checkAssets(assetRoot: assetRoot);

  @override
  Future<AssetStatus> checkAssetsForEngine({
    required String assetRoot,
    required LocalTtsEngineKind engine,
    required String voiceId,
  }) => rust_api.checkAssetsForEngine(
    assetRoot: assetRoot,
    engineKind: engine,
    voiceId: voiceId,
  );

  @override
  Future<EngineStatus> getStatus() => rust_api.getStatus();

  @override
  Future<EngineStatus> initEngine({
    required String assetRoot,
    required int threads,
    ComputeBackendPreference backend = ComputeBackendPreference.cpu,
    LocalTtsEngineKind engine = LocalTtsEngineKind.vieNeuV3Turbo,
    String voiceId = 'ngoc_huyen',
  }) {
    if (engine == LocalTtsEngineKind.vieNeuV3Turbo && voiceId == 'ngoc_huyen') {
      return rust_api.initEngine(
        assetRoot: assetRoot,
        threads: threads,
        backend: backend,
      );
    }
    return rust_api.initEngineWithOptions(
      assetRoot: assetRoot,
      threads: threads,
      backend: backend,
      engineKind: engine,
      voiceId: voiceId,
    );
  }

  @override
  Future<rust_api.WavCacheInfo?> synthesizeToWav({
    required String text,
    required String cacheWavPath,
    int trailingPauseMs = 0,
  }) => rust_api.synthesizeToWav(
    text: text,
    cacheWavPath: cacheWavPath,
    trailingPauseMs: trailingPauseMs,
  );

  @override
  Future<void> cancelSynthesis() => rust_api.cancelSynthesis();

  @override
  Future<rust_api.WavCacheInfo> writeSilenceWav({
    required String outputPath,
    required int durationMs,
    int sampleRate = 48000,
  }) => rust_api.writeSilenceWav(
    outputPath: outputPath,
    durationMs: durationMs,
    sampleRate: sampleRate,
  );

  @override
  Future<rust_api.MergedChapterInfo> mergeChapterWav({
    required List<rust_api.MergeSegmentRequest> segments,
    required String outputPath,
    required int defaultSampleRate,
  }) => rust_api.mergeChapterWav(
    segments: segments,
    outputPath: outputPath,
    defaultSampleRate: defaultSampleRate,
  );

  @override
  Stream<EngineStatus> subscribeStatus() => rust_api.subscribeStatus();

  @override
  Stream<StreamingMetricsEvent> subscribeMetrics() =>
      rust_api.subscribeMetrics();

  @override
  Future<void> setRouterTelemetryEnabled({
    required bool enabled,
    bool includePhonemes = false,
  }) => rust_api.setRouterTelemetryEnabled(
    enabled: enabled,
    includePhonemes: includePhonemes,
  );

  @override
  Stream<String> subscribeRouterTelemetry() =>
      rust_api.subscribeRouterTelemetry();
}
