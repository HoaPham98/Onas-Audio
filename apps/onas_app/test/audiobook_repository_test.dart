import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/data/audiobook_repository.dart';
import 'package:onas_app/data/onas_database.dart';
import 'package:onas_app/epub/epub_isolate_parser.dart';
import 'package:onas_app/epub/utterance_packer.dart';
import 'package:onas_app/services/audio_player_backend.dart';
import 'package:onas_app/theme/onas_theme.dart';

void main() {
  late OnasDatabase db;
  late AudiobookRepository repo;

  setUp(() {
    db = OnasDatabase.inMemory();
    repo = AudiobookRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  group('AudiobookRepository (Drift)', () {
    test('seedIfEmpty populates starter books once and loads chapters lazily', () async {
      await repo.seedIfEmpty();
      await repo.seedIfEmpty(); // idempotent

      final books = await repo.watchBooks().first;
      expect(books.length, 4);
      expect(books.first.chapters.first.sentences, isEmpty);

      final sentences = await repo.loadChapterSentences(
        books.first.chapters.first.id,
      );
      expect(sentences, isNotEmpty);
    });

    test('importParsedEpub persists and deleteBook cascades all child rows', () async {
      const parsed = ParsedEpub(
        title: 'Sách Kiểm Thử',
        author: 'Tác Giả A',
        language: 'VI',
        chapters: [
          ParsedChapter(
            orderIndex: 0,
            title: 'Chương 1',
            paragraphs: [ParsedParagraph(orderIndex: 0, kind: 'body')],
            sentences: [
              ParsedSentence(
                orderIndex: 0,
                paragraphOrder: 0,
                displayText: 'Câu thử nghiệm dài hơn năm âm tiết.',
                durationSeconds: 5,
              ),
            ],
            utterances: [
              PackedUtterance(
                orderIndex: 0,
                firstSentenceOrder: 0,
                lastSentenceOrder: 0,
                speechText: 'Câu thử nghiệm dài hơn năm âm tiết.',
                pauseMs: 0,
                isSpeakable: true,
              ),
            ],
            totalDurationSeconds: 5,
          ),
        ],
      );

      final imported = await repo.importParsedEpub(parsed);
      expect((await repo.watchBooks().first).length, 1);

      await repo.deleteBook(imported.id);
      expect(await repo.watchBooks().first, isEmpty);
      expect(await db.select(db.chapters).get(), isEmpty);
      expect(await db.select(db.paragraphs).get(), isEmpty);
      expect(await db.select(db.sentences).get(), isEmpty);
      expect(await db.select(db.ttsUtterances).get(), isEmpty);
    });

    test('loadOrRepackUtterances re-packs chapter when packing config changes', () async {
      const parsed = ParsedEpub(
        title: 'Sách Re-pack',
        author: 'Tác Giả B',
        language: 'VI',
        chapters: [
          ParsedChapter(
            orderIndex: 0,
            title: 'Chương 1',
            paragraphs: [ParsedParagraph(orderIndex: 0, kind: 'body')],
            sentences: [
              ParsedSentence(
                orderIndex: 0,
                paragraphOrder: 0,
                displayText: 'Tôi đi.',
                durationSeconds: 2,
              ),
              ParsedSentence(
                orderIndex: 1,
                paragraphOrder: 0,
                displayText: 'Trời hôm nay rất đẹp.',
                durationSeconds: 3,
              ),
            ],
            utterances: [
              PackedUtterance(
                orderIndex: 0,
                firstSentenceOrder: 0,
                lastSentenceOrder: 1,
                speechText: 'Tôi đi. Trời hôm nay rất đẹp.',
                pauseMs: 0,
                isSpeakable: true,
              ),
            ],
            totalDurationSeconds: 5,
          ),
        ],
      );

      final book = await repo.importParsedEpub(parsed);
      final chapterId = book.chapters.first.id;

      // Default config -> 1 merged utterance.
      final initial = await repo.loadOrRepackUtterances(chapterId);
      expect(initial.length, 1);

      // Custom config with minSyllables=2, minChars=5 -> re-packs into 2 utterances.
      const custom = UtterancePackingConfig(minSyllables: 2, minChars: 5);
      final repacked = await repo.loadOrRepackUtterances(
        chapterId,
        config: custom,
      );
      expect(repacked.length, 2);
      expect(repacked[0].speechText, 'Tôi đi.');
    });

    test('persists reading progress and app settings', () async {
      await repo.seedIfEmpty();
      final books = await repo.watchBooks().first;
      final target = books.first;

      await repo.saveReadingProgress(
        bookId: target.id,
        chapterIndex: 1,
        sentenceIndex: 1,
        progress: 0.75,
      );
      await repo.saveThemeMode(ThemeMode.light);
      await repo.saveLightPreset(OnasLightPreset.tonalStone);
      await repo.savePlaybackSpeed(1.25);
      await repo.saveActiveBookId(target.id);
      await repo.savePackingConfig(
        const UtterancePackingConfig(maxClauseChars: 180),
      );
      await repo.saveAudioPlayerEngine(AudioPlayerEngine.soloud);

      final updatedBooks = await repo.watchBooks().first;
      final updated = updatedBooks.firstWhere((b) => b.id == target.id);
      expect(updated.currentChapterIndex, 1);
      expect(updated.currentSentenceIndex, 1);
      expect(updated.progress, 0.75);

      final settings = await repo.loadAppSettings();
      expect(settings.themeMode, ThemeMode.light);
      expect(settings.lightPreset, OnasLightPreset.tonalStone);
      expect(settings.playbackSpeed, 1.25);
      expect(settings.activeBookId, target.id);
      expect(settings.packingConfig.maxClauseChars, 180);
      expect(settings.audioPlayerEngine, AudioPlayerEngine.soloud);
    });

    test('persists reader typography settings and loads paragraph metadata', () async {
      await repo.seedIfEmpty();
      final books = await repo.watchBooks().first;
      final sentences = await repo.loadChapterSentences(books.first.chapters.first.id);
      expect(sentences, isNotEmpty);
      expect(sentences.first.paragraphId, isNotNull);
      expect(sentences.first.paragraphKind, isNotEmpty);

      await repo.saveReaderViewMode(ReaderViewMode.focus);
      await repo.saveReaderFontFamily(ReaderFontFamily.sans);
      await repo.saveReaderFontSize(21.0);

      final settings = await repo.loadAppSettings();
      expect(settings.readerViewMode, ReaderViewMode.focus);
      expect(settings.readerFontFamily, ReaderFontFamily.sans);
      expect(settings.readerFontSize, 21.0);
    });
  });
}
