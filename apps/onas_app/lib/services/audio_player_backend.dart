import 'dart:async';

import 'package:just_audio/just_audio.dart';

import 'soloud_player_backend.dart';

/// Selectable Flutter file-based audio playback engines for A/B comparison.
enum AudioPlayerEngine {
  justAudio('just_audio'),
  soloud('SoLoud (signalsmith-stretch)');

  const AudioPlayerEngine(this.label);
  final String label;
}

/// Metadata attached to each file queued in [AudioPlayerBackend].
class PlaybackSegmentTag {
  const PlaybackSegmentTag({
    required this.segmentId,
    this.bookId,
    this.chapterId,
    this.utteranceIndex,
    this.firstSentenceOrder,
    this.lastSentenceOrder,
    this.isArchive = false,
  });

  final String segmentId;
  final String? bookId;
  final String? chapterId;
  final int? utteranceIndex;
  final int? firstSentenceOrder;
  final int? lastSentenceOrder;
  final bool isArchive;
}

/// Local audio file queue entry backed directly by filesystem paths (no HTTP proxy).
class AudioQueueItem {
  const AudioQueueItem({required this.filePath, required this.tag});

  final String filePath;
  final PlaybackSegmentTag tag;
}

/// Real-time playback state and intra-segment clock snapshot.
class PlaybackPositionSnapshot {
  const PlaybackPositionSnapshot({
    required this.segmentIndex,
    required this.segmentTag,
    required this.positionMs,
    required this.durationMs,
    required this.isPlaying,
    required this.isCompleted,
  });

  final int? segmentIndex;
  final PlaybackSegmentTag? segmentTag;
  final int positionMs;
  final int durationMs;
  final bool isPlaying;
  final bool isCompleted;

  static const empty = PlaybackPositionSnapshot(
    segmentIndex: null,
    segmentTag: null,
    positionMs: 0,
    durationMs: 0,
    isPlaying: false,
    isCompleted: false,
  );
}

/// Mockable contract for cross-platform, 100% file-based audio playback.
abstract class AudioPlayerBackend {
  Stream<PlaybackPositionSnapshot> get positionStream;

  PlaybackPositionSnapshot get currentSnapshot;

  Future<void> setQueue(
    List<AudioQueueItem> items, {
    int initialIndex = 0,
    int initialPositionMs = 0,
    bool autoPlay = true,
  });

  Future<void> appendQueueItem(AudioQueueItem item);

  Future<void> play();

  Future<void> pause();

  Future<void> stop();

  Future<void> seek({int? segmentIndex, required int positionMs});

  Future<void> setSpeed(double speed);

  Future<void> dispose();
}

/// [AudioPlayerBackend] powered by `just_audio` (`AudioSource.file` only, zero loopback HTTP proxy).
class JustAudioPlayerBackend implements AudioPlayerBackend {
  JustAudioPlayerBackend({AudioPlayer? player}) : _injectedPlayer = player;

  final AudioPlayer? _injectedPlayer;
  AudioPlayer? _player;
  final List<PlaybackSegmentTag> _tags = <PlaybackSegmentTag>[];
  final StreamController<PlaybackPositionSnapshot> _controller =
      StreamController<PlaybackPositionSnapshot>.broadcast();

  StreamSubscription<Duration>? _posSub;
  StreamSubscription<int?>? _indexSub;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<PlayerState>? _stateSub;

  PlaybackPositionSnapshot _snapshot = PlaybackPositionSnapshot.empty;
  int? _lastIndex;
  int _lastPositionMs = 0;
  int _lastDurationMs = 0;
  bool _lastPlaying = false;
  bool _lastCompleted = false;
  bool _isPaused = false;
  bool _disposed = false;

  @override
  Stream<PlaybackPositionSnapshot> get positionStream => _controller.stream;

  @override
  PlaybackPositionSnapshot get currentSnapshot => _snapshot;

  AudioPlayer _ensurePlayer() {
    if (_player != null) return _player!;
    final player = _injectedPlayer ?? AudioPlayer(handleInterruptions: false);
    _player = player;

    _posSub = player.positionStream.listen((pos) {
      _lastPositionMs = pos.inMilliseconds < 0 ? 0 : pos.inMilliseconds;
      _emitSnapshot();
    });
    _indexSub = player.currentIndexStream.listen((idx) {
      _lastIndex = idx;
      _emitSnapshot();
    });
    _durSub = player.durationStream.listen((dur) {
      _lastDurationMs = dur?.inMilliseconds ?? 0;
      _emitSnapshot();
    });
    _stateSub = player.playerStateStream.listen((state) {
      _lastPlaying = state.playing;
      _lastCompleted = state.processingState == ProcessingState.completed;
      _emitSnapshot();
    });

    return player;
  }

