import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/services/pcm_wav_writer.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('onas_pcm_wav_writer_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('AtomicPcmWavWriter', () {
    test('writes valid 44-byte RIFF/WAVE header, aligns odd chunks, and appends trailing silence', () async {
      final finalPath = p.join(tempDir.path, 'utt_0.wav');
      final writer = await AtomicPcmWavWriter.create(
        finalPath,
        sampleRate: 24000,
      );

      expect(File('$finalPath.tmp').existsSync(), isTrue);
      expect(File(finalPath).existsSync(), isFalse);

      // 24,000 samples * 2 bytes = 48,000 bytes (1000 ms), fed across odd boundaries.
      final oneSecondPcm = Uint8List(48000);
      for (var i = 0; i < oneSecondPcm.length; i += 2) {
        oneSecondPcm[i] = 0x10;
        oneSecondPcm[i + 1] = 0x00;
      }
      await writer.addPcmBytes(oneSecondPcm.sublist(0, 12345));
      await writer.addPcmBytes(oneSecondPcm.sublist(12345));
      await writer.appendSilenceMs(500); // +24,000 bytes = 500 ms

      final result = await writer.finalize();
      expect(result.filePath, finalPath);
      expect(result.durationMs, 1500);
      expect(result.sizeBytes, 44 + 72000);
      expect(File(finalPath).existsSync(), isTrue);
      expect(File('$finalPath.tmp').existsSync(), isFalse);

      final bytes = await File(finalPath).readAsBytes();
      expect(bytes.length, 44 + 72000);
      expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WAVE');
      final bd = ByteData.sublistView(bytes);
      expect(bd.getUint32(4, Endian.little), 36 + 72000);
      expect(bd.getUint16(22, Endian.little), 1);
      expect(bd.getUint32(24, Endian.little), 24000);
      expect(bd.getUint16(34, Endian.little), 16);
      expect(bd.getUint32(40, Endian.little), 72000);
    });

    test('abort deletes temporary file without creating target wav', () async {
      final finalPath = p.join(tempDir.path, 'cancelled.wav');
      final writer = await AtomicPcmWavWriter.create(
        finalPath,
        sampleRate: 24000,
      );
      await writer.addPcmBytes(Uint8List.fromList([1, 2, 3, 4]));
      expect(File('$finalPath.tmp').existsSync(), isTrue);

      await writer.abort();
      await writer.abort(); // idempotent

      expect(File('$finalPath.tmp').existsSync(), isFalse);
      expect(File(finalPath).existsSync(), isFalse);
    });
  });
}
