import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:flutter_rust_bridge_hooks/flutter_rust_bridge_hooks.dart';

const String _frbBridgeAssetName = 'src/rust/frb_generated.io.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    final skipMarker = File.fromUri(
      input.packageRoot.resolve('.dart_tool/onas_skip_native'),
    );
    if (_isTruthyEnv('ONAS_SKIP_NATIVE_BUILD') || skipMarker.existsSync()) {
      return;
    }

    final targetOS = input.config.buildCodeAssets
        ? input.config.code.targetOS
        : OS.current;

    final envPrebuiltDir = Platform.environment['ONAS_PREBUILT_DIR']?.trim();
    final localPrebuiltDir = Directory.fromUri(
      input.packageRoot.resolve('.dart_tool/onas_prebuilt'),
    );
    final prebuiltDir = (envPrebuiltDir != null && envPrebuiltDir.isNotEmpty)
        ? envPrebuiltDir
        : (localPrebuiltDir.existsSync() ? localPrebuiltDir.path : null);
    if (prebuiltDir != null && prebuiltDir.isNotEmpty) {
      if (input.config.buildCodeAssets) {
        await _bundlePrebuiltNativeAssets(
          input: input,
          output: output,
          targetOS: targetOS,
          prebuiltDir: prebuiltDir,
        );
      }
      return;
    }

    final repoRoot = Directory.fromUri(input.packageRoot.resolve('../..')).path;
    final isDesktop = _isDesktopTarget(targetOS);
    final cargoEnv = <String, String>{};

    if (isDesktop) {
      final libName = targetOS.dylibFileName('audiocpp');
      final envAudiocppDir = Platform.environment['AUDIOCPP_BIN_DIR']?.trim();
      final audiocppBinDir = (envAudiocppDir != null && envAudiocppDir.isNotEmpty)
          ? envAudiocppDir
          : _resolveDefaultAudiocppBinDir(repoRoot, targetOS, libName);
      cargoEnv['AUDIOCPP_BIN_DIR'] = audiocppBinDir;

      if (input.config.buildCodeAssets) {
        await _bundleDynamicAudiocppAssets(
          input: input,
          output: output,
          targetOS: targetOS,
          binDir: audiocppBinDir,
        );
        await _bundleDesktopOnnxRuntime(
          input: input,
          output: output,
          targetOS: targetOS,
          repoRoot: repoRoot,
        );
      }
    }

    await FlutterRustBridgeNativeAssetsBuilder(
      cratePath: '../../crates/onas-core',
      extraCargoEnvironmentVariables: cargoEnv,
    ).run(input: input, output: output);
  });
}

bool _isDesktopTarget(OS targetOS) =>
    targetOS == OS.windows || targetOS == OS.linux || targetOS == OS.macOS;

bool _isTruthyEnv(String name) {
  final raw = Platform.environment[name]?.trim().toLowerCase();
  return raw == '1' || raw == 'true' || raw == 'yes';
}

Future<void> _bundlePrebuiltNativeAssets({
  required BuildInput input,
  required BuildOutputBuilder output,
  required OS targetOS,
  required String prebuiltDir,
}) async {
  final rustLibName = targetOS.dylibFileName('onas_core');
  await _copyAndAddCodeAsset(
    input: input,
    output: output,
    srcDir: prebuiltDir,
    fileName: rustLibName,
    assetName: _frbBridgeAssetName,
    missingHint: 'Set ONAS_PREBUILT_DIR to a directory containing $rustLibName.',
  );

  if (_isDesktopTarget(targetOS)) {
    await _bundleDynamicAudiocppAssets(
      input: input,
      output: output,
      targetOS: targetOS,
      binDir: prebuiltDir,
    );
    await _bundleDesktopOnnxRuntime(
      input: input,
      output: output,
      targetOS: targetOS,
      repoRoot: Directory.fromUri(input.packageRoot.resolve('../..')).path,
      prebuiltDir: prebuiltDir,
      requiredInBundle: true,
    );
  }
}

