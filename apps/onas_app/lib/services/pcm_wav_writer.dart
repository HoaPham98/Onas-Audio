import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show immutable;

/// Metadata produced when an [AtomicPcmWavWriter] finalizes a WAV file.
@immutable
class PcmWavWriteResult {
  const PcmWavWriteResult({
    required this.filePath,
    required this.durationMs,
    required this.sizeBytes,
  });

  final String filePath;
  final int durationMs;
  final int sizeBytes;
}

/// Streams raw `s16le` PCM chunks into a `.tmp` file with a 44-byte RIFF/WAVE
/// header, optional trailing silence padding, and atomic rename to [finalPath].
class AtomicPcmWavWriter {
  AtomicPcmWavWriter._({
    required this.finalPath,
    required this.tmpPath,
    required this.sampleRate,
    required this.channels,
    required RandomAccessFile raf,
  }) {
    _raf = raf;
  }

  final String finalPath;
  final String tmpPath;
  final int sampleRate;
  final int channels;

  RandomAccessFile? _raf;
  int _pcmDataBytes = 0;
  int? _oddRemainder;
  bool _closed = false;
  bool _finalized = false;

  int get pcmDataBytes => _pcmDataBytes;

  static Future<AtomicPcmWavWriter> create(
    String finalPath, {
    required int sampleRate,
    int channels = 1,
  }) async {
    final safeSampleRate = sampleRate >= 8000 ? sampleRate : 24000;
    final safeChannels = channels < 1 ? 1 : channels;
    final targetFile = File(finalPath);
    await targetFile.parent.create(recursive: true);
    final tmpPath = '$finalPath.tmp';
    final raf = await File(tmpPath).open(mode: FileMode.write);
    await raf.writeFrom(
      buildWavHeader(
        sampleRate: safeSampleRate,
        channels: safeChannels,
        dataBytes: 0,
      ),
    );
    return AtomicPcmWavWriter._(
      finalPath: finalPath,
      tmpPath: tmpPath,
      sampleRate: safeSampleRate,
      channels: safeChannels,
      raf: raf,
    );
  }

  /// Appends raw `s16le` PCM bytes, buffering any odd trailing byte across calls.
  Future<void> addPcmBytes(Uint8List bytes) async {
    final raf = _raf;
    if (raf == null || _closed || bytes.isEmpty) return;

    final pending = _oddRemainder;
    final total = (pending != null ? 1 : 0) + bytes.length;
    if (total < 2) {
      _oddRemainder = pending ?? bytes.first;
      return;
    }

    final hasOdd = total.isOdd;
    final writeLen = hasOdd ? total - 1 : total;
    final out = Uint8List(writeLen);
    var offset = 0;
    if (pending != null) {
      out[0] = pending;
      offset = 1;
    }
    final copyLen = writeLen - offset;
    out.setRange(offset, writeLen, bytes, 0);
    _oddRemainder = hasOdd ? bytes[copyLen] : null;

    await raf.writeFrom(out);
    _pcmDataBytes += writeLen;
  }

  /// Appends [durationMs] milliseconds of mono/stereo zero-PCM silence.
  Future<void> appendSilenceMs(int durationMs) async {
    final raf = _raf;
    if (raf == null || _closed || durationMs <= 0) return;

    final frames = (sampleRate * durationMs) ~/ 1000;
    final totalBytes = frames * channels * 2;
    if (totalBytes <= 0) return;

    final zeroChunk = Uint8List(4096);
    var remaining = totalBytes;
    while (remaining > 0) {
      final n = remaining < zeroChunk.length ? remaining : zeroChunk.length;
      await raf.writeFrom(zeroChunk, 0, n);
      remaining -= n;
    }
    _pcmDataBytes += totalBytes;
  }

  /// Finalizes the RIFF/WAVE header, flushes to disk, and atomically renames
  /// `.tmp` to [finalPath].
  Future<PcmWavWriteResult> finalize() async {
    final raf = _raf;
    if (raf == null || _closed) {
      throw StateError('AtomicPcmWavWriter already closed');
    }
    _oddRemainder = null;
    try {
      await raf.setPosition(0);
      await raf.writeFrom(
        buildWavHeader(
          sampleRate: sampleRate,
          channels: channels,
          dataBytes: _pcmDataBytes,
        ),
      );
      await raf.flush();
      await raf.close();
      _raf = null;
      _closed = true;

      await _renameWithRetry(File(tmpPath), finalPath);
      _finalized = true;

      final bytesPerSecond = sampleRate * channels * 2;
      final durationMs = bytesPerSecond > 0
          ? (_pcmDataBytes * 1000) ~/ bytesPerSecond
          : 0;
      return PcmWavWriteResult(
        filePath: finalPath,
        durationMs: durationMs,
        sizeBytes: 44 + _pcmDataBytes,
      );
    } catch (_) {
      await abort();
      rethrow;
    }
  }

  /// Closes the temporary file and removes it without touching [finalPath].
  Future<void> abort() async {
    if (_finalized) return;
    _oddRemainder = null;
    final raf = _raf;
    _raf = null;
    _closed = true;
    if (raf != null) {
      try {
        await raf.close();
      } catch (_) {}
    }
    try {
      final tmp = File(tmpPath);
      if (tmp.existsSync()) {
        await tmp.delete();
      }
    } catch (_) {}
  }

  static Uint8List buildWavHeader({
    required int sampleRate,
    required int channels,
    required int dataBytes,
  }) {
    final clampedData = dataBytes.clamp(0, 0xFFFFFFFF - 36);
    final riffSize = 36 + clampedData;
    final byteRate = sampleRate * channels * 2;
    final blockAlign = channels * 2;

    final bd = ByteData(44);
    // "RIFF"
    bd.setUint8(0, 0x52);
    bd.setUint8(1, 0x49);
    bd.setUint8(2, 0x46);
    bd.setUint8(3, 0x46);
    bd.setUint32(4, riffSize, Endian.little);
    // "WAVE"
    bd.setUint8(8, 0x57);
    bd.setUint8(9, 0x41);
    bd.setUint8(10, 0x56);
    bd.setUint8(11, 0x45);
    // "fmt "
    bd.setUint8(12, 0x66);
    bd.setUint8(13, 0x6D);
    bd.setUint8(14, 0x74);
    bd.setUint8(15, 0x20);
    bd.setUint32(16, 16, Endian.little); // Subchunk1Size (PCM)
    bd.setUint16(20, 1, Endian.little); // AudioFormat = 1 (PCM)
    bd.setUint16(22, channels, Endian.little);
    bd.setUint32(24, sampleRate, Endian.little);
    bd.setUint32(28, byteRate, Endian.little);
    bd.setUint16(32, blockAlign, Endian.little);
    bd.setUint16(34, 16, Endian.little); // BitsPerSample
    // "data"
    bd.setUint8(36, 0x64);
    bd.setUint8(37, 0x61);
    bd.setUint8(38, 0x74);
    bd.setUint8(39, 0x61);
    bd.setUint32(40, clampedData, Endian.little);
    return bd.buffer.asUint8List();
  }

  static Future<void> _renameWithRetry(File src, String dstPath) async {
    const backoffsMs = <int>[15, 30, 60, 120];
    final dstFile = File(dstPath);
    for (var attempt = 0; attempt <= backoffsMs.length; attempt++) {
      try {
        if (dstFile.existsSync()) {
          await dstFile.delete();
        }
        await src.rename(dstPath);
        return;
      } on FileSystemException {
        if (attempt >= backoffsMs.length) rethrow;
        await Future<void>.delayed(Duration(milliseconds: backoffsMs[attempt]));
      }
    }
  }
}
