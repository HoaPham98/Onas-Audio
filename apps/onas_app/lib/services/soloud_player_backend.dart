import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show VoidCallback, debugPrint;
import 'package:flutter_soloud/flutter_soloud.dart' as soloud;

import 'audio_player_backend.dart';

typedef SoLoudSpeedApplier = void Function(
  soloud.AudioSource source,
  soloud.SoundHandle? handle,
  double speed,
);

/// [AudioPlayerBackend] powered by `flutter_soloud` (`SoLoud` + `miniaudio`)
/// using 100% local file playback (`loadFile`, zero loopback HTTP proxy) and
/// `signalsmith-stretch` (`pitchShiftFilter.timeStretch`) for `0.8x-2.0x`
/// pitch-preserving speech playback with `1.0x` passthrough.
class SoLoudPlayerBackend implements AudioPlayerBackend {
  SoLoudPlayerBackend({soloud.SoLoud? engine, SoLoudSpeedApplier? speedApplier})
    : _injectedEngine = engine,
      _speedApplier = speedApplier;

  final soloud.SoLoud? _injectedEngine;
  final SoLoudSpeedApplier? _speedApplier;
  final List<AudioQueueItem> _queue = <AudioQueueItem>[];
  final Map<int, soloud.AudioSource> _loadedSources =
      <int, soloud.AudioSource>{};
  final Map<int, Future<soloud.AudioSource>> _loadingSources =
      <int, Future<soloud.AudioSource>>{};
  final StreamController<PlaybackPositionSnapshot> _controller =
      StreamController<PlaybackPositionSnapshot>.broadcast();

  StreamSubscription<soloud.StreamSoundEvent>? _eventSub;
  StreamSubscription<Uint8List>? _activeStreamSub;
  VoidCallback? _activeStreamCancel;
  bool _isCurrentStreamSource = false;
  bool _activeStreamEnded = false;
  int _activeStreamTotalBytes = 0;
  int? _oddByteRemainder;
  Timer? _pollTimer;
  soloud.SoundHandle? _activeHandle;
  int? _currentIndex;
  int _lastPositionMs = 0;
  int _lastDurationMs = 0;
  double _speed = 1.0;
  bool _isPlaying = false;
  bool _isPaused = false;
  bool _isCompleted = false;
  bool _disposed = false;
  int _queueGeneration = 0;
  bool _advancingQueue = false;

  PlaybackPositionSnapshot _snapshot = PlaybackPositionSnapshot.empty;

  soloud.SoLoud get _soloud => _injectedEngine ?? soloud.SoLoud.instance;

  @override
  Stream<PlaybackPositionSnapshot> get positionStream => _controller.stream;

  @override
  PlaybackPositionSnapshot get currentSnapshot => _snapshot;

  Future<void> _ensureInitialized() async {
    if (_soloud.isInitialized) return;
    await _soloud.init(lowLatency: false);
  }

  Future<soloud.AudioSource> _loadSourceForIndex(int index) {
    final existing = _loadedSources[index];
    if (existing != null) return Future<soloud.AudioSource>.value(existing);

    final inflight = _loadingSources[index];
    if (inflight != null) return inflight;

    final item = _queue[index];
    final streamSpec = item.pcmStream;
    if (streamSpec != null) {
      final source = _soloud.setBufferStream(
        bufferingType: soloud.BufferingType.preserved,
        bufferingTimeNeeds: 0.25,
        sampleRate: streamSpec.sampleRate,
        channels: streamSpec.channels == 2
            ? soloud.Channels.stereo
            : soloud.Channels.mono,
        format: soloud.BufferType.s16le,
      );
      _loadedSources[index] = source;
      return Future<soloud.AudioSource>.value(source);
    }

    final mode = item.tag.isArchive
        ? soloud.LoadMode.disk
        : soloud.LoadMode.memory;
    final gen = _queueGeneration;
    final future = _soloud
        .loadFile(item.filePath, mode: mode)
        .then((source) async {
          if (_disposed || gen != _queueGeneration) {
            try {
              if (_soloud.isInitialized) {
                await _soloud.disposeSource(source);
              }
            } catch (_) {}
            throw StateError('SoLoud queue disposed before load completed');
          }
          _loadedSources[index] = source;
          return source;
        })
        .whenComplete(() {
          _loadingSources.remove(index);
        });
    _loadingSources[index] = future;
    return future;
  }

