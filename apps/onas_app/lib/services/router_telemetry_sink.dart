import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class RouterTelemetrySpoolStats {
  const RouterTelemetrySpoolStats({
    required this.directoryPath,
    required this.segmentCount,
    required this.totalBytes,
    this.currentSegmentPath,
    this.lastError,
  });

  final String directoryPath;
  final int segmentCount;
  final int totalBytes;
  final String? currentSegmentPath;
  final String? lastError;

  RouterTelemetrySpoolStats copyWith({
    String? directoryPath,
    int? segmentCount,
    int? totalBytes,
    String? currentSegmentPath,
    String? lastError,
    bool clearError = false,
  }) {
    return RouterTelemetrySpoolStats(
      directoryPath: directoryPath ?? this.directoryPath,
      segmentCount: segmentCount ?? this.segmentCount,
      totalBytes: totalBytes ?? this.totalBytes,
      currentSegmentPath: currentSegmentPath ?? this.currentSegmentPath,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

abstract class RouterTelemetrySink {
  Future<void> appendLine(String jsonlLine);

  Future<RouterTelemetrySpoolStats> readStats();

  Future<void> flush();

  Future<void> dispose();
}

class LocalJsonlSegmentSink implements RouterTelemetrySink {
  LocalJsonlSegmentSink({
    Future<Directory> Function()? supportDirProvider,
    Future<Directory?> Function()? externalDirProvider,
    DateTime Function()? clock,
    this.maxSegmentBytes = 4 * 1024 * 1024,
    bool? isAndroidOverride,
  }) : _supportDirProvider = supportDirProvider ?? getApplicationSupportDirectory,
       _externalDirProvider =
           externalDirProvider ?? _defaultExternalDirProvider,
       _clock = clock ?? DateTime.now,
       _isAndroidOverride = isAndroidOverride;

  final Future<Directory> Function() _supportDirProvider;
  final Future<Directory?> Function() _externalDirProvider;
  final DateTime Function() _clock;
  final int maxSegmentBytes;
  final bool? _isAndroidOverride;

  Future<void> _queue = Future<void>.value();
  Directory? _directory;
  bool _initialized = false;
  String _currentDay = '';
  int _currentSeq = 0;
  int _currentBytes = 0;
  bool _currentSegmentExists = false;
  int _segmentCount = 0;
  int _totalBytes = 0;
  String? _lastError;

  static Future<Directory?> _defaultExternalDirProvider() async {
    if (!Platform.isAndroid) return null;
    try {
      return await getExternalStorageDirectory();
    } catch (_) {
      return null;
    }
  }

  bool get _isAndroid => _isAndroidOverride ?? Platform.isAndroid;

  static String _dateStamp(DateTime utc) {
    final year = utc.year.toString().padLeft(4, '0');
    final month = utc.month.toString().padLeft(2, '0');
    final day = utc.day.toString().padLeft(2, '0');
    return '$year$month$day';
  }

  static String _segmentName(String date, int seq) =>
      'router-telemetry-$date-${seq.toString().padLeft(2, '0')}.jsonl';

  String get _currentSegmentPath {
    final dir = _directory;
    if (dir == null) return '';
    return p.join(dir.path, _segmentName(_currentDay, _currentSeq));
  }

  Future<Directory> _resolveAndCreateDirectory() async {
    if (_isAndroid) {
      try {
        final external = await _externalDirProvider();
        if (external != null) {
          final dir = Directory(p.join(external.path, 'telemetry'));
          _directory = dir;
          await dir.create(recursive: true);
          return dir;
        }
      } catch (_) {
        _directory = null;
      }
    }
    final support = await _supportDirProvider();
    final dir = Directory(p.join(support.path, 'telemetry'));
    _directory = dir;
    await dir.create(recursive: true);
    return dir;
  }

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    final dir = await _resolveAndCreateDirectory();
    final day = _dateStamp(_clock().toUtc());
    _currentDay = day;
    final dayPrefix = 'router-telemetry-$day-';
    var segmentCount = 0;
    var totalBytes = 0;
    var foundCurrent = false;
    var maxSeq = 0;
    var currentBytes = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (!name.startsWith('router-telemetry-') ||
          !name.endsWith('.jsonl')) {
        continue;
      }
      final length = await entity.length();
      segmentCount++;
      totalBytes += length;
      if (!name.startsWith(dayPrefix)) continue;
      final suffix = name.substring(dayPrefix.length, name.length - 6);
      final seq = int.tryParse(suffix);
      if (seq == null) continue;
      if (!foundCurrent || seq > maxSeq) {
        foundCurrent = true;
        maxSeq = seq;
        currentBytes = length;
      }
    }
    _segmentCount = segmentCount;
    _totalBytes = totalBytes;
    _currentSeq = foundCurrent ? maxSeq : 1;
    _currentBytes = foundCurrent ? currentBytes : 0;
    _currentSegmentExists = foundCurrent;
    _initialized = true;
  }

  Future<void> _appendNow(String jsonlLine) async {
    await _ensureInitialized();
    final line = '${jsonlLine.trim()}\n';
    if (line.trim().isEmpty) return;
    final byteLength = utf8.encode(line).length;
    final day = _dateStamp(_clock().toUtc());
    if (day != _currentDay) {
      _currentDay = day;
      _currentSeq = 1;
      _currentBytes = 0;
      _currentSegmentExists = false;
    }
    if (_currentSegmentExists &&
        _currentBytes > 0 &&
        _currentBytes + byteLength > maxSegmentBytes) {
      _currentSeq += 1;
      _currentBytes = 0;
      _currentSegmentExists = false;
    }
    final file = File(_currentSegmentPath);
    final existed = _currentSegmentExists || await file.exists();
    await file.writeAsString(line, mode: FileMode.append, flush: true);
    if (!existed) {
      _segmentCount += 1;
    }
    _currentSegmentExists = true;
    _currentBytes += byteLength;
    _totalBytes += byteLength;
  }

  @override
  Future<void> appendLine(String jsonlLine) {
    _queue = _queue.then((_) async {
      try {
        await _appendNow(jsonlLine);
        _lastError = null;
      } catch (error) {
        _lastError = error.toString();
      }
    });
    return _queue;
  }

  @override
  Future<RouterTelemetrySpoolStats> readStats() async {
    try {
      await _ensureInitialized();
    } catch (error) {
      _lastError ??= error.toString();
    }
    return RouterTelemetrySpoolStats(
      directoryPath: _directory?.path ?? '',
      segmentCount: _segmentCount,
      totalBytes: _totalBytes,
      currentSegmentPath:
          _initialized && _currentSegmentExists ? _currentSegmentPath : null,
      lastError: _lastError,
    );
  }

  @override
  Future<void> flush() => _queue;

  @override
  Future<void> dispose() => _queue;
}
