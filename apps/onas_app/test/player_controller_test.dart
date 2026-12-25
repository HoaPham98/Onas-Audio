import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/controllers/player_controller.dart';

import 'support/sample_library.dart';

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
