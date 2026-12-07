import '../src/rust/api.dart' as rust_api;
import '../src/rust/engine.dart';

export '../src/rust/engine.dart'
    show
        AssetFileStatus,
        AssetStatus,
        ComputeBackendPreference,
        EnginePhase,
        EngineStatus,
        StreamingMetricsEvent;

/// Abstract contract for the pure 1x speech synthesis engine, allowing `mockito`
/// injection in unit and widget tests without loading native libraries.
abstract class SpeechEngineService {
  Future<String> defaultAssetRoot();

  Future<AssetStatus> checkAssets(String assetRoot);

  Future<EngineStatus> getStatus();

  Future<EngineStatus> initEngine({
    required String assetRoot,
    required int threads,
    ComputeBackendPreference backend = ComputeBackendPreference.cpu,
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
}

class FrbSpeechEngineService implements SpeechEngineService {
  @override
  Future<String> defaultAssetRoot() => rust_api.defaultAssetRoot();

  @override
  Future<AssetStatus> checkAssets(String assetRoot) =>
      rust_api.checkAssets(assetRoot: assetRoot);

  @override
  Future<EngineStatus> getStatus() => rust_api.getStatus();

  @override
  Future<EngineStatus> initEngine({
    required String assetRoot,
    required int threads,
    ComputeBackendPreference backend = ComputeBackendPreference.cpu,
  }) => rust_api.initEngine(
    assetRoot: assetRoot,
    threads: threads,
    backend: backend,
  );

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
}
