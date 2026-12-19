import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:path/path.dart' as p;

import '../controllers/library_controller.dart';
import '../controllers/player_controller.dart';
import '../models/audiobook_models.dart';

/// Bridges [PlayerController] with `audio_service` across Android, iOS, macOS,
/// Windows SMTC (`audio_service_win`), and Linux MPRIS (`audio_service_mpris`)
/// regardless of which [AudioPlayerBackend] is active.
class OnasAudioHandler extends BaseAudioHandler with SeekHandler {
  OnasAudioHandler(
    this._controller, {
    LibraryController? libraryController,
    DateTime Function()? clock,
    bool Function()? isAndroid,
    bool Function(String path)? fileExists,
    this.androidApplicationId = 'com.onas.onas_app',
  }) : _libraryController = libraryController,
       _clock = clock ?? DateTime.now,
       _isAndroid = isAndroid ?? (() => Platform.isAndroid),
       _fileExists = fileExists ?? ((path) => File(path).existsSync()) {
    _controller.addListener(_syncFromController);
    _syncFromController(forceState: true);
  }

  static const int _driftThresholdMs = 1500;
  static const int _jumpSeconds = 15;
  static const String _bookIdPrefix = 'book:';
  static const String _chapterIdPrefix = 'chapter:';

  final PlayerController _controller;
  final LibraryController? _libraryController;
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

  List<Audiobook> _availableBooks() {
    final libraryBooks = _libraryController?.allBooks;
    if (libraryBooks != null && libraryBooks.isNotEmpty) {
      return libraryBooks;
    }
    final activeBook = _controller.activeBook;
    if (activeBook != null) return [activeBook];
    return const [];
  }

  Audiobook? _findBookById(String bookId) {
    for (final book in _availableBooks()) {
      if (book.id == bookId) return book;
    }
    return null;
  }

  MediaItem _bookToMediaItem(Audiobook book) {
    return MediaItem(
      id: '$_bookIdPrefix${book.id}',
      title: book.title,
      artist: book.author,
      playable: false,
      artUri: resolveArtworkUri(book.coverImagePath),
    );
  }

  MediaItem _chapterToMediaItem(Audiobook book, int chapterIndex) {
    final chapter = book.chapters[chapterIndex];
    final durationSec = chapter.totalDurationSeconds;
    return MediaItem(
      id: '$_chapterIdPrefix${book.id}:$chapterIndex',
      title: chapter.title,
      album: book.title,
      artist: book.author,
      playable: true,
      duration: durationSec > 0 ? Duration(seconds: durationSec) : null,
      artUri: resolveArtworkUri(book.coverImagePath),
    );
  }

  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async {
    if (_disposed) return const [];
    if (parentMediaId == AudioService.recentRootId) {
      final book = _controller.activeBook;
      final chapter = _controller.activeChapter;
      if (book == null || chapter == null) return const [];
      return [_chapterToMediaItem(book, _controller.chapterIndex)];
    }
    if (parentMediaId == AudioService.browsableRootId) {
      return _availableBooks().map(_bookToMediaItem).toList(growable: false);
    }
    if (parentMediaId.startsWith(_bookIdPrefix)) {
      final bookId = parentMediaId.substring(_bookIdPrefix.length);
      final book = _findBookById(bookId);
      if (book == null) return const [];
      return [
        for (var i = 0; i < book.chapters.length; i++)
          _chapterToMediaItem(book, i),
      ];
    }
    return const [];
  }

  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    if (_disposed) return;
    if (mediaId.startsWith(_chapterIdPrefix)) {
      final rest = mediaId.substring(_chapterIdPrefix.length);
      final sep = rest.lastIndexOf(':');
      if (sep <= 0 || sep >= rest.length - 1) return;
      final bookId = rest.substring(0, sep);
      final chapterIndex = int.tryParse(rest.substring(sep + 1));
      if (chapterIndex == null) return;
      final book = _findBookById(bookId);
      if (book == null ||
          chapterIndex < 0 ||
          chapterIndex >= book.chapters.length) {
        return;
      }
      _controller.loadBook(book, autoPlay: true, restoreProgress: false);
      _controller.selectChapter(chapterIndex);
      _syncFromController(forceState: true);
      return;
    }
    if (mediaId.startsWith(_bookIdPrefix)) {
      final bookId = mediaId.substring(_bookIdPrefix.length);
      final book = _findBookById(bookId);
      if (book == null) return;
      _controller.loadBook(book, autoPlay: true, restoreProgress: true);
      _syncFromController(forceState: true);
    }
  }

  @override
  Future<List<MediaItem>> search(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    if (_disposed) return const [];
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      return _availableBooks().map(_bookToMediaItem).toList(growable: false);
    }
    return _availableBooks()
        .where(
          (b) =>
              b.title.toLowerCase().contains(q) ||
              b.author.toLowerCase().contains(q),
        )
        .map(_bookToMediaItem)
        .toList(growable: false);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _controller.removeListener(_syncFromController);
  }
}
