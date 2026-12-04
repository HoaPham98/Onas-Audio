import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../controllers/player_controller.dart';

/// Platform bridge for desktop OS media controls where `audio_service`
/// federated plugins are unavailable or incompatible (e.g. Windows SMTC).
abstract class DesktopMediaControlsBridge {
  Future<void> dispose();
}

enum SmtcPlaybackStatus { closed, changing, stopped, playing, paused }

/// Bridges [PlayerController] with native Win32 `SystemMediaTransportControls`
/// bound to Flutter's `HWND` via [MethodChannel] (`com.onas.onas_app/smtc`).
class SmtcWindowsBridge implements DesktopMediaControlsBridge {
  SmtcWindowsBridge(
    this._controller, {
    MethodChannel? channel,
    DateTime Function()? clock,
    bool Function(String path)? fileExists,
  }) : _channel = channel ?? const MethodChannel(channelName),
       _clock = clock ?? DateTime.now,
       _fileExists = fileExists ?? ((path) => File(path).existsSync()) {
    _channel.setMethodCallHandler(_handleNativeCall);
    _controller.addListener(_syncFromController);
    _syncFromController(force: true);
  }

  static const String channelName = 'com.onas.onas_app/smtc';
  static const int _driftThresholdMs = 1500;

  final PlayerController _controller;
  final MethodChannel _channel;
  final DateTime Function() _clock;
  final bool Function(String path) _fileExists;

  String? _lastMediaKey;
  String? _lastConfigKey;
  SmtcPlaybackStatus? _lastStatus;
  int _lastPositionMs = 0;
  double _lastSpeed = 1.0;
  DateTime? _lastTimelineEmit;
  bool _disposed = false;

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (_disposed) return null;
    final args = (call.arguments is Map)
        ? Map<Object?, Object?>.from(call.arguments as Map)
        : const <Object?, Object?>{};

