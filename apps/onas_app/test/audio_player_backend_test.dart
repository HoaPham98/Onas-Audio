import 'dart:async';

import 'package:flutter_soloud/flutter_soloud.dart' as soloud;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:onas_app/services/audio_player_backend.dart';
import 'package:onas_app/services/soloud_player_backend.dart';

class _FakeBackend implements AudioPlayerBackend {
  _FakeBackend(this.engine);

  final AudioPlayerEngine engine;
  final StreamController<PlaybackPositionSnapshot> _controller =
      StreamController<PlaybackPositionSnapshot>.broadcast();

  PlaybackPositionSnapshot _snapshot = PlaybackPositionSnapshot.empty;
  final List<String> calls = <String>[];
  double? lastSpeed;
  bool disposed = false;

  @override
  Stream<PlaybackPositionSnapshot> get positionStream => _controller.stream;

  @override
  PlaybackPositionSnapshot get currentSnapshot => _snapshot;

  @override
  Future<void> setQueue(
    List<AudioQueueItem> items, {
    int initialIndex = 0,
    int initialPositionMs = 0,
    bool autoPlay = true,
  }) async {
    calls.add('setQueue:${items.length}');
    _snapshot = PlaybackPositionSnapshot(
      segmentIndex: initialIndex,
      segmentTag: items.isEmpty ? null : items[initialIndex].tag,
      positionMs: initialPositionMs,
      durationMs: 1200,
      isPlaying: autoPlay,
      isCompleted: false,
    );
    if (!_controller.isClosed) {
      _controller.add(_snapshot);
    }
  }

  @override
  Future<void> appendQueueItem(AudioQueueItem item) async {
    calls.add('append:${item.tag.segmentId}');
  }

  @override
  Future<void> play() async {
    calls.add('play');
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    _snapshot = PlaybackPositionSnapshot.empty;
    if (!_controller.isClosed) {
      _controller.add(_snapshot);
    }
  }

  @override
  Future<void> seek({int? segmentIndex, required int positionMs}) async {
    calls.add('seek:$segmentIndex@$positionMs');
  }

  @override
  Future<void> setSpeed(double speed) async {
    lastSpeed = speed;
    calls.add('setSpeed:$speed');
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    calls.add('dispose');
    await _controller.close();
  }
}