  void _preloadNext(int currentIndex) {
    final nextIdx = currentIndex + 1;
    if (nextIdx >= 0 &&
        nextIdx < _queue.length &&
        !_queue[nextIdx].isPcmStream &&
        !_loadedSources.containsKey(nextIdx) &&
        !_loadingSources.containsKey(nextIdx)) {
      unawaited(
        _loadSourceForIndex(nextIdx).then<void>(
          (_) {},
          onError: (Object err) {
            debugPrint(
              '[SoLoudPlayerBackend] preload error idx=$nextIdx: $err',
            );
          },
        ),
      );
    }
  }

  void _applySpeedFilter(
    soloud.AudioSource source, {
    soloud.SoundHandle? handle,
  }) {
    if (handle != null &&
        (!_soloud.isInitialized || !_soloud.getIsValidVoiceHandle(handle))) {
      return;
    }
    final custom = _speedApplier;
    if (custom != null) {
      custom(source, handle, _speed);
      return;
    }
    final isUnity = (_speed - 1.0).abs() < 1e-3;
    if (isUnity) {
      if (source.filters.pitchShiftFilter.isActive) {
        source.filters.pitchShiftFilter.deactivate();
      }
      if (handle != null) {
        _soloud.setRelativePlaySpeed(handle, 1.0);
      }
    } else {
      if (!source.filters.pitchShiftFilter.isActive) {
        source.filters.pitchShiftFilter.activate();
      }
      if (handle != null) {
        source.filters.pitchShiftFilter.timeStretch(handle, _speed);
      }
    }
  }

  Future<void> _startIndex(
    int index, {
    required int initialPositionMs,
    required bool autoPlay,
    required int gen,
  }) async {
    if (_disposed || gen != _queueGeneration) return;
    if (index < 0 || index >= _queue.length) return;

    await _stopActiveHandleOnly();
    final source = await _loadSourceForIndex(index);
    if (_disposed || gen != _queueGeneration) return;

    _currentIndex = index;
    _isCompleted = false;
    _isPaused = !autoPlay;
    _isPlaying = autoPlay;

    final item = _queue[index];
    final streamSpec = item.pcmStream;
    _isCurrentStreamSource = streamSpec != null;
    _activeStreamEnded = streamSpec == null;
    _activeStreamTotalBytes = 0;
    _oddByteRemainder = null;
    _activeStreamCancel = streamSpec?.onCancel;

    final durMs = streamSpec != null
        ? 0
        : _soloud.getLength(source).inMilliseconds;
    _lastDurationMs = durMs < 0 ? 0 : durMs;
    final safePosMs = initialPositionMs < 0
        ? 0
        : (_lastDurationMs > 0
              ? initialPositionMs.clamp(0, _lastDurationMs - 1)
              : (streamSpec != null ? 0 : initialPositionMs));
    _lastPositionMs = safePosMs;

    _applySpeedFilter(source);

    final handle = _soloud.play(source, paused: true);
    _activeHandle = handle;

    if (safePosMs > 0 && streamSpec == null) {
      _soloud.seek(handle, Duration(milliseconds: safePosMs));
    }
    _applySpeedFilter(source, handle: handle);

    await _eventSub?.cancel();
    _eventSub = source.soundEvents.listen((event) {
      if (_disposed || gen != _queueGeneration) return;
      if (event.event == soloud.SoundEventType.handleIsNoMoreValid &&
          event.handle == handle &&
          _activeHandle == handle &&
          _isPlaying &&
          !_isPaused &&
          (!_isCurrentStreamSource || _activeStreamEnded)) {
        unawaited(_onVoiceEndedNaturally(index, gen));
      }
    });

    if (autoPlay) {
      _soloud.setPause(handle, false);
    }

    if (streamSpec != null) {
      _attachPcmStreamSubscription(
        spec: streamSpec,
        source: source,
        handle: handle,
        index: index,
        gen: gen,
      );
    }

    _startPollTimer(gen);
    _emitSnapshot();
    _preloadNext(index);
  }

