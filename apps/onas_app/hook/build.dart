import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:flutter_rust_bridge_hooks/flutter_rust_bridge_hooks.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    final audiocppBinDir =
        Platform.environment['AUDIOCPP_BIN_DIR'] ??
        r'D:\projects\audio.cpp\build-vieneu\bin';

    if (input.config.buildCodeAssets) {
      final targetOS = input.config.code.targetOS;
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
    }

    await FlutterRustBridgeNativeAssetsBuilder(
      cratePath: '../../crates/onas-core',
      extraCargoEnvironmentVariables: {
        'AUDIOCPP_BIN_DIR': audiocppBinDir,
      },
    ).run(input: input, output: output);
  });
}
