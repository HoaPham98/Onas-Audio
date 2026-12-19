import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/services/audio_session_guard.dart';

class _PlaybackFlag extends ChangeNotifier {
  bool playing = false;

  void setPlaying(bool value) {
    if (playing == value) return;
    playing = value;
    notifyListeners();
  }
}

void main() {
  group('AudioSessionGuard', () {
    late StreamController<AudioInterruptionEvent> interruptions;
    late StreamController<void> noisy;
    late _PlaybackFlag state;
    late int pauseCount;
    late int resumeCount;
    late AudioSessionGuard guard;

    setUp(() {
      interruptions = StreamController<AudioInterruptionEvent>.broadcast();
      noisy = StreamController<void>.broadcast();
      state = _PlaybackFlag();
      pauseCount = 0;
      resumeCount = 0;
      guard = AudioSessionGuard(
        isPlaying: () => state.playing,
        onPause: () {
          pauseCount++;
          state.setPlaying(false);
        },
        onResume: () {
          resumeCount++;
          state.setPlaying(true);
        },
        interruptionStream: interruptions.stream,
        becomingNoisyStream: noisy.stream,
        playbackListenable: state,
      );
    });

    tearDown(() async {
      await guard.dispose();
      await interruptions.close();
      await noisy.close();
      state.dispose();
    });

    test('becomingNoisy pauses immediately and never auto-resumes', () async {
      state.setPlaying(true);
      noisy.add(null);
      await Future<void>.delayed(Duration.zero);

      expect(state.playing, isFalse);
      expect(pauseCount, 1);
      expect(resumeCount, 0);
      expect(guard.pausedByInterruption, isFalse);
    });

    test('pauses on transient pause/duck interruption and resumes on end', () async {
      state.setPlaying(true);

      interruptions.add(
        AudioInterruptionEvent(true, AudioInterruptionType.duck),
      );
      await Future<void>.delayed(Duration.zero);
      expect(state.playing, isFalse);
      expect(pauseCount, 1);
      expect(guard.pausedByInterruption, isTrue);

      interruptions.add(
        AudioInterruptionEvent(false, AudioInterruptionType.duck),
      );
      await Future<void>.delayed(Duration.zero);
      expect(state.playing, isTrue);
      expect(resumeCount, 1);
      expect(guard.pausedByInterruption, isFalse);
    });

    test('does not auto-resume if user interacted during interruption', () async {
      state.setPlaying(true);
      interruptions.add(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
      );
      await Future<void>.delayed(Duration.zero);
      expect(guard.pausedByInterruption, isTrue);

      // User manually resumes and pauses before interruption ends.
      state.setPlaying(true);
      state.setPlaying(false);
      expect(guard.pausedByInterruption, isFalse);

      interruptions.add(
        AudioInterruptionEvent(false, AudioInterruptionType.pause),
      );
      await Future<void>.delayed(Duration.zero);
      expect(state.playing, isFalse);
      expect(resumeCount, 0);
    });

    test('activates and deactivates audio focus with playback state', () async {
      final localInterruptions =
          StreamController<AudioInterruptionEvent>.broadcast();
      final localNoisy = StreamController<void>.broadcast();
      final localState = _PlaybackFlag();
      final activeCalls = <bool>[];
      final focusGuard = AudioSessionGuard(
        isPlaying: () => localState.playing,
        onPause: () => localState.setPlaying(false),
        onResume: () => localState.setPlaying(true),
        interruptionStream: localInterruptions.stream,
        becomingNoisyStream: localNoisy.stream,
        playbackListenable: localState,
        onSetActive: (active) async {
          activeCalls.add(active);
          return true;
        },
      );

      localState.setPlaying(true);
      await Future<void>.delayed(Duration.zero);
      expect(activeCalls, [true]);

      // Transient interruption keeps focus active until interruption ends or user stops.
      localInterruptions.add(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
      );
      await Future<void>.delayed(Duration.zero);
      expect(localState.playing, isFalse);
      expect(activeCalls, [true]);

      // Interruption ends -> resumes playback, focus stays active.
      localInterruptions.add(
        AudioInterruptionEvent(false, AudioInterruptionType.pause),
      );
      await Future<void>.delayed(Duration.zero);
      expect(localState.playing, isTrue);
      expect(activeCalls, [true]);

      // Manual pause/stop abandons focus.
      localState.setPlaying(false);
      await Future<void>.delayed(Duration.zero);
      expect(activeCalls, [true, false]);

      localState.setPlaying(true);
      await Future<void>.delayed(Duration.zero);
      expect(activeCalls, [true, false, true]);

      await focusGuard.dispose();
      expect(activeCalls, [true, false, true, false]);
      await localInterruptions.close();
      await localNoisy.close();
      localState.dispose();
    });
  });
}