  void _emitSnapshot() {
    if (_disposed || _controller.isClosed) return;
    final idx = _lastIndex;
    final tag = (idx != null && idx >= 0 && idx < _tags.length)
        ? _tags[idx]
        : null;
    _snapshot = PlaybackPositionSnapshot(
      segmentIndex: idx,
      segmentTag: tag,
      positionMs: _lastPositionMs,
      durationMs: _lastDurationMs,
      isPlaying: _lastPlaying,
      isCompleted: _lastCompleted,
    );
    _controller.add(_snapshot);
  }

  @override
  Future<void> setQueue(
    List<AudioQueueItem> items, {
    int initialIndex = 0,
    int initialPositionMs = 0,
    bool autoPlay = true,
  }) async {
    if (_disposed) return;
    final player = _ensurePlayer();
    if (player.playing || player.processingState != ProcessingState.idle) {
      await player.stop();
    }
    _tags
      ..clear()
      ..addAll(items.map((e) => e.tag));
    _lastIndex = items.isEmpty ? null : initialIndex.clamp(0, items.length - 1);
    _lastPositionMs = initialPositionMs < 0 ? 0 : initialPositionMs;
    _lastCompleted = false;
    _isPaused = !autoPlay;

    final sources = items
        .map((item) => AudioSource.file(item.filePath, tag: item.tag))
        .toList(growable: false);

    await player.setAudioSources(
      sources,
      initialIndex: _lastIndex,
      initialPosition: Duration(milliseconds: _lastPositionMs),
    );
    if (autoPlay && items.isNotEmpty) {
      unawaited(player.play());
    }
  }

  @override
  Future<void> appendQueueItem(AudioQueueItem item) async {
    if (_disposed) return;
    final player = _ensurePlayer();
    final wasCompleted =
        _lastCompleted || player.processingState == ProcessingState.completed;
    final appendedIdx = _tags.length;
    _tags.add(item.tag);
    await player.addAudioSource(AudioSource.file(item.filePath, tag: item.tag));
    if (wasCompleted && !_isPaused) {
      _lastCompleted = false;
      await player.seek(Duration.zero, index: appendedIdx);
      unawaited(player.play());
    }
  }

  @override
  Future<void> play() async {
    if (_disposed) return;
    _isPaused = false;
    final player = _ensurePlayer();
    unawaited(player.play());
  }

  @override
  Future<void> pause() async {
    if (_disposed || _player == null) return;
    _isPaused = true;
    await _player!.pause();
  }

  @override
  Future<void> stop() async {
    if (_disposed || _player == null) return;
    _isPaused = false;
    await _player!.stop();
    _tags.clear();
    _lastIndex = null;
    _lastPositionMs = 0;
    _lastDurationMs = 0;
    _lastPlaying = false;
    _lastCompleted = false;
    _snapshot = PlaybackPositionSnapshot.empty;
    if (!_controller.isClosed) {
      _controller.add(_snapshot);
    }
  }

  @override
  Future<void> seek({int? segmentIndex, required int positionMs}) async {
    if (_disposed || _player == null) return;
    final safeMs = positionMs < 0 ? 0 : positionMs;
    _lastCompleted = false;
    await _player!.seek(
      Duration(milliseconds: safeMs),
      index: segmentIndex,
    );
  }

  @override
  Future<void> setSpeed(double speed) async {
    if (_disposed) return;
    final player = _ensurePlayer();
    final clamped = speed.clamp(0.8, 2.0);
    await player.setSpeed(clamped);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _posSub?.cancel();
    await _indexSub?.cancel();
    await _durSub?.cancel();
    await _stateSub?.cancel();
    await _player?.dispose();
    _player = null;
    await _controller.close();
  }
}

