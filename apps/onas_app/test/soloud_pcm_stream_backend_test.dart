import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_soloud/flutter_soloud.dart' as soloud;
import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/services/audio_player_backend.dart';
import 'package:onas_app/services/soloud_player_backend.dart';

class _FakeStreamSource extends Fake implements soloud.AudioSource {
  _FakeStreamSource(this.id, {this.isStream = false});

  final String id;
  final bool isStream;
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

class _FakeStreamingSoLoud extends Fake implements soloud.SoLoud {
  bool _initialized = false;
  int _nextHandleId = 1;
  int _nextStreamId = 1;
  final List<String> calls = <String>[];
  final List<Uint8List> addedChunks = <Uint8List>[];
  final Map<soloud.AudioSource, _FakeStreamSource> sources =
      <soloud.AudioSource, _FakeStreamSource>{};
  final Set<soloud.SoundHandle> validHandles = <soloud.SoundHandle>{};
  final Set<soloud.SoundHandle> pausedHandles = <soloud.SoundHandle>{};
  soloud.SoundHandle? lastHandle;
  soloud.AudioSource? lastStreamSource;
  Duration currentPosition = Duration.zero;
  int disposedCount = 0;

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
    calls.add('init');
  }

  @override
  void setInaudibleBehavior(
    soloud.SoundHandle handle,
    bool mustTick,
    bool kill,
  ) {}

  @override
  soloud.AudioSource setBufferStream({
    int? maxBufferSizeBytes,
    Duration? maxBufferSizeDuration,
    soloud.BufferingType bufferingType = soloud.BufferingType.preserved,
    double bufferingTimeNeeds = 2,
    int sampleRate = 24000,
    soloud.Channels channels = soloud.Channels.mono,
    soloud.BufferType format = soloud.BufferType.s16le,
    bool autoDispose = false,
    void Function(bool isBuffering, int handle, double time)? onBuffering,
    void Function(soloud.AudioMetadata)? onMetadata,
  }) {
    calls.add(
      'setBufferStream:${bufferingType.name}:${format.name}:${channels.name}:$sampleRate',
    );
    final src = _FakeStreamSource('stream_${_nextStreamId++}', isStream: true);
    sources[src] = src;
    lastStreamSource = src;
    return src;
  }

  @override
  void addAudioDataStream(soloud.AudioSource source, Uint8List audioChunk) {
    calls.add('addAudioDataStream:${audioChunk.length}');
    addedChunks.add(Uint8List.fromList(audioChunk));
  }

  @override
  void setDataIsEnded(soloud.AudioSource source) {
    calls.add('setDataIsEnded');
  }

  @override
  Future<soloud.AudioSource> loadFile(
    String path, {
    soloud.LoadMode mode = soloud.LoadMode.memory,
    bool autoDispose = false,
  }) async {
    calls.add('loadFile:$path');
    final src = _FakeStreamSource(path);
    sources[src] = src;
    return src;
  }

  @override
  Future<void> disposeSource(soloud.AudioSource sound) async {
    disposedCount++;
    calls.add('disposeSource:${sources[sound]?.id}');
    final fake = sources.remove(sound);
    await fake?.close();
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
    if (paused) pausedHandles.add(handle);
    lastHandle = handle;
    calls.add('play:${sources[sound]?.id}:paused=$paused');
    return handle;
  }

  @override
  void seek(soloud.SoundHandle handle, Duration time) {
    currentPosition = time;
    calls.add('seek:${time.inMilliseconds}');
  }

  @override
  void setPause(soloud.SoundHandle handle, bool pause) {
    if (pause) {
      pausedHandles.add(handle);
    } else {
      pausedHandles.remove(handle);
    }
    calls.add('setPause:$pause');
  }

  @override
  Duration getPosition(soloud.SoundHandle handle) => currentPosition;

  @override
  Future<void> stop(soloud.SoundHandle handle) async {
    validHandles.remove(handle);
    pausedHandles.remove(handle);
    calls.add('stop');
  }

  @override
  void setRelativePlaySpeed(soloud.SoundHandle handle, double speed) {}
}

class _RoutingFakeBackend implements AudioPlayerBackend {
  _RoutingFakeBackend(this.engine);
  final AudioPlayerEngine engine;
  final StreamController<PlaybackPositionSnapshot> _ctrl =
      StreamController<PlaybackPositionSnapshot>.broadcast();
  final List<String> calls = <String>[];
  bool disposed = false;

  @override
  Stream<PlaybackPositionSnapshot> get positionStream => _ctrl.stream;

  @override
  PlaybackPositionSnapshot get currentSnapshot => PlaybackPositionSnapshot.empty;

  @override
  Future<void> setQueue(
    List<AudioQueueItem> items, {
    int initialIndex = 0,
    int initialPositionMs = 0,
    bool autoPlay = true,
  }) async {
    calls.add('setQueue:${items.length}');
  }

  @override
  Future<void> appendQueueItem(AudioQueueItem item) async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> stop() async => calls.add('stop');

  @override
  Future<void> seek({int? segmentIndex, required int positionMs}) async {}

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> dispose() async {
    disposed = true;
    await _ctrl.close();
  }
}