void main() {
  group('SwitchableAudioPlayerBackend', () {
    test('lazily creates backend on demand and switches cleanly', () async {
      final created = <_FakeBackend>[];
      final switchable = SwitchableAudioPlayerBackend(
        initialEngine: AudioPlayerEngine.justAudio,
        backendFactory: (engine) {
          final backend = _FakeBackend(engine);
          created.add(backend);
          return backend;
        },
      );

      // Idle creation or switching while idle does not instantiate backends.
      expect(created, isEmpty);
      expect(switchable.isActiveBackendInitialized, isFalse);

      await switchable.setSpeed(1.4);
      expect(created, isEmpty);

      await switchable.switchEngine(AudioPlayerEngine.soloud);
      expect(switchable.engine, AudioPlayerEngine.soloud);
      expect(created, isEmpty);

      final snapshots = <PlaybackPositionSnapshot>[];
      final sub = switchable.positionStream.listen(snapshots.add);

      // First playback call initializes SoLoud backend with pending speed.
      await switchable.setQueue(const <AudioQueueItem>[
        AudioQueueItem(
          filePath: 'test.wav',
          tag: PlaybackSegmentTag(segmentId: 'seg-0'),
        ),
      ]);
      expect(created, hasLength(1));
      expect(created.first.engine, AudioPlayerEngine.soloud);
      expect(created.first.lastSpeed, 1.4);
      expect(switchable.isActiveBackendInitialized, isTrue);
      expect(switchable.currentSnapshot.segmentTag?.segmentId, 'seg-0');

      // Switching back stops & disposes outgoing backend and stays lazy.
      await switchable.switchEngine(AudioPlayerEngine.justAudio);
      expect(created.first.calls, contains('stop'));
      expect(created.first.disposed, isTrue);
      expect(switchable.engine, AudioPlayerEngine.justAudio);
      expect(switchable.isActiveBackendInitialized, isFalse);
      expect(switchable.currentSnapshot.segmentTag, isNull);

      // Subsequent setQueue instantiates just_audio backend and preserves stream.
      await switchable.setQueue(const <AudioQueueItem>[
        AudioQueueItem(
          filePath: 'test2.wav',
          tag: PlaybackSegmentTag(segmentId: 'seg-1'),
        ),
      ]);
      expect(created, hasLength(2));
      expect(created.last.engine, AudioPlayerEngine.justAudio);
      expect(created.last.lastSpeed, 1.4);
      expect(switchable.currentSnapshot.segmentTag?.segmentId, 'seg-1');

      await Future<void>.delayed(Duration.zero);
      expect(
        snapshots.map((s) => s.segmentTag?.segmentId).whereType<String>(),
        containsAllInOrder(<String>['seg-0', 'seg-1']),
      );

      await sub.cancel();
      await switchable.dispose();
      expect(created.last.disposed, isTrue);
    });
  });

  group('JustAudioPlayerBackend hardening', () {
    test(
      'stops active session before setQueue and resumes appended segment after EOF',
      () async {
        final fakePlayer = _FakeJustAudioPlayer();
        final backend = JustAudioPlayerBackend(player: fakePlayer);

        await backend.setQueue(const <AudioQueueItem>[
          AudioQueueItem(
            filePath: 'u0.wav',
            tag: PlaybackSegmentTag(segmentId: 'u0'),
          ),
        ]);
        expect(fakePlayer.calls, [
          'setAudioSources:1',
          'play',
        ]);

        // Second setQueue stops the active/playing session before reloading.
        fakePlayer.emitState(
          playing: true,
          state: ja.ProcessingState.ready,
          index: 0,
        );
        await Future<void>.delayed(Duration.zero);

        await backend.setQueue(const <AudioQueueItem>[
          AudioQueueItem(
            filePath: 'u1.wav',
            tag: PlaybackSegmentTag(segmentId: 'u1'),
          ),
        ]);
        expect(fakePlayer.calls, [
          'setAudioSources:1',
          'play',
          'stop',
          'setAudioSources:1',
          'play',
        ]);

        // Reaching EOF then appending while not paused seeks to appended index and plays.
        fakePlayer.calls.clear();
        fakePlayer.emitState(
          playing: false,
          state: ja.ProcessingState.completed,
          index: 0,
        );
        await Future<void>.delayed(Duration.zero);

        await backend.appendQueueItem(
          const AudioQueueItem(
            filePath: 'u2.wav',
            tag: PlaybackSegmentTag(segmentId: 'u2'),
          ),
        );
        expect(fakePlayer.calls, [
          'addAudioSource',
          'seek:1@0',
          'play',
        ]);

        // Wait microtask then dispose.
        await Future<void>.delayed(Duration.zero);
        await backend.dispose();
      },
    );
  });

  group('SoLoudPlayerBackend hardening', () {
    test(
      'auto-starts newly appended segment after reaching tail EOF while playing',
      () async {
        final fakeSoloud = _FakeSoLoud();
        final speedCalls = <(soloud.SoundHandle?, double)>[];
        final backend = SoLoudPlayerBackend(
          engine: fakeSoloud,
          speedApplier: (_, handle, speed) => speedCalls.add((handle, speed)),
        );

        await backend.setQueue(const <AudioQueueItem>[
          AudioQueueItem(
            filePath: 'seg0.wav',
            tag: PlaybackSegmentTag(segmentId: 'seg0', utteranceIndex: 0),
          ),
        ]);
        expect(backend.currentSnapshot.segmentIndex, 0);
        expect(backend.currentSnapshot.isPlaying, isTrue);

        // Simulate natural completion at tail before next item is appended.
        final firstHandle = fakeSoloud.lastHandle!;
        final firstSource = fakeSoloud.sources['seg0.wav']!;
        firstSource.emitFinished(firstHandle);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(backend.currentSnapshot.isCompleted, isTrue);
        expect(backend.currentSnapshot.isPlaying, isFalse);

        // Appending seg1 while not paused should immediately start playing seg1.
        await backend.appendQueueItem(
          const AudioQueueItem(
            filePath: 'seg1.wav',
            tag: PlaybackSegmentTag(segmentId: 'seg1', utteranceIndex: 1),
          ),
        );
        expect(backend.currentSnapshot.segmentIndex, 1);
        expect(backend.currentSnapshot.segmentTag?.segmentId, 'seg1');
        expect(backend.currentSnapshot.isPlaying, isTrue);
        expect(backend.currentSnapshot.isCompleted, isFalse);
        expect(speedCalls, isNotEmpty);

        await backend.dispose();
      },
    );
  });
}

class _FakeJustAudioPlayer extends Fake implements ja.AudioPlayer {
  final StreamController<Duration> _posCtrl =
      StreamController<Duration>.broadcast();
  final StreamController<int?> _idxCtrl = StreamController<int?>.broadcast();
  final StreamController<Duration?> _durCtrl =
      StreamController<Duration?>.broadcast();
  final StreamController<ja.PlayerState> _stateCtrl =
      StreamController<ja.PlayerState>.broadcast();

  final List<String> calls = <String>[];
  bool _playing = false;
  ja.ProcessingState _processingState = ja.ProcessingState.idle;

  @override
  Stream<Duration> get positionStream => _posCtrl.stream;

  @override
  Stream<int?> get currentIndexStream => _idxCtrl.stream;

  @override
  Stream<Duration?> get durationStream => _durCtrl.stream;

  @override
  Stream<ja.PlayerState> get playerStateStream => _stateCtrl.stream;

  @override
  bool get playing => _playing;

  @override
  ja.ProcessingState get processingState => _processingState;