Future<void> _bundleDesktopOnnxRuntime({
  required BuildInput input,
  required BuildOutputBuilder output,
  required OS targetOS,
  required String repoRoot,
  String? prebuiltDir,
  bool requiredInBundle = false,
}) async {
  // On macOS, Flutter's `install_code_assets` runs `xcrun strip -x -S` on every
  // CodeAsset dylib, which fails on Microsoft's prebuilt `libonnxruntime.dylib`
  // ("string table not at the end of the file"). Moreover, `vipocket_onnx.rs`
  // looks for `Contents/Frameworks/libonnxruntime.dylib` directly, so macOS
  // stages `libonnxruntime.dylib` into `Contents/Frameworks/` in packaging.
  final fileName = switch (targetOS) {
    OS.windows => 'onnxruntime.dll',
    OS.linux => 'libonnxruntime.so',
    _ => '',
  };
  final targetSubdir = switch (targetOS) {
    OS.windows => 'windows-x64',
    OS.linux => 'linux-x64',
    OS.macOS => 'macos-arm64',
    _ => '',
  };
  if (fileName.isEmpty) return;

  final envDir = Platform.environment['ONNXRUNTIME_BIN_DIR']?.trim();
  final candidates = <String>[
    if (prebuiltDir != null && prebuiltDir.isNotEmpty) prebuiltDir,
    if (envDir != null && envDir.isNotEmpty) envDir,
    '$repoRoot${Platform.pathSeparator}third_party${Platform.pathSeparator}onnxruntime${Platform.pathSeparator}$targetSubdir',
  ];
  for (final dir in candidates) {
    final libFile = File('$dir${Platform.pathSeparator}$fileName');
    if (await libFile.exists()) {
      await _copyAndAddCodeAsset(
        input: input,
        output: output,
        srcDir: dir,
        fileName: fileName,
        assetName: 'onnxruntime',
        missingHint: '',
      );
      return;
    }
  }
  if (requiredInBundle) {
    throw StateError(
      'Prebuilt ONNX Runtime library not found ($fileName) in ONAS_PREBUILT_DIR ($prebuiltDir).',
    );
  }
}

Future<void> _bundleDynamicAudiocppAssets({
  required BuildInput input,
  required BuildOutputBuilder output,
  required OS targetOS,
  required String binDir,
}) async {
  final libName = targetOS.dylibFileName('audiocpp');
  await _copyAndAddCodeAsset(
    input: input,
    output: output,
    srcDir: binDir,
    fileName: libName,
    assetName: 'audiocpp',
    missingHint:
        'Set AUDIOCPP_BIN_DIR (or ONAS_PREBUILT_DIR) to the directory containing $libName.',
  );
}

Future<void> _copyAndAddCodeAsset({
  required BuildInput input,
  required BuildOutputBuilder output,
  required String srcDir,
  required String fileName,
  required String assetName,
  required String missingHint,
}) async {
  final srcFile = File('$srcDir${Platform.pathSeparator}$fileName');
  if (!await srcFile.exists()) {
    throw StateError(
      'Prebuilt library not found at ${srcFile.path}. $missingHint'.trim(),
    );
  }

  final dstUri = input.outputDirectory.resolve(fileName);
  await srcFile.copy(File.fromUri(dstUri).path);

  output.assets.code.add(
    CodeAsset(
      package: input.packageName,
      name: assetName,
      linkMode: DynamicLoadingBundled(),
      file: dstUri,
    ),
    routing: const ToAppBundle(),
  );
  output.dependencies.add(srcFile.uri);
}

String _resolveDefaultAudiocppBinDir(
  String repoRoot,
  OS targetOS,
  String libName,
) {
  final subDirs = switch (targetOS) {
    OS.android => const [
      'build-vieneu-android-arm64-vulkan/bin',
      'build-vieneu-android-arm64/bin',
    ],
    OS.windows => const ['build-vieneu-vulkan/bin', 'build-vieneu/bin'],
    OS.linux => const [
      'build-vieneu-linux-vulkan/bin',
      'build-vieneu-linux/bin',
      'build-vieneu/bin',
    ],
    OS.macOS => const [
      'build-vieneu-macos-metal/bin',
      'build-vieneu-macos/bin',
      'build-vieneu/bin',
    ],
    OS.iOS => const [
      'build-vieneu-ios-metal/bin',
      'build-vieneu-ios/bin',
      'build-vieneu/bin',
    ],
    _ => const ['build-vieneu/bin'],
  };

  final roots = [
    '$repoRoot${Platform.pathSeparator}third_party${Platform.pathSeparator}audio.cpp',
    '${Directory(repoRoot).parent.path}${Platform.pathSeparator}audio.cpp',
  ];

  final candidates = <String>[
    for (final root in roots)
      for (final sub in subDirs)
        '$root${Platform.pathSeparator}${sub.replaceAll('/', Platform.pathSeparator)}',
  ];

  for (final dir in candidates) {
    if (File('$dir${Platform.pathSeparator}$libName').existsSync()) {
      return dir;
    }
  }
  return candidates.first;
}