void main() {
  group('SoLoudPlayerBackend PCM BufferStream', () {
    test('streams odd-byte chunks aligned as s16le preserved, supports speed/pause/resume, and advances to next WAV', () async {
      final fakeSoloud = _FakeStreamingSoLoud();
      final speedCalls = <(soloud.SoundHandle?, double)>[];
      final backend = SoLoudPlayerBackend(
        engine: fakeSoloud,
        speedApplier: (_, handle, speed) => speedCalls.add((handle, speed)),
      );

      final pcmCtrl = StreamController<Uint8List>();
      var completeBytes = 0;

      await backend.setQueue([
        AudioQueueItem(
          tag: const PlaybackSegmentTag(segmentId: 'remote_u0', utteranceIndex: 0),
          pcmStream: PcmAudioStreamSpec(
            pcmStream: pcmCtrl.stream,
            sampleRate: 24000,
            onStreamComplete: (total) => completeBytes = total,
          ),
        ),
        const AudioQueueItem(
          filePath: 'u1.wav',
          tag: PlaybackSegmentTag(segmentId: 'remote_u1', utteranceIndex: 1),
        ),
      ]);

      expect(
        fakeSoloud.calls,
        contains('setBufferStream:preserved:s16le:mono:24000'),
      );
      expect(backend.currentSnapshot.isPlaying, isTrue);

      // Push odd-length chunks: 3 bytes + 3 bytes -> [1,2] and [3,4,5,6]
      pcmCtrl.add(Uint8List.fromList([1, 2, 3]));
      await Future<void>.delayed(Duration.zero);
      expect(fakeSoloud.addedChunks, [
        Uint8List.fromList([1, 2]),
      ]);

      pcmCtrl.add(Uint8List.fromList([4, 5, 6]));
      await Future<void>.delayed(Duration.zero);
      expect(fakeSoloud.addedChunks, [
        Uint8List.fromList([1, 2]),
        Uint8List.fromList([3, 4, 5, 6]),
      ]);

      // Speed adjustment applies to active stream handle.
      await backend.setSpeed(1.5);
      expect(speedCalls.last.$2, 1.5);

      // Pause and resume preserve stream state.
      fakeSoloud.currentPosition = const Duration(milliseconds: 120);
      await backend.pause();
      expect(backend.currentSnapshot.isPlaying, isFalse);
      expect(backend.currentSnapshot.positionMs, 120);
      await backend.play();
      expect(backend.currentSnapshot.isPlaying, isTrue);

      // Handle becoming invalid BEFORE stream ends does not advance prematurely.
      final streamSource = fakeSoloud.lastStreamSource as _FakeStreamSource;
      final streamHandle = fakeSoloud.lastHandle!;
      streamSource.emitFinished(streamHandle);
      await Future<void>.delayed(Duration.zero);
      expect(backend.currentSnapshot.segmentIndex, 0);

      // Closing stream marks setDataIsEnded and advances on natural handle end.
      await pcmCtrl.close();
      await Future<void>.delayed(Duration.zero);
      expect(completeBytes, 6);
      expect(fakeSoloud.calls, contains('setDataIsEnded'));

      fakeSoloud.validHandles.remove(streamHandle);
      streamSource.emitFinished(streamHandle);
      await Future<void>.delayed(Duration.zero);

      expect(backend.currentSnapshot.segmentIndex, 1);
      expect(backend.currentSnapshot.segmentTag?.segmentId, 'remote_u1');
      expect(fakeSoloud.disposedCount, greaterThanOrEqualTo(1));

      await backend.dispose();
    });

    test('stop() mid-stream cancels subscription, invokes onCancel, and disposes stream source', () async {
      final fakeSoloud = _FakeStreamingSoLoud();
      final backend = SoLoudPlayerBackend(
        engine: fakeSoloud,
        speedApplier: (_, _, _) {},
      );
      final pcmCtrl = StreamController<Uint8List>();
      var cancelCalled = false;

      await backend.setQueue([
        AudioQueueItem(
          tag: const PlaybackSegmentTag(segmentId: 'stream_0'),
          pcmStream: PcmAudioStreamSpec(
            pcmStream: pcmCtrl.stream,
            sampleRate: 24000,
            onCancel: () => cancelCalled = true,
          ),
        ),
      ]);

      await backend.stop();
      expect(cancelCalled, isTrue);
      expect(fakeSoloud.disposedCount, 1);
      expect(backend.currentSnapshot.isPlaying, isFalse);

      await pcmCtrl.close();
      await backend.dispose();
    });
  });

  group('SwitchableAudioPlayerBackend remote SoLoud routing', () {
    test('routes to SoLoud when preferSoLoudOverride is enabled without mutating saved engine', () async {
      final created = <_RoutingFakeBackend>[];
      final switchable = SwitchableAudioPlayerBackend(
        initialEngine: AudioPlayerEngine.justAudio,
        backendFactory: (engine) {
          final b = _RoutingFakeBackend(engine);
          created.add(b);
          return b;
        },
      );

      await switchable.setQueue(const [
        AudioQueueItem(
          filePath: 'local.wav',
          tag: PlaybackSegmentTag(segmentId: 'l0'),
        ),
      ]);
      expect(created.last.engine, AudioPlayerEngine.justAudio);

      // Enabling remote override stops just_audio and routes next playback to SoLoud.
      await switchable.setPreferSoLoudOverride(true);
      expect(created.first.disposed, isTrue);
      expect(switchable.engine, AudioPlayerEngine.justAudio);
      expect(switchable.effectiveEngine, AudioPlayerEngine.soloud);

      await switchable.setQueue(const [
        AudioQueueItem(
          filePath: 'remote.wav',
          tag: PlaybackSegmentTag(segmentId: 'r0'),
        ),
      ]);
      expect(created.last.engine, AudioPlayerEngine.soloud);

      // Disabling override restores saved just_audio engine cleanly.
      await switchable.setPreferSoLoudOverride(false);
      expect(switchable.effectiveEngine, AudioPlayerEngine.justAudio);

      await switchable.dispose();
    });
  });
}