  void emitState({
    required bool playing,
    required ja.ProcessingState state,
    int? index,
  }) {
    _playing = playing;
    _processingState = state;
    if (index != null) _idxCtrl.add(index);
    _stateCtrl.add(ja.PlayerState(playing, state));
  }

  @override
  Future<Duration?> setAudioSources(
    List<ja.AudioSource> children, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ja.ShuffleOrder? shuffleOrder,
  }) async {
    calls.add('setAudioSources:${children.length}');
    _processingState = ja.ProcessingState.ready;
    return const Duration(seconds: 2);
  }

  @override
  Future<void> addAudioSource(ja.AudioSource audioSource) async {
    calls.add('addAudioSource');
  }

  @override
  Future<void> play() async {
    calls.add('play');
    _playing = true;
    _stateCtrl.add(ja.PlayerState(true, _processingState));
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    _playing = false;
    _stateCtrl.add(ja.PlayerState(false, _processingState));
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    _playing = false;
    _processingState = ja.ProcessingState.idle;
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    calls.add('seek:$index@${position?.inMilliseconds ?? 0}');
    if (index != null) _idxCtrl.add(index);
    if (_processingState == ja.ProcessingState.completed) {
      _processingState = ja.ProcessingState.ready;
    }
  }

  @override
  Future<void> setSpeed(double speed) async {
    calls.add('setSpeed:$speed');
  }

  @override
  Future<void> dispose() async {
    await _posCtrl.close();
    await _idxCtrl.close();
    await _durCtrl.close();
    await _stateCtrl.close();
  }
}

class _FakeSoLoudSource extends Fake implements soloud.AudioSource {
  _FakeSoLoudSource(this.path);

  final String path;
  final StreamController<soloud.StreamSoundEvent> _events =
      StreamController<soloud.StreamSoundEvent>.broadcast();

  @override
  Stream<soloud.StreamSoundEvent> get soundEvents => _events.stream;

  void emitFinished(soloud.SoundHandle handle) {
    if (!_events.isClosed) {
      _events.add((
        event: soloud.SoundEventType.handleIsNoMoreValid,
        sound: this,
        handle: handle,
      ));
    }
  }

  Future<void> close() => _events.close();
}

class _FakeSoLoud extends Fake implements soloud.SoLoud {
  bool _initialized = false;
  int _nextHandleId = 1;
  final Map<String, _FakeSoLoudSource> sources = <String, _FakeSoLoudSource>{};
  final Set<soloud.SoundHandle> validHandles = <soloud.SoundHandle>{};
  soloud.SoundHandle? lastHandle;

  @override
  bool get isInitialized => _initialized;

  @override
  Future<void> init({
    soloud.PlaybackDevice? device,
    bool automaticCleanup = false,
    int sampleRate = 44100,
    int bufferSize = 2048,
    soloud.Channels channels = soloud.Channels.stereo,
    bool lowLatency = true,
    soloud.AndroidAAudioAttributes androidAAudioAttributes =
        soloud.AndroidAAudioAttributes.mediaMusic,
    soloud.LinuxAudioBackend linuxAudioBackend = soloud.LinuxAudioBackend.auto,
    int? devicePeriodFrames,
    int? renderAheadFrames,
  }) async {
    _initialized = true;
  }

  @override
  void setInaudibleBehavior(
    soloud.SoundHandle handle,
    bool mustTick,
    bool kill,
  ) {}

  @override
  Future<soloud.AudioSource> loadFile(
    String path, {
    soloud.LoadMode mode = soloud.LoadMode.memory,
    bool autoDispose = false,
  }) async {
    final src = _FakeSoLoudSource(path);
    sources[path] = src;
    return src;
  }

  @override
  Future<void> disposeSource(soloud.AudioSource sound) async {
    if (sound is _FakeSoLoudSource) {
      validHandles.clear();
      await sound.close();
    }
  }

  @override
  Duration getLength(soloud.AudioSource sound) =>
      const Duration(milliseconds: 1500);

  @override
  bool getIsValidVoiceHandle(soloud.SoundHandle handle) =>
      validHandles.contains(handle);

  @override
  soloud.SoundHandle play(
    soloud.AudioSource sound, {
    int busId = 0,
    double volume = 1,
    double pan = 0,
    bool paused = false,
    bool looping = false,
    Duration loopingStartAt = Duration.zero,
    Duration? loopingEndAt,
    int? loopingStartOffsetAt,
    int? loopingEndOffsetAt,
    double scale = 1,
  }) {
    final handle = soloud.SoundHandle(_nextHandleId++);
    validHandles.add(handle);
    lastHandle = handle;
    return handle;
  }

  @override
  void seek(soloud.SoundHandle handle, Duration time) {}

  @override
  void setPause(soloud.SoundHandle handle, bool pause) {}

  @override
  Duration getPosition(soloud.SoundHandle handle) => Duration.zero;

  @override
  Future<void> stop(soloud.SoundHandle handle) async {
    validHandles.remove(handle);
  }

  @override
  void setRelativePlaySpeed(soloud.SoundHandle handle, double speed) {}
}
