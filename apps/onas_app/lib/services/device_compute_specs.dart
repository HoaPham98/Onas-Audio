import 'dart:io';

/// Device hardware capabilities used to size TTS compute defaults and controls.
class DeviceComputeSpecs {
  const DeviceComputeSpecs({
    required this.logicalCores,
    required this.isApplePlatform,
  }) : assert(logicalCores >= 1);

  factory DeviceComputeSpecs.detect() {
    final cores = Platform.numberOfProcessors.clamp(1, 128);
    return DeviceComputeSpecs(
      logicalCores: cores,
      isApplePlatform: Platform.isMacOS || Platform.isIOS,
    );
  }

  final int logicalCores;
  final bool isApplePlatform;

  /// Recommended CPU threads for VieNeu-TTS v3 Turbo:
  /// uses `logicalCores` on dual-core devices, otherwise half the logical cores
  /// clamped to `[2, 8]` to avoid thread-sync overhead on high-core CPUs.
  int get recommendedThreads {
    if (logicalCores <= 2) return logicalCores;
    return (logicalCores ~/ 2).clamp(2, 8).clamp(1, logicalCores);
  }

  int clampThreads(int threads) => threads.clamp(1, logicalCores);

  String get platformGpuLabel =>
      isApplePlatform ? 'Metal (GPU)' : 'Vulkan (GPU)';
}
