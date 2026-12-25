import 'dart:async';

import 'package:flutter_soloud/flutter_soloud.dart' as soloud;
import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/services/audio_player_backend.dart';
import 'package:onas_app/services/soloud_player_backend.dart';

void main() {
  group('ensureSoLoudInitialized', () {
    test('coalesces concurrent init calls on an uninitialized engine', () async {
      final fakeSoloud = _FakeSoLoud();
      await Future.wait([
        ensureSoLoudInitialized(fakeSoloud),
        ensureSoLoudInitialized(fakeSoloud),
      ]);
      expect(fakeSoloud.initCalls, 1);
      expect(fakeSoloud.isInitialized, isTrue);

      await ensureSoLoudInitialized(fakeSoloud);
      expect(fakeSoloud.initCalls, 1);
    });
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
  int initCalls = 0;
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
    initCalls++;
    await Future<void>.delayed(const Duration(milliseconds: 5));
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