    switch (call.method) {
      case 'onButtonPressed':
        final button = args['button'] as String? ?? '';
        debugPrint('[OnasSMTC] inbound button: $button');
        _handleButtonName(button);
        break;
      case 'onPlaybackPositionChangeRequested':
        final pos = args['positionMs'];
        if (pos is num) {
          debugPrint('[OnasSMTC] inbound seek: ${pos.toInt()} ms');
          _controller.seekToChapterPositionMs(pos.toInt());
          _syncFromController(force: true);
        }
        break;
    }
    return null;
  }

  void _handleButtonName(String button) {
    if (_disposed) return;
    switch (button) {
      case 'play':
        if (!_controller.isPlaying) _controller.togglePlayPause();
        break;
      case 'pause':
        if (_controller.isPlaying) _controller.togglePlayPause();
        break;
      case 'stop':
        if (_controller.isPlaying) _controller.togglePlayPause();
        _lastStatus = SmtcPlaybackStatus.stopped;
        _invokeAndLog('setPlaybackStatus', {
          'status': SmtcPlaybackStatus.stopped.name,
        });
        break;
      case 'next':
        _controller.nextChapter();
        break;
      case 'previous':
        _controller.previousChapter();
        break;
      case 'fast_forward':
        _controller.seekBySeconds(15);
        _syncFromController(force: true);
        break;
      case 'rewind':
        _controller.seekBySeconds(-15);
        _syncFromController(force: true);
        break;
    }
  }

  /// Converts a local filesystem path or URI string into a URI accepted by
  /// WinRT `Foundation::Uri::CreateUri`.
  @visibleForTesting
  static String? formatThumbnailUri(
    String? pathOrUri, {
    bool Function(String path)? fileExists,
  }) {
    if (pathOrUri == null || pathOrUri.trim().isEmpty) return null;
    final trimmed = pathOrUri.trim();
    final parsed = Uri.tryParse(trimmed);
    if (parsed != null &&
        parsed.hasScheme &&
        (parsed.scheme == 'http' ||
            parsed.scheme == 'https' ||
            parsed.scheme == 'file')) {
      return parsed.toString();
    }
    final exists = fileExists ?? ((path) => File(path).existsSync());
    if (!exists(trimmed)) return null;
    final isWinPath =
        Platform.isWindows || RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(trimmed);
    return Uri.file(trimmed, windows: isWinPath).toString();
  }

  void _invokeAndLog(String method, [Map<String, Object?>? arguments]) {
    unawaited(
      _channel
          .invokeMethod<void>(method, arguments)
          .catchError((Object e, StackTrace st) {
            debugPrint('[OnasSMTC] $method failed: $e');
          }),
    );
  }

  void _syncFromController({bool force = false}) {
    if (_disposed) return;

    final book = _controller.activeBook;
    final chapter = _controller.activeChapter;
    final thumbUri = formatThumbnailUri(
      book?.coverImagePath,
      fileExists: _fileExists,
    );
    final mediaKey =
        '${book?.id ?? ''}::${chapter?.id ?? ''}::${chapter?.title ?? ''}::'
        '${book?.title ?? ''}::${book?.author ?? ''}::${thumbUri ?? ''}';

    if (mediaKey != _lastMediaKey) {
      _lastMediaKey = mediaKey;
      if (book != null && chapter != null) {
        _invokeAndLog('updateMetadata', {
          'title': chapter.title,
          'album': book.title,
          'artist': book.author,
          'thumbnailUri': thumbUri,
        });
      } else {
        _invokeAndLog('clearMetadata');
      }
    }

    final hasPrev = _controller.hasPreviousChapter;
    final hasNext = _controller.hasNextChapter;
    final configKey = '$hasPrev::$hasNext';
    if (force || configKey != _lastConfigKey) {
      _lastConfigKey = configKey;
      _invokeAndLog('updateConfig', {
        'playEnabled': true,
        'pauseEnabled': true,
        'stopEnabled': true,
        'nextEnabled': hasNext,
        'prevEnabled': hasPrev,
        'fastForwardEnabled': true,
        'rewindEnabled': true,
      });
    }

    final SmtcPlaybackStatus status;
    if (book == null || chapter == null) {
      status = SmtcPlaybackStatus.stopped;
    } else if (_controller.isPlaying) {
      status = SmtcPlaybackStatus.playing;
    } else {
      status = SmtcPlaybackStatus.paused;
    }

    final statusChanged = force || status != _lastStatus;
    if (statusChanged) {
      _lastStatus = status;
      _invokeAndLog('setPlaybackStatus', {'status': status.name});
    }

    final actualPosMs = _controller.positionInChapterSeconds * 1000;
    final durationMs = _controller.chapterDurationSeconds * 1000;
    final safeDurationMs = durationMs < actualPosMs ? actualPosMs : durationMs;
    final now = _clock();

    var driftExceeded = false;
    if (!statusChanged && _lastTimelineEmit != null) {
      final elapsedMs = now.difference(_lastTimelineEmit!).inMilliseconds;
      final expectedMs = status == SmtcPlaybackStatus.playing
          ? _lastPositionMs + (elapsedMs * _lastSpeed).round()
          : _lastPositionMs;
      driftExceeded = (actualPosMs - expectedMs).abs() > _driftThresholdMs;
    }

    if (statusChanged || driftExceeded || _controller.speed != _lastSpeed) {
      _lastPositionMs = actualPosMs;
      _lastSpeed = _controller.speed;
      _lastTimelineEmit = now;
      _invokeAndLog('updateTimeline', {
        'startTimeMs': 0,
        'endTimeMs': safeDurationMs,
        'positionMs': actualPosMs,
      });
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _controller.removeListener(_syncFromController);
    _channel.setMethodCallHandler(null);
    try {
      await _channel.invokeMethod<void>('dispose');
    } catch (e) {
      debugPrint('[OnasSMTC] dispose error: $e');
    }
  }
}