/// Delegates [AudioPlayerBackend] calls to the currently selected
/// [AudioPlayerEngine], lazily initializing only the active backend and keeping
/// a single broadcast [positionStream] stable across switches.
class SwitchableAudioPlayerBackend implements AudioPlayerBackend {
  SwitchableAudioPlayerBackend({
    AudioPlayerEngine initialEngine = AudioPlayerEngine.justAudio,
    AudioPlayerBackend Function(AudioPlayerEngine engine)? backendFactory,
  }) : _engine = initialEngine,
       _backendFactory = backendFactory ?? _defaultBackendFactory;

  static AudioPlayerBackend _defaultBackendFactory(AudioPlayerEngine engine) {
    return switch (engine) {
      AudioPlayerEngine.justAudio => JustAudioPlayerBackend(),
      AudioPlayerEngine.soloud => SoLoudPlayerBackend(),
    };
  }

  final AudioPlayerBackend Function(AudioPlayerEngine engine) _backendFactory;
  final StreamController<PlaybackPositionSnapshot> _controller =
      StreamController<PlaybackPositionSnapshot>.broadcast();

  AudioPlayerEngine _engine;
  AudioPlayerBackend? _active;
  StreamSubscription<PlaybackPositionSnapshot>? _innerSub;
  PlaybackPositionSnapshot _snapshot = PlaybackPositionSnapshot.empty;
  double? _pendingSpeed;
  bool _disposed = false;

  AudioPlayerEngine get engine => _engine;
  bool get isActiveBackendInitialized => _active != null;

  @override
  Stream<PlaybackPositionSnapshot> get positionStream => _controller.stream;

  @override
  PlaybackPositionSnapshot get currentSnapshot => _snapshot;

  Future<AudioPlayerBackend> _ensureBackend() async {
    if (_active != null) return _active!;
    final backend = _backendFactory(_engine);
    _active = backend;
    _innerSub = backend.positionStream.listen((snap) {
      if (_disposed || _controller.isClosed) return;
      _snapshot = snap;
      _controller.add(snap);
    });
    if (_pendingSpeed != null) {
      await backend.setSpeed(_pendingSpeed!);
    }
    return backend;
  }

  /// Switches to [nextEngine], stopping and disposing any active outgoing
  /// backend without eagerly initializing the new one.
  Future<void> switchEngine(AudioPlayerEngine nextEngine) async {
    if (_disposed || nextEngine == _engine) return;
    await _innerSub?.cancel();
    _innerSub = null;
    final outgoing = _active;
    _active = null;
    if (outgoing != null) {
      await outgoing.stop();
      await outgoing.dispose();
    }
    _engine = nextEngine;
    _snapshot = PlaybackPositionSnapshot.empty;
    if (!_controller.isClosed) {
      _controller.add(_snapshot);
    }
  }

  @override
  Future<void> setQueue(
    List<AudioQueueItem> items, {
    int initialIndex = 0,
    int initialPositionMs = 0,
    bool autoPlay = true,
  }) async {
    if (_disposed) return;
    final backend = await _ensureBackend();
    await backend.setQueue(
      items,
      initialIndex: initialIndex,
      initialPositionMs: initialPositionMs,
      autoPlay: autoPlay,
    );
  }

  @override
  Future<void> appendQueueItem(AudioQueueItem item) async {
    if (_disposed) return;
    final backend = await _ensureBackend();
    await backend.appendQueueItem(item);
  }

  @override
  Future<void> play() async {
    if (_disposed) return;
    final backend = await _ensureBackend();
    await backend.play();
  }

  @override
  Future<void> pause() async {
    if (_disposed || _active == null) return;
    await _active!.pause();
  }

  @override
  Future<void> stop() async {
    if (_disposed) return;
    if (_active != null) {
      await _active!.stop();
    }
    _snapshot = PlaybackPositionSnapshot.empty;
    if (!_controller.isClosed) {
      _controller.add(_snapshot);
    }
  }

  @override
  Future<void> seek({int? segmentIndex, required int positionMs}) async {
    if (_disposed || _active == null) return;
    await _active!.seek(segmentIndex: segmentIndex, positionMs: positionMs);
  }

  @override
  Future<void> setSpeed(double speed) async {
    if (_disposed) return;
    final clamped = speed.clamp(0.8, 2.0);
    _pendingSpeed = clamped;
    if (_active != null) {
      await _active!.setSpeed(clamped);
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _innerSub?.cancel();
    _innerSub = null;
    final active = _active;
    _active = null;
    if (active != null) {
      await active.stop();
      await active.dispose();
    }
    await _controller.close();
  }
}
