import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/data/audio_cache_manager.dart';
import 'package:onas_app/data/audiobook_repository.dart';
import 'package:onas_app/data/onas_database.dart';
import 'package:onas_app/epub/epub_isolate_parser.dart';
import 'package:onas_app/epub/utterance_packer.dart';
import 'package:onas_app/models/bgm_track.dart';
import 'package:onas_app/services/device_compute_specs.dart';
import 'package:onas_app/services/engine_telemetry_tracker.dart';
import 'package:onas_app/services/speech_service.dart';
import 'package:onas_app/src/rust/api.dart' as rust_api;
import 'package:onas_app/theme/onas_theme.dart';

ParsedEpub _parsedBook({
  String title = 'Sách Kiểm Thử',
  String author = 'Tác Giả A',
}) {
  return ParsedEpub(
    title: title,
    author: author,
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
          ParsedSentence(
            orderIndex: 1,
            paragraphOrder: 0,
            displayText: 'Câu thứ hai của chương.',
            durationSeconds: 4,
          ),
        ],
        utterances: [
          PackedUtterance(
            orderIndex: 0,
            firstSentenceOrder: 0,
            lastSentenceOrder: 1,
            speechText: 'Câu thử nghiệm dài hơn năm âm tiết. Câu thứ hai của chương.',
            pauseMs: 0,
            isSpeakable: true,
          ),
        ],
        totalDurationSeconds: 9,
      ),
    ],
  );
}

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
    test(
      'fresh database exposes zero books and inserts no sample rows',
      () async {
        expect(await repo.watchBooks().first, isEmpty);
        expect(await db.select(db.books).get(), isEmpty);
        expect(await db.select(db.chapters).get(), isEmpty);
        expect(await db.select(db.paragraphs).get(), isEmpty);
        expect(await db.select(db.sentences).get(), isEmpty);
        expect(await db.select(db.ttsUtterances).get(), isEmpty);
      },
    );

    test(
      'starts empty and loads imported chapter sentences lazily',
      () async {
        expect(await repo.watchBooks().first, isEmpty);

        final imported = await repo.importParsedEpub(_parsedBook());
        final books = await repo.watchBooks().first;
        expect(books.length, 1);
        expect(books.first.id, imported.id);
        expect(books.first.chapters.first.sentences, isEmpty);

        final sentences = await repo.loadChapterSentences(
          books.first.chapters.first.id,
        );
        expect(sentences, isNotEmpty);
      },
    );

    test(
      'importParsedEpub persists and deleteBook cascades all child rows',
      () async {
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
      },
    );

    test(
      'loadOrRepackUtterances re-packs chapter when packing config changes',
      () async {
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
      },
    );

    test('persists reading progress and app settings', () async {
      final target = await repo.importParsedEpub(
        _parsedBook(title: 'Sách Tiến Độ'),
      );

      await repo.saveReadingProgress(
        bookId: target.id,
        chapterIndex: 1,
        sentenceIndex: 1,
        progress: 0.75,
      );
      await repo.saveThemeMode(ThemeMode.light);
      await repo.savePlaybackSpeed(1.25);
      await repo.saveActiveBookId(target.id);
      await repo.savePackingConfig(
        const UtterancePackingConfig(maxClauseChars: 180),
      );
      await repo.saveBgmEnabled(true);
      await repo.saveBgmTrackId('rain');
      await repo.saveBgmVolume(1.5);
      await repo.saveBgmLibrary(const <BgmTrack>[
        BgmTrack(
          id: 'rain',
          title: 'Mưa đêm',
          filePath: '/app/bgm/rain.ogg',
          subtitle: 'OGG',
        ),
      ]);

      final updatedBooks = await repo.watchBooks().first;
      final updated = updatedBooks.firstWhere((b) => b.id == target.id);
      expect(updated.currentChapterIndex, 1);
      expect(updated.currentSentenceIndex, 1);
      expect(updated.progress, 0.75);

      final settings = await repo.loadAppSettings();
      expect(settings.themeMode, ThemeMode.light);
      expect(settings.playbackSpeed, 1.25);
      expect(settings.activeBookId, target.id);
      expect(settings.packingConfig.maxClauseChars, 180);
      expect(settings.bgmEnabled, isTrue);
      expect(settings.bgmTrackId, 'rain');
      expect(settings.bgmVolume, 1.0);
      expect(settings.bgmLibrary, hasLength(1));
      expect(settings.bgmLibrary.first.filePath, '/app/bgm/rain.ogg');
    });

    test(
      'persists reader typography settings and loads paragraph metadata',
      () async {
        final imported = await repo.importParsedEpub(
          _parsedBook(title: 'Sách Chữ'),
        );
        final sentences = await repo.loadChapterSentences(
          imported.chapters.first.id,
        );
        expect(sentences, isNotEmpty);
        expect(sentences.first.paragraphId, isNotNull);
        expect(sentences.first.paragraphKind, isNotEmpty);

        await repo.saveReaderViewMode(ReaderViewMode.focus);
        for (final family in ReaderFontFamily.values) {
          await repo.saveReaderFontFamily(family);
          final settings = await repo.loadAppSettings();
          expect(settings.readerFontFamily, family);
        }
        await repo.saveReaderFontSize(21.0);

        final settings = await repo.loadAppSettings();
        expect(settings.readerViewMode, ReaderViewMode.focus);
        expect(settings.readerFontFamily, ReaderFontFamily.newsreader);
        expect(settings.readerFontSize, 21.0);
      },
    );

    test(
      'loadAppSettings migrates legacy sans/serif font values cleanly',
      () async {
        Future<void> putRaw(String key, String value) async {
          await db
              .into(db.appSettings)
              .insertOnConflictUpdate(
                AppSettingsCompanion.insert(key: key, value: value),
              );
        }

        final defaults = await repo.loadAppSettings();
        expect(defaults.readerFontFamily, ReaderFontFamily.beVietnamPro);

        await putRaw('readerFontFamily', 'sans');
        expect(
          (await repo.loadAppSettings()).readerFontFamily,
          ReaderFontFamily.beVietnamPro,
        );

        await putRaw('readerFontFamily', 'serif');
        expect(
          (await repo.loadAppSettings()).readerFontFamily,
          ReaderFontFamily.newsreader,
        );

        await putRaw('readerFontFamily', 'outfitDmSans');
        expect(
          (await repo.loadAppSettings()).readerFontFamily,
          ReaderFontFamily.outfitDmSans,
        );

        // Legacy lightPreset entries are safely ignored without error.
        await putRaw('lightPreset', 'ivoryOnSand');
        expect((await repo.loadAppSettings()).themeMode, ThemeMode.system);
      },
    );

    test('persists synthesis policy and telemetry totals', () async {
      await repo.saveSynthesisPolicy(PlaybackSynthesisPolicy.alwaysPrerender);
      await repo.saveTelemetryTotals(4500, 3000, 3, 420.5);

      final settings = await repo.loadAppSettings();
      expect(settings.synthesisPolicy, PlaybackSynthesisPolicy.alwaysPrerender);
      expect(settings.telemetryTotalSynthMs, 4500);
      expect(settings.telemetryTotalAudioMs, 3000);
      expect(settings.telemetrySampleCount, 3);
      expect(settings.telemetryLastTtfaMs, 420.5);
    });

    test('persists router telemetry toggle with off default and round-trip', () async {
      final defaults = await repo.loadAppSettings();
      expect(defaults.routerTelemetryEnabled, isFalse);

      await repo.saveRouterTelemetryEnabled(true);
      expect((await repo.loadAppSettings()).routerTelemetryEnabled, isTrue);

      await repo.saveRouterTelemetryEnabled(false);
      expect((await repo.loadAppSettings()).routerTelemetryEnabled, isFalse);
    });

    test('computes DeviceComputeSpecs recommendations and persists backend/threads with clamping', () async {
      const specs2 = DeviceComputeSpecs(
        logicalCores: 2,
        isApplePlatform: false,
      );
      const specs4 = DeviceComputeSpecs(
        logicalCores: 4,
        isApplePlatform: false,
      );
      const specs8 = DeviceComputeSpecs(
        logicalCores: 8,
        isApplePlatform: false,
      );
      const specs16 = DeviceComputeSpecs(
        logicalCores: 16,
        isApplePlatform: false,
      );
      const specs24 = DeviceComputeSpecs(
        logicalCores: 24,
        isApplePlatform: true,
      );

      expect(specs2.recommendedThreads, 2);
      expect(specs4.recommendedThreads, 2);
      expect(specs8.recommendedThreads, 4);
      expect(specs16.recommendedThreads, 8);
      expect(specs24.recommendedThreads, 8);
      expect(specs16.platformGpuLabel, 'Vulkan (GPU)');
      expect(specs24.platformGpuLabel, 'Metal (GPU)');

      // Defaults when not yet persisted: CPU backend + specs.recommendedThreads
      final initial = await repo.loadAppSettings(deviceSpecs: specs16);
      expect(initial.ttsComputeBackend, ComputeBackendPreference.cpu);
      expect(initial.ttsThreads, 8);

      // Persist GPU backend and 12 threads, then clamp on smaller device
      await repo.saveTtsComputeBackend(ComputeBackendPreference.gpu);
      await repo.saveTtsThreads(12);

      final loaded16 = await repo.loadAppSettings(deviceSpecs: specs16);
      expect(loaded16.ttsComputeBackend, ComputeBackendPreference.gpu);
      expect(loaded16.ttsThreads, 12);

      final clamped8 = await repo.loadAppSettings(deviceSpecs: specs8);
      expect(clamped8.ttsThreads, 8);
    });
  });

  group('EngineTelemetryTracker', () {
    test('computes cumulative avgRtf and adaptive thresholds', () {
      final tracker = EngineTelemetryTracker();
      expect(tracker.avgRtf, isNull);
      expect(tracker.effectiveLookaheadCount, 2);
      expect(tracker.shouldPrerenderChapter, isFalse);

      // Fast device (< 0.85) -> N=2, stream
      tracker.recordSynthesis(synthMs: 500, audioMs: 1000, ttfaMs: 180);
      expect(tracker.avgRtf, closeTo(0.5, 0.001));
      expect(tracker.effectiveLookaheadCount, 2);
      expect(tracker.shouldPrerenderChapter, isFalse);
      expect(tracker.lastTtfaMs, 180);

      // Borderline device (0.85 <= avgRtf < 1.30) -> N=4, stream
      tracker.recordSynthesis(synthMs: 1500, audioMs: 1000);
      // totalSynth=2000, totalAudio=2000 -> avgRtf=1.0
      expect(tracker.avgRtf, closeTo(1.0, 0.001));
      expect(tracker.effectiveLookaheadCount, 4);
      expect(tracker.shouldPrerenderChapter, isFalse);

      // Slow device (>= 1.30) -> pre-render chapter
      tracker.recordSynthesis(synthMs: 2500, audioMs: 1000);
      // totalSynth=4500, totalAudio=3000 -> avgRtf=1.5
      expect(tracker.avgRtf, closeTo(1.5, 0.001));
      expect(tracker.shouldPrerenderChapter, isTrue);

      // Manual override alwaysStream bypasses pre-render
      tracker.setPolicy(PlaybackSynthesisPolicy.alwaysStream);
      expect(tracker.shouldPrerenderChapter, isFalse);

      // Reset clears cumulative totals
      tracker.reset();
      expect(tracker.avgRtf, isNull);
      expect(tracker.sampleCount, 0);
      expect(tracker.lastTtfaMs, isNull);
    });

    test('resolves PrefetchBudget across normal local, alwaysStream, and deep-buffer RTF', () {
      final tracker = EngineTelemetryTracker();
      expect(tracker.effectivePrefetchBudget(), PrefetchBudget.localNormal);

      // Push local weighted avgRtf into deep-buffer [0.85, 1.30)
      tracker.recordSynthesis(synthMs: 1000, audioMs: 1000);
      expect(tracker.effectivePrefetchBudget(), PrefetchBudget.localDeepBuffer);

      // alwaysStream overrides deep-buffer back to localNormal
      tracker.setPolicy(PlaybackSynthesisPolicy.alwaysStream);
      expect(tracker.effectivePrefetchBudget(), PrefetchBudget.localNormal);
    });
  });

  group('AudioCacheManager protection & batch lookup', () {
    test('supports batch lookup, LRU pin protection, onUtteranceCached stream, and deferred fragment cleanup', () async {
      final cacheRoot = await Directory.systemTemp.createTemp(
        'onas_cache_protect_',
      );
      try {
        await db
            .into(db.books)
            .insert(
              BooksCompanion.insert(
                id: 'b_cache',
                title: 'Book Cache',
                author: 'Author',
                coverColor: 0xFF112233,
              ),
            );
        await db
            .into(db.chapters)
            .insert(
              ChaptersCompanion.insert(
                id: 'c_cache',
                bookId: 'b_cache',
                orderIndex: 0,
                title: 'Ch Cache',
              ),
            );

        final cache = AudioCacheManager(
          db,
          cacheRootProvider: () async => cacheRoot,
          maxCacheBytes: 150,
          mergeChapterWavFn:
              ({
                required segments,
                required outputPath,
                required defaultSampleRate,
              }) async {
                await File(outputPath).parent.create(recursive: true);
                await File(outputPath).writeAsBytes(List<int>.filled(60, 9));
                return rust_api.MergedChapterInfo(
                  filePath: outputPath,
                  durationMs: BigInt.from(2000),
                  sizeBytes: BigInt.from(60),
                  segmentOffsets: [
                    rust_api.ChapterSegmentOffset(
                      index: 0,
                      startMs: BigInt.zero,
                      endMs: BigInt.from(1000),
                    ),
                    rust_api.ChapterSegmentOffset(
                      index: 1,
                      startMs: BigInt.from(1000),
                      endMs: BigInt.from(2000),
                    ),
                  ],
                );
              },
        );

        final events = <UtteranceCachedEvent>[];
        final sub = cache.onUtteranceCached.listen(events.add);

        // Old unpinned entry (100 bytes) that should be evicted when budget tightens.
        final oldPath = await cache.buildUtteranceWavPath(
          bookId: 'b_cache',
          chapterId: 'c_cache',
          utteranceId: 'old_u',
          voiceId: 'v1',
          packingSignature: 'sig',
        );
        await File(oldPath).writeAsBytes(List<int>.filled(100, 1));
        await cache.recordUtteranceCache(
          bookId: 'b_cache',
          chapterId: 'c_cache',
          utteranceId: 'old_u',
          voiceId: 'v1',
          packingSignature: 'sig',
          filePath: oldPath,
          durationMs: 500,
          sizeBytes: 100,
          pinned: false,
          accessedAt: DateTime(2025, 1, 1),
        );

        // Pinned pre-render fragments (2 x 60 bytes = 120 bytes > 150 total with old_u).
        final u0Path = await cache.buildUtteranceWavPath(
          bookId: 'b_cache',
          chapterId: 'c_cache',
          utteranceId: 'c_cache_u_0',
          voiceId: 'v1',
          packingSignature: 'sig',
        );
        await File(u0Path).writeAsBytes(List<int>.filled(60, 2));
        await cache.recordUtteranceCache(
          bookId: 'b_cache',
          chapterId: 'c_cache',
          utteranceId: 'c_cache_u_0',
          voiceId: 'v1',
          packingSignature: 'sig',
          filePath: u0Path,
          durationMs: 1000,
          sizeBytes: 60,
          pinned: true,
        );

        final u1Path = await cache.buildUtteranceWavPath(
          bookId: 'b_cache',
          chapterId: 'c_cache',
          utteranceId: 'c_cache_u_1',
          voiceId: 'v1',
          packingSignature: 'sig',
        );
        await File(u1Path).writeAsBytes(List<int>.filled(60, 3));
        await cache.recordUtteranceCache(
          bookId: 'b_cache',
          chapterId: 'c_cache',
          utteranceId: 'c_cache_u_1',
          voiceId: 'v1',
          packingSignature: 'sig',
          filePath: u1Path,
          durationMs: 1000,
          sizeBytes: 60,
          pinned: true,
        );

        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(events.length, 3);
        expect(events.last.utteranceId, 'c_cache_u_1');

        // Batch lookup sees pinned fragments intact while old unpinned entry was evicted.
        final batch = await cache.lookupChapterUtteranceCaches(
          chapterId: 'c_cache',
          voiceId: 'v1',
          packingSignature: 'sig',
        );
        expect(batch.containsKey('old_u'), isFalse);
        expect(batch.keys, containsAll(['c_cache_u_0', 'c_cache_u_1']));

        // Protect chapter while Path B is playing, then assemble archive.
        cache.protectChapterUtterances('c_cache');
        final assembled = await cache.assembleChapterArchive(
          bookId: 'b_cache',
          chapterId: 'c_cache',
          voiceId: 'v1',
          packingSignature: 'sig',
          pinned: true,
          utterances: const [
            PackedUtterance(
              orderIndex: 0,
              firstSentenceOrder: 0,
              lastSentenceOrder: 0,
              speechText: 'One.',
              pauseMs: 0,
              isSpeakable: true,
            ),
            PackedUtterance(
              orderIndex: 1,
              firstSentenceOrder: 1,
              lastSentenceOrder: 1,
              speechText: 'Two.',
              pauseMs: 0,
              isSpeakable: true,
            ),
          ],
        );
        expect(assembled, isNotNull);
        expect(File(u0Path).existsSync(), isTrue);
        expect(File(u1Path).existsSync(), isTrue);

        // Releasing chapter cleans up redundant fragments while keeping archive.
        await cache.releaseChapterUtterances(
          chapterId: 'c_cache',
          voiceId: 'v1',
          packingSignature: 'sig',
        );
        expect(File(u0Path).existsSync(), isFalse);
        expect(File(u1Path).existsSync(), isFalse);
        expect(File(assembled!.row.filePath).existsSync(), isTrue);

        await sub.cancel();
      } finally {
        if (cacheRoot.existsSync()) {
          await cacheRoot.delete(recursive: true);
        }
      }
    });
  });
}