  void _attachPcmStreamSubscription({
    required PcmAudioStreamSpec spec,
    required soloud.AudioSource source,
    required soloud.SoundHandle handle,
    required int index,
    required int gen,
  }) {
    final bytesPerSec = spec.sampleRate * spec.channels * 2;
    _activeStreamSub = spec.pcmStream.listen(
      (chunk) {
        if (_disposed || gen != _queueGeneration || !_soloud.isInitialized) {
          return;
        }
        final aligned = _alignPcm16(chunk, _oddByteRemainder);
        _oddByteRemainder = aligned.nextRemainder;
        if (aligned.bytes.isEmpty) return;

        try {
          _soloud.addAudioDataStream(source, aligned.bytes);
        } catch (err) {
          debugPrint('[SoLoudPlayerBackend] addAudioDataStream error: $err');
          return;
        }
        _activeStreamTotalBytes += aligned.bytes.length;
        if (bytesPerSec > 0) {
          _lastDurationMs = (_activeStreamTotalBytes * 1000) ~/ bytesPerSec;
        }
      },
      onError: (Object err) {
        _activeStreamEnded = true;
        _oddByteRemainder = null;
        if (_soloud.isInitialized) {
          try {
            _soloud.setDataIsEnded(source);
          } catch (_) {}
        }
        spec.onError?.call(err);
      },
      onDone: () {
        if (_disposed || gen != _queueGeneration) return;
        _activeStreamEnded = true;
        _oddByteRemainder = null;
        if (_soloud.isInitialized) {
          try {
            _soloud.setDataIsEnded(source);
          } catch (_) {}
        }
        spec.onStreamComplete?.call(_activeStreamTotalBytes);
        if (_soloud.isInitialized &&
            _activeHandle == handle &&
            !_soloud.getIsValidVoiceHandle(handle) &&
            _isPlaying &&
            !_isPaused) {
          unawaited(_onVoiceEndedNaturally(index, gen));
        }
      },
      cancelOnError: true,
    );
  }

  static ({Uint8List bytes, int? nextRemainder}) _alignPcm16(
    Uint8List chunk,
    int? pendingByte,
  ) {
    if (chunk.isEmpty) {
      return (bytes: Uint8List(0), nextRemainder: pendingByte);
    }
    final total = (pendingByte != null ? 1 : 0) + chunk.length;
    if (total < 2) {
      return (bytes: Uint8List(0), nextRemainder: pendingByte ?? chunk.first);
    }
    final hasOdd = total.isOdd;
    final emitLen = hasOdd ? total - 1 : total;
    if (pendingByte == null && !hasOdd) {
      return (bytes: chunk, nextRemainder: null);
    }
    final out = Uint8List(emitLen);
    var offset = 0;
    if (pendingByte != null) {
      out[0] = pendingByte;
      offset = 1;
    }
    final copyLen = emitLen - offset;
    out.setRange(offset, emitLen, chunk, 0);
    return (bytes: out, nextRemainder: hasOdd ? chunk[copyLen] : null);
  }

  Future<void> _onVoiceEndedNaturally(int finishedIndex, int gen) async {
    if (_disposed || gen != _queueGeneration || _advancingQueue) return;
    if (_currentIndex != finishedIndex) return;
    _advancingQueue = true;
    try {
      final nextIdx = finishedIndex + 1;
      if (nextIdx < _queue.length) {
        await _startIndex(
          nextIdx,
          initialPositionMs: 0,
          autoPlay: true,
          gen: gen,
        );
        unawaited(_disposeSourceAt(finishedIndex));
      } else {
        await _disposeSourceAt(finishedIndex);
        if (_disposed || gen != _queueGeneration) return;
        _activeHandle = null;
        _isPlaying = false;
        _isPaused = false;
        _isCompleted = true;
        _lastPositionMs = _lastDurationMs;
        _pollTimer?.cancel();
        _pollTimer = null;
        _emitSnapshot();
      }
    } finally {
      _advancingQueue = false;
    }
  }

