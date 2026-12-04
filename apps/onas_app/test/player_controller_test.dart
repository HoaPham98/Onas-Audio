import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/controllers/player_controller.dart';
import 'package:onas_app/data/audiobook_repository.dart';
import 'package:onas_app/data/onas_database.dart';
import 'package:onas_app/models/audiobook_models.dart';
import 'package:onas_app/services/audio_player_backend.dart';

class _NoopBackend implements AudioPlayerBackend {
  final StreamController<PlaybackPositionSnapshot> _controller =
      StreamController<PlaybackPositionSnapshot>.broadcast();

  @override
  Stream<PlaybackPositionSnapshot> get positionStream => _controller.stream;

  @override
  PlaybackPositionSnapshot get currentSnapshot =>
      PlaybackPositionSnapshot.empty;

  @override
  Future<void> setQueue(
    List<AudioQueueItem> items, {
    int initialIndex = 0,
    int initialPositionMs = 0,
    bool autoPlay = true,
  }) async {}

  @override
  Future<void> appendQueueItem(AudioQueueItem item) async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> seek({int? segmentIndex, required int positionMs}) async {}

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

void main() {
  group('PlayerController', () {
    test('loads book, toggles play/pause, and syncs sentence on seek', () {
      final books = buildSampleLibrary();
      final ctrl = PlayerController(initialBook: books.first);

      expect(ctrl.activeBook?.id, books.first.id);
      expect(ctrl.isPlaying, isFalse);

      ctrl.togglePlayPause();
      expect(ctrl.isPlaying, isTrue);

      ctrl.seekBySeconds(15);
      expect(ctrl.positionInChapterSeconds, 15);
      expect(ctrl.sentenceIndex, greaterThan(0));

      ctrl.seekBySeconds(-30);
      expect(ctrl.positionInChapterSeconds, 0);
      expect(ctrl.sentenceIndex, 0);
    });

    test('clamps speed, selects voice, sleep timer, and formats duration', () {
      final ctrl = PlayerController(initialBook: buildSampleLibrary().first);

      ctrl.setSpeed(1.5);
      expect(ctrl.speed, 1.5);
      ctrl.setSpeed(3.0);
      expect(ctrl.speed, 2.0);
      ctrl.setSpeed(0.2);
      expect(ctrl.speed, 0.8);

      ctrl.setVoice(kOnasVoicePresets.last);
      expect(ctrl.selectedVoice, kOnasVoicePresets.last);

      ctrl.setSleepTimer(30);
      expect(ctrl.sleepTimerMinutes, 30);

      expect(PlayerController.formatDuration(65), '01:05');
      expect(PlayerController.formatDuration(-5), '00:00');
    });

    test('nextSentence advances across chapters and stops at end', () {
      final ctrl = PlayerController(initialBook: buildSampleLibrary().first);
      ctrl.togglePlayPause();
      expect(ctrl.chapterIndex, 0);

      // Chapter 0 has 3 sentences -> 3 advances move to chapter 1 sentence 0.
      ctrl.nextSentence();
      ctrl.nextSentence();
      ctrl.nextSentence();
      expect(ctrl.chapterIndex, 1);
      expect(ctrl.sentenceIndex, 0);

      // Chapter 1 has 2 sentences -> 2 advances reach end and pause.
      ctrl.nextSentence();
      ctrl.nextSentence();
      expect(ctrl.isPlaying, isFalse);
    });

    test('setAudioPlayerEngine switches backend, pauses, and notifies', () async {
      final switchable = SwitchableAudioPlayerBackend(
        initialEngine: AudioPlayerEngine.justAudio,
        backendFactory: (_) => _NoopBackend(),
      );
      final notified = <AudioPlayerEngine>[];
      final ctrl = PlayerController(
        initialBook: buildSampleLibrary().first,
        audioPlayer: switchable,
        initialAudioEngine: AudioPlayerEngine.justAudio,
        onAudioEngineChanged: (engine) async => notified.add(engine),
      );

      ctrl.togglePlayPause();
      expect(ctrl.isPlaying, isTrue);

      await ctrl.setAudioPlayerEngine(AudioPlayerEngine.soloud);

      expect(ctrl.audioPlayerEngine, AudioPlayerEngine.soloud);
      expect(ctrl.isPlaying, isFalse);
      expect(switchable.engine, AudioPlayerEngine.soloud);
      expect(notified, [AudioPlayerEngine.soloud]);

      await switchable.dispose();
    });

    test('setAudioPlayerEngine defaults to soloud and persists even if listener throws', () async {
      final db = OnasDatabase.inMemory();
      final repo = AudiobookRepository(db);
      final ctrl = PlayerController(
        initialBook: buildSampleLibrary().first,
        repository: repo,
        onAudioEngineChanged: (_) async => throw StateError('boom'),
      );

      expect(ctrl.audioPlayerEngine, AudioPlayerEngine.soloud);

      await ctrl.setAudioPlayerEngine(AudioPlayerEngine.justAudio);
      expect(ctrl.audioPlayerEngine, AudioPlayerEngine.justAudio);

      final loaded = await repo.loadAppSettings();
      expect(loaded.audioPlayerEngine, AudioPlayerEngine.justAudio);

      ctrl.dispose();
      await db.close();
    });

    test('seekToChapterPositionMs updates chapter offset and active sentence', () {
      final ctrl = PlayerController(initialBook: buildSampleLibrary().first);
      expect(ctrl.positionInChapterSeconds, 0);
      expect(ctrl.sentenceIndex, 0);

      ctrl.seekToChapterPositionMs(10000);
      expect(ctrl.positionInChapterSeconds, 10);
      expect(ctrl.sentenceIndex, 1);

      ctrl.seekToChapterPositionMs(-500);
      expect(ctrl.positionInChapterSeconds, 0);
      expect(ctrl.sentenceIndex, 0);
    });
  });
}
