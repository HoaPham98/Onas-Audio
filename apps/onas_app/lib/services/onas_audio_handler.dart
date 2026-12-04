import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:path/path.dart' as p;

import '../controllers/player_controller.dart';

/// Bridges [PlayerController] with `audio_service` across Android, iOS, macOS,
/// Windows SMTC (`audio_service_win`), and Linux MPRIS (`audio_service_mpris`)
/// regardless of which [AudioPlayerBackend] is active.
class OnasAudioHandler extends BaseAudioHandler with SeekHandler {
  OnasAudioHandler(
    this._controller, {
    DateTime Function()? clock,
    bool Function()? isAndroid,
    bool Function(String path)? fileExists,
    this.androidApplicationId = 'com.onas.onas_app',
  }) : _clock = clock ?? DateTime.now,
       _isAndroid = isAndroid ?? (() => Platform.isAndroid),
       _fileExists = fileExists ?? ((path) => File(path).existsSync()) {
    _controller.addListener(_syncFromController);
    _syncFromController(forceState: true);
  }

  static const int _driftThresholdMs = 1500;
  static const int _jumpSeconds = 15;

  final PlayerController _controller;
  final DateTime Function() _clock;
  final bool Function() _isAndroid;
  final bool Function(String path) _fileExists;
  final String androidApplicationId;

  String? _lastMediaKey;
  bool? _lastPlaying;
  AudioProcessingState? _lastProcessingState;
  double? _lastSpeed;
  String? _lastChapterKey;
  bool? _lastHasPrev;
  bool? _lastHasNext;
  int _lastPositionMs = 0;
  DateTime? _lastEmitTime;
  bool _disposed = false;

  /// Resolves a readable cover artwork [Uri] for OS media surfaces.
  Uri? resolveArtworkUri(String? coverImagePath) {
    if (coverImagePath == null || coverImagePath.trim().isEmpty) return null;
    if (!_fileExists(coverImagePath)) return null;
    if (_isAndroid()) {
      final fileName = Uri.encodeComponent(p.basename(coverImagePath));
      return Uri.parse(
        'content://$androidApplicationId.fileprovider/onas_covers/$fileName',
      );
    }
    return Uri.file(coverImagePath);
  }

  void _syncFromController({bool forceState = false}) {
    if (_disposed) return;

    final book = _controller.activeBook;
    final chapter = _controller.activeChapter;
    final chapterKey = '${book?.id ?? ''}::${_controller.chapterIndex}';
    final durationSec = _controller.chapterDurationSeconds;
    final artUri = resolveArtworkUri(book?.coverImagePath);
    final mediaKey =
        '$chapterKey::${chapter?.title ?? ''}::${book?.title ?? ''}::'
        '${book?.author ?? ''}::$durationSec::${artUri?.toString() ?? ''}';

    if (mediaKey != _lastMediaKey && book != null && chapter != null) {
      _lastMediaKey = mediaKey;
      mediaItem.add(
        MediaItem(
          id: '${book.id}_${chapter.id}',
          title: chapter.title,
          album: book.title,
          artist: book.author,
          duration: durationSec > 0 ? Duration(seconds: durationSec) : null,
          artUri: artUri,
        ),
      );
    }

    final AudioProcessingState procState;
    if (book == null || chapter == null) {
      procState = AudioProcessingState.idle;
    } else if (_controller.isInitializingEngine || _controller.isBuffering) {
      procState = AudioProcessingState.buffering;
    } else {
      procState = AudioProcessingState.ready;
    }

    final playing = _controller.isPlaying;
    final speed = _controller.speed;
    final hasPrev = _controller.hasPreviousChapter;
    final hasNext = _controller.hasNextChapter;
    final actualPosMs = _controller.positionInChapterSeconds * 1000;
    final now = _clock();

    final structuralChanged =
        forceState ||
        _lastPlaying != playing ||
        _lastProcessingState != procState ||
        _lastSpeed != speed ||
        _lastChapterKey != chapterKey ||
        _lastHasPrev != hasPrev ||
        _lastHasNext != hasNext;

    var driftExceeded = false;
    if (!structuralChanged && _lastEmitTime != null) {
      final elapsedMs = now.difference(_lastEmitTime!).inMilliseconds;
      final expectedMs = (_lastPlaying ?? false)
          ? _lastPositionMs + (elapsedMs * (_lastSpeed ?? 1.0)).round()
          : _lastPositionMs;
      driftExceeded = (actualPosMs - expectedMs).abs() > _driftThresholdMs;
    }

    if (!structuralChanged && !driftExceeded) {
      return;
    }

    _lastPlaying = playing;
    _lastProcessingState = procState;
    _lastSpeed = speed;
    _lastChapterKey = chapterKey;
    _lastHasPrev = hasPrev;
    _lastHasNext = hasNext;
    _lastPositionMs = actualPosMs;
    _lastEmitTime = now;

    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.rewind,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.fastForward,
          if (hasPrev) MediaControl.skipToPrevious,
          if (hasNext) MediaControl.skipToNext,
          MediaControl.stop,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
          MediaAction.setSpeed,
          MediaAction.playPause,
          MediaAction.stop,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: procState,
        playing: playing,
        updatePosition: Duration(milliseconds: actualPosMs),
        bufferedPosition: Duration(seconds: _controller.bufferedSecondsInChapter),
        speed: speed,
        updateTime: now,
      ),
    );
  }

  @override
  Future<void> play() async {
    if (_disposed) return;
    if (!_controller.isPlaying) {
      _controller.togglePlayPause();
    }
  }

  @override
  Future<void> pause() async {
    if (_disposed) return;
    if (_controller.isPlaying) {
      _controller.togglePlayPause();
    }
  }

  @override
  Future<void> rewind() async {
    if (_disposed) return;
    _controller.seekBySeconds(-_jumpSeconds);
    _syncFromController(forceState: true);
  }

  @override
  Future<void> fastForward() async {
    if (_disposed) return;
    _controller.seekBySeconds(_jumpSeconds);
    _syncFromController(forceState: true);
  }

  @override
  Future<void> skipToPrevious() async {
    if (_disposed) return;
    _controller.previousChapter();
  }

  @override
  Future<void> skipToNext() async {
    if (_disposed) return;
    _controller.nextChapter();
  }

  @override
  Future<void> seek(Duration position) async {
    if (_disposed) return;
    _controller.seekToChapterPositionMs(position.inMilliseconds);
    _syncFromController(forceState: true);
  }

  @override
  Future<void> setSpeed(double speed) async {
    if (_disposed) return;
    _controller.setSpeed(speed);
  }

  @override
  Future<void> stop() async {
    if (_disposed) return;
    if (_controller.isPlaying) {
      _controller.togglePlayPause();
    }
    final now = _clock();
    _lastPlaying = false;
    _lastProcessingState = AudioProcessingState.idle;
    _lastEmitTime = now;
    playbackState.add(
      playbackState.value.copyWith(
        playing: false,
        processingState: AudioProcessingState.idle,
      ),
    );
    await super.stop();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _controller.removeListener(_syncFromController);
  }
}
