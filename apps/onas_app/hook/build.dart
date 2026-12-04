import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:flutter_rust_bridge_hooks/flutter_rust_bridge_hooks.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    final targetOS = input.config.buildCodeAssets
        ? input.config.code.targetOS
        : OS.current;
    final defaultBinDir = targetOS == OS.android
        ? (Directory(
                  r'D:\projects\audio.cpp\build-vieneu-android-arm64-vulkan\bin',
                ).existsSync()
                ? r'D:\projects\audio.cpp\build-vieneu-android-arm64-vulkan\bin'
                : r'D:\projects\audio.cpp\build-vieneu-android-arm64\bin')
        : r'D:\projects\audio.cpp\build-vieneu\bin';
    final audiocppBinDir =
        Platform.environment['AUDIOCPP_BIN_DIR'] ?? defaultBinDir;

    if (input.config.buildCodeAssets) {
      final libName = targetOS.dylibFileName('audiocpp');
      final srcFile = File('$audiocppBinDir${Platform.pathSeparator}$libName');
      if (!await srcFile.exists()) {
        throw StateError(
          'Prebuilt audiocpp library not found at ${srcFile.path}. '
          'Set AUDIOCPP_BIN_DIR to the directory containing $libName.',
        );
      }

      final dstUri = input.outputDirectory.resolve(libName);
      await srcFile.copy(File.fromUri(dstUri).path);

      output.assets.code.add(
        CodeAsset(
          package: input.packageName,
          name: 'audiocpp',
          linkMode: DynamicLoadingBundled(),
          file: dstUri,
        ),
        routing: const ToAppBundle(),
      );
      output.dependencies.add(srcFile.uri);

      if (targetOS == OS.android) {
        for (final runtimeLib in const ['libc++_shared.so', 'libomp.so']) {
          final runtimeSrc = File(
            '$audiocppBinDir${Platform.pathSeparator}$runtimeLib',
          );
          if (await runtimeSrc.exists()) {
            final runtimeDst = input.outputDirectory.resolve(runtimeLib);
            await runtimeSrc.copy(File.fromUri(runtimeDst).path);
            output.assets.code.add(
              CodeAsset(
                package: input.packageName,
                name: runtimeLib,
                linkMode: DynamicLoadingBundled(),
                file: runtimeDst,
              ),
              routing: const ToAppBundle(),
            );
            output.dependencies.add(runtimeSrc.uri);
          }
        }
      }
    }

    await FlutterRustBridgeNativeAssetsBuilder(
      cratePath: '../../crates/onas-core',
      extraCargoEnvironmentVariables: {
        'AUDIOCPP_BIN_DIR': audiocppBinDir,
      },
    ).run(input: input, output: output);
  });
}
