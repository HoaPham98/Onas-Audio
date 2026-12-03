import '../src/rust/api.dart' as rust_api;
import '../src/rust/engine.dart';

export '../src/rust/engine.dart'
    show
        AssetFileStatus,
        AssetStatus,
        EnginePhase,
        EngineStatus,
        StreamingMetricsEvent;

/// Abstract contract for the speech synthesis engine, allowing `mockito`
/// injection in unit and widget tests without loading native libraries.
abstract class SpeechEngineService {
  Future<String> defaultAssetRoot();

  Future<AssetStatus> checkAssets(String assetRoot);

  Future<EngineStatus> getStatus();

  Future<EngineStatus> initEngine({
    required String assetRoot,
    required int threads,
  });

  Future<void> speak(String text);

  Future<EngineStatus> stop();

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
  }) =>
      rust_api.initEngine(assetRoot: assetRoot, threads: threads);

  @override
  Future<void> speak(String text) => rust_api.speak(text: text);

  @override
  Future<EngineStatus> stop() => rust_api.stop();

  @override
  Stream<EngineStatus> subscribeStatus() => rust_api.subscribeStatus();

  @override
  Stream<StreamingMetricsEvent> subscribeMetrics() =>
      rust_api.subscribeMetrics();
}