  void _startPollTimer(int gen) {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 25), (_) {
      if (_disposed || gen != _queueGeneration || !_soloud.isInitialized) {
        return;
      }
      final handle = _activeHandle;
      final idx = _currentIndex;
      if (handle == null || idx == null) return;

      if (!_soloud.getIsValidVoiceHandle(handle)) {
        if (_isPlaying &&
            !_isPaused &&
            !_isCompleted &&
            (!_isCurrentStreamSource || _activeStreamEnded)) {
          unawaited(_onVoiceEndedNaturally(idx, gen));
        }
        return;
      }

      if (_isPlaying && !_isPaused) {
        final posMs = _soloud.getPosition(handle).inMilliseconds;
        _lastPositionMs = posMs < 0 ? 0 : posMs;
        _emitSnapshot();
      }
    });
  }

  void _emitSnapshot() {
    if (_disposed || _controller.isClosed) return;
    final idx = _currentIndex;
    final tag = (idx != null && idx >= 0 && idx < _queue.length)
        ? _queue[idx].tag
        : null;
    _snapshot = PlaybackPositionSnapshot(
      segmentIndex: idx,
      segmentTag: tag,
      positionMs: _lastPositionMs,
      durationMs: _lastDurationMs,
      isPlaying: _isPlaying,
      isCompleted: _isCompleted,
    );
    _controller.add(_snapshot);
  }

  Future<void> _stopActiveHandleOnly() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    await _eventSub?.cancel();
    _eventSub = null;

    final streamSub = _activeStreamSub;
    _activeStreamSub = null;
    final streamCancel = _activeStreamCancel;
    _activeStreamCancel = null;
    final wasStreamSource = _isCurrentStreamSource;
    final prevIdx = _currentIndex;
    _isCurrentStreamSource = false;
    _activeStreamEnded = false;
    _activeStreamTotalBytes = 0;
    _oddByteRemainder = null;
    if (streamSub != null) {
      try {
        await streamSub.cancel();
      } catch (_) {}
    }
    streamCancel?.call();

    final handle = _activeHandle;
    _activeHandle = null;
    if (handle != null && _soloud.isInitialized) {
      try {
        await _soloud.stop(handle);
      } catch (_) {}
    }
    if (wasStreamSource && prevIdx != null) {
      await _disposeSourceAt(prevIdx);
    }
  }

  Future<void> _disposeSourceAt(int index) async {
    final source = _loadedSources.remove(index);
    if (source != null && _soloud.isInitialized) {
      try {
        await _soloud.disposeSource(source);
      } catch (_) {}
    }
  }

  Future<void> _disposeAllLoadedSources() async {
    final sources = _loadedSources.values.toList(growable: false);
    _loadedSources.clear();
    _loadingSources.clear();
    if (!_soloud.isInitialized) return;
    for (final src in sources) {
      try {
        await _soloud.disposeSource(src);
      } catch (_) {}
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
    await _ensureInitialized();
    final gen = ++_queueGeneration;
    await _stopActiveHandleOnly();
    await _disposeAllLoadedSources();

    _queue
      ..clear()
      ..addAll(items);

    if (items.isEmpty) {
      _currentIndex = null;
      _lastPositionMs = 0;
      _lastDurationMs = 0;
      _isPlaying = false;
      _isPaused = false;
      _isCompleted = false;
      _snapshot = PlaybackPositionSnapshot.empty;
      if (!_controller.isClosed) _controller.add(_snapshot);
      return;
    }

    final startIdx = initialIndex.clamp(0, items.length - 1);
    await _startIndex(
      startIdx,
      initialPositionMs: initialPositionMs,
      autoPlay: autoPlay,
      gen: gen,
    );
  }

  @override
  Future<void> appendQueueItem(AudioQueueItem item) async {
    if (_disposed) return;
    _queue.add(item);
    final appendedIdx = _queue.length - 1;
    if (!_soloud.isInitialized) return;

    if (_isCompleted &&
        !_isPaused &&
        _activeHandle == null &&
        !_advancingQueue) {
      await _startIndex(
        appendedIdx,
        initialPositionMs: 0,
        autoPlay: true,
        gen: _queueGeneration,
      );
      return;
    }

    final cur = _currentIndex;
    if (cur != null && appendedIdx == cur + 1) {
      _preloadNext(cur);
    }
  }

  @override
  Future<void> play() async {
    if (_disposed) return;
    await _ensureInitialized();
    final handle = _activeHandle;
    if (handle != null && _soloud.getIsValidVoiceHandle(handle)) {
      _soloud.setPause(handle, false);
      _isPlaying = true;
      _isPaused = false;
      _isCompleted = false;
      _startPollTimer(_queueGeneration);
      _emitSnapshot();
      return;
    }
    if (_queue.isNotEmpty) {
      final idx = (_currentIndex ?? 0).clamp(0, _queue.length - 1);
      await _startIndex(
        idx,
        initialPositionMs: 0,
        autoPlay: true,
        gen: _queueGeneration,
      );
    }
  }

  @override
  Future<void> pause() async {
    if (_disposed || !_soloud.isInitialized) return;
    final handle = _activeHandle;
    if (handle != null && _soloud.getIsValidVoiceHandle(handle)) {
      _lastPositionMs = _soloud.getPosition(handle).inMilliseconds;
      _soloud.setPause(handle, true);
    }
    _isPlaying = false;
    _isPaused = true;
    _pollTimer?.cancel();
    _pollTimer = null;
    _emitSnapshot();
  }

  @override
  Future<void> stop() async {
    if (_disposed) return;
    _queueGeneration++;
    await _stopActiveHandleOnly();
    await _disposeAllLoadedSources();
    _queue.clear();
    _currentIndex = null;
    _lastPositionMs = 0;
    _lastDurationMs = 0;
    _isPlaying = false;
    _isPaused = false;
    _isCompleted = false;
    _snapshot = PlaybackPositionSnapshot.empty;
    if (!_controller.isClosed) {
      _controller.add(_snapshot);
    }
  }

  @override
  Future<void> seek({int? segmentIndex, required int positionMs}) async {
    if (_disposed || _queue.isEmpty) return;
    await _ensureInitialized();
    final safeMs = positionMs < 0 ? 0 : positionMs;
    final targetIdx = (segmentIndex ?? _currentIndex ?? 0).clamp(
      0,
      _queue.length - 1,
    );

    final handle = _activeHandle;
    if (targetIdx == _currentIndex &&
        handle != null &&
        _soloud.getIsValidVoiceHandle(handle)) {
      _soloud.seek(handle, Duration(milliseconds: safeMs));
      _lastPositionMs = safeMs;
      _isCompleted = false;
      _emitSnapshot();
      return;
    }

    final wasPlaying = _isPlaying && !_isPaused;
    final gen = ++_queueGeneration;
    await _startIndex(
      targetIdx,
      initialPositionMs: safeMs,
      autoPlay: wasPlaying,
      gen: gen,
    );
  }

  @override
  Future<void> setSpeed(double speed) async {
    _speed = speed.clamp(0.8, 2.0);
    if (_disposed || !_soloud.isInitialized) return;
    final handle = _activeHandle;
    final idx = _currentIndex;
    final source = idx != null ? _loadedSources[idx] : null;
    if (handle != null && source != null) {
      _applySpeedFilter(source, handle: handle);
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _queueGeneration++;
    await _stopActiveHandleOnly();
    await _disposeAllLoadedSources();
    _queue.clear();
    await _controller.close();
  }
}
