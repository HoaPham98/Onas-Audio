import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/data/audio_cache_manager.dart';
import 'package:onas_app/data/onas_database.dart';
import 'package:onas_app/epub/utterance_packer.dart';
import 'package:onas_app/src/rust/api.dart' as rust_api;
import 'package:path/path.dart' as p;

void main() {
  late OnasDatabase db;
  late Directory tempDir;
  late AudioCacheManager cache;

  setUp(() async {
    db = OnasDatabase.inMemory();
    tempDir = await Directory.systemTemp.createTemp('onas_cache_test_');
    cache = AudioCacheManager(
      db,
      cacheRootProvider: () async => tempDir,
      maxCacheBytes: 250,
      mergeChapterWavFn: ({
        required List<rust_api.MergeSegmentRequest> segments,
        required String outputPath,
        required int defaultSampleRate,
      }) async {
        final file = File(outputPath);
        await file.parent.create(recursive: true);
        await file.writeAsBytes(List<int>.filled(80, 1));
        return rust_api.MergedChapterInfo(
          filePath: outputPath,
          durationMs: BigInt.from(3000),
          sizeBytes: BigInt.from(80),
          segmentOffsets: [
            for (var i = 0; i < segments.length; i++)
              rust_api.ChapterSegmentOffset(
                index: i,
                startMs: BigInt.from(i * 1000),
                endMs: BigInt.from((i + 1) * 1000),
              ),
          ],
        );
      },
    );

    await db.into(db.books).insert(
          BooksCompanion.insert(
            id: 'b1',
            title: 'Book 1',
            author: 'Author',
            coverColor: 0xFF334455,
            sourcePath: const Value('/tmp/b1.epub'),
          ),
        );
    await db.into(db.chapters).insert(
          ChaptersCompanion.insert(
            id: 'c1',
            bookId: 'b1',
            orderIndex: 0,
            title: 'Chapter 1',
          ),
        );
    await db.into(db.paragraphs).insert(
          ParagraphsCompanion.insert(
            id: 'p1',
            chapterId: 'c1',
            orderIndex: 0,
            kind: 'body',
          ),
        );
    for (var i = 0; i < 3; i++) {
      await db.into(db.ttsUtterances).insert(
            TtsUtterancesCompanion.insert(
              id: 'u$i',
              chapterId: 'c1',
              orderIndex: i,
              firstSentenceOrder: i,
              lastSentenceOrder: i,
              configSignature: 'sig1',
              speechText: 'Utterance $i',
              pauseMs: const Value(200),
              isSpeakable: const Value(true),
            ),
          );
    }
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('lookup returns hit only when WAV exists on disk', () async {
    final wavPath = await cache.buildUtteranceWavPath(
      bookId: 'b1',
      chapterId: 'c1',
      utteranceId: 'u0',
      voiceId: 'ngoc_huyen',
      packingSignature: 'sig1',
    );
    await File(wavPath).writeAsBytes(List<int>.filled(64, 7));

    await cache.recordUtteranceCache(
      bookId: 'b1',
      chapterId: 'c1',
      utteranceId: 'u0',
      voiceId: 'ngoc_huyen',
      packingSignature: 'sig1',
      filePath: wavPath,
      durationMs: 1200,
      sizeBytes: 64,
    );

    final hit = await cache.lookupUtteranceCache(
      utteranceId: 'u0',
      voiceId: 'ngoc_huyen',
      packingSignature: 'sig1',
    );
    expect(hit, isNotNull);
    expect(hit!.filePath, wavPath);

    // Different packingSignature misses.
    final missSig = await cache.lookupUtteranceCache(
      utteranceId: 'u0',
      voiceId: 'ngoc_huyen',
      packingSignature: 'sig2',
    );
    expect(missSig, isNull);

    // Missing file on disk invalidates DB entry.
    await File(wavPath).delete();
    final missDeleted = await cache.lookupUtteranceCache(
      utteranceId: 'u0',
      voiceId: 'ngoc_huyen',
      packingSignature: 'sig1',
    );
    expect(missDeleted, isNull);
  });

  test('LRU eviction removes oldest unpinned entries and respects pinned', () async {
    final t0 = DateTime(2026, 1, 1, 10, 0, 0);
    for (var i = 0; i < 3; i++) {
      final path = p.join(tempDir.path, 'u$i.wav');
      await File(path).writeAsBytes(List<int>.filled(100, i));
      await cache.recordUtteranceCache(
        bookId: 'b1',
        chapterId: 'c1',
        utteranceId: 'u$i',
        voiceId: 'ngoc_huyen',
        packingSignature: 'sig1',
        filePath: path,
        durationMs: 1000,
        sizeBytes: 100,
        pinned: i == 0, // u0 is pinned even though oldest!
        accessedAt: t0.add(Duration(minutes: i)),
      );
    }

    // Total was 300 > 250; u0 is pinned so u1 (oldest unpinned) must be evicted.
    expect(await cache.totalCacheBytes(), 200);
    expect(File(p.join(tempDir.path, 'u0.wav')).existsSync(), isTrue);
    expect(File(p.join(tempDir.path, 'u1.wav')).existsSync(), isFalse);
    expect(File(p.join(tempDir.path, 'u2.wav')).existsSync(), isTrue);
  });

  test('assembleChapterArchive merges all utterances, deletes fragments, preserves pin, and avoids double silence', () async {
    final capturedRequests = <rust_api.MergeSegmentRequest>[];
    final testCache = AudioCacheManager(
      db,
      cacheRootProvider: () async => tempDir,
      maxCacheBytes: 1024,
      mergeChapterWavFn: ({
        required List<rust_api.MergeSegmentRequest> segments,
        required String outputPath,
        required int defaultSampleRate,
      }) async {
        capturedRequests
          ..clear()
          ..addAll(segments);
        final file = File(outputPath);
        await file.parent.create(recursive: true);
        await file.writeAsBytes(List<int>.filled(80, 1));
        return rust_api.MergedChapterInfo(
          filePath: outputPath,
          durationMs: BigInt.from(3000),
          sizeBytes: BigInt.from(80),
          segmentOffsets: [
            for (var i = 0; i < segments.length; i++)
              rust_api.ChapterSegmentOffset(
                index: i,
                startMs: BigInt.from(i * 1000),
                endMs: BigInt.from((i + 1) * 1000),
              ),
          ],
        );
      },
    );

    final utterances = <PackedUtterance>[];
    final uttPaths = <String>[];
    for (var i = 0; i < 2; i++) {
      final uttId = 'c1_u_$i';
      final path = await testCache.buildUtteranceWavPath(
        bookId: 'b1',
        chapterId: 'c1',
        utteranceId: uttId,
        voiceId: 'ngoc_huyen',
        packingSignature: 'sig1',
      );
      uttPaths.add(path);
      await File(path).writeAsBytes(List<int>.filled(50, i));
      await testCache.recordUtteranceCache(
        bookId: 'b1',
        chapterId: 'c1',
        utteranceId: uttId,
        voiceId: 'ngoc_huyen',
        packingSignature: 'sig1',
        filePath: path,
        durationMs: 1000,
        sizeBytes: 50,
      );
      utterances.add(
        PackedUtterance(
          orderIndex: i,
          firstSentenceOrder: i,
          lastSentenceOrder: i,
          speechText: 'Utterance $i',
          pauseMs: 200,
          isSpeakable: true,
        ),
      );
    }
    utterances.add(
      const PackedUtterance(
        orderIndex: 2,
        firstSentenceOrder: 1,
        lastSentenceOrder: 1,
        speechText: '',
        pauseMs: 500,
        isSpeakable: false,
      ),
    );

    await testCache.setChapterPinned(
      chapterId: 'c1',
      voiceId: 'ngoc_huyen',
      packingSignature: 'sig1',
      pinned: true,
    );

    final archive = await testCache.assembleChapterArchive(
      bookId: 'b1',
      chapterId: 'c1',
      voiceId: 'ngoc_huyen',
      packingSignature: 'sig1',
      utterances: utterances,
    );
    expect(archive, isNotNull);
    expect(archive!.offsets.length, 3);
    expect(File(archive.row.filePath).existsSync(), isTrue);

    // Speakable segments pass pauseMs = 0 (trailing silence already baked); pause segment passes 500.
    expect(capturedRequests[0].pauseMs, 0);
    expect(capturedRequests[1].pauseMs, 0);
    expect(capturedRequests[2].wavPath, isNull);
    expect(capturedRequests[2].pauseMs, 500);

    // Redundant utterance WAV files and DB rows were cleaned up; archive pin & bytes preserved.
    for (final pth in uttPaths) {
      expect(File(pth).existsSync(), isFalse);
    }
    expect(await db.select(db.utteranceAudioCache).get(), isEmpty);
    expect(await testCache.totalCacheBytes(), 80);
    expect(
      await testCache.isChapterPinned(
        chapterId: 'c1',
        voiceId: 'ngoc_huyen',
        packingSignature: 'sig1',
      ),
      isTrue,
    );

    await testCache.deleteBookCache('b1');
    expect(await testCache.totalCacheBytes(), 0);
    expect(Directory(p.join(tempDir.path, 'b1')).existsSync(), isFalse);
  });

  test(
    'recordUtteranceCache does not evict newly recorded row or protected chapter when over budget',
    () async {
      final p0 = await cache.buildUtteranceWavPath(
        bookId: 'b1',
        chapterId: 'c1',
        utteranceId: 'u0',
        voiceId: 'ngoc_huyen',
        packingSignature: 'sig1',
      );
      await File(p0).writeAsBytes(List<int>.filled(300, 1));
      await cache.recordUtteranceCache(
        bookId: 'b1',
        chapterId: 'c1',
        utteranceId: 'u0',
        voiceId: 'ngoc_huyen',
        packingSignature: 'sig1',
        filePath: p0,
        durationMs: 1000,
        sizeBytes: 300,
        pinned: true,
        accessedAt: DateTime(2026, 1, 1),
      );

      final p1 = await cache.buildUtteranceWavPath(
        bookId: 'b1',
        chapterId: 'c1',
        utteranceId: 'u1',
        voiceId: 'ngoc_huyen',
        packingSignature: 'sig1',
      );
      await File(p1).writeAsBytes(List<int>.filled(100, 2));
      await cache.recordUtteranceCache(
        bookId: 'b1',
        chapterId: 'c1',
        utteranceId: 'u1',
        voiceId: 'ngoc_huyen',
        packingSignature: 'sig1',
        filePath: p1,
        durationMs: 1000,
        sizeBytes: 100,
        pinned: false,
        accessedAt: DateTime(2026, 1, 2),
      );

      final hit1 = await cache.lookupUtteranceCache(
        utteranceId: 'u1',
        voiceId: 'ngoc_huyen',
        packingSignature: 'sig1',
      );
      expect(hit1, isNotNull);
      expect(File(p1).existsSync(), isTrue);

      cache.protectChapterUtterances('c1');
      final p2 = await cache.buildUtteranceWavPath(
        bookId: 'b1',
        chapterId: 'c1',
        utteranceId: 'u2',
        voiceId: 'ngoc_huyen',
        packingSignature: 'sig1',
      );
      await File(p2).writeAsBytes(List<int>.filled(100, 3));
      await cache.recordUtteranceCache(
        bookId: 'b1',
        chapterId: 'c1',
        utteranceId: 'u2',
        voiceId: 'ngoc_huyen',
        packingSignature: 'sig1',
        filePath: p2,
        durationMs: 1000,
        sizeBytes: 100,
        pinned: false,
        accessedAt: DateTime(2026, 1, 3),
      );

      final hit1After = await cache.lookupUtteranceCache(
        utteranceId: 'u1',
        voiceId: 'ngoc_huyen',
        packingSignature: 'sig1',
      );
      final hit2After = await cache.lookupUtteranceCache(
        utteranceId: 'u2',
        voiceId: 'ngoc_huyen',
        packingSignature: 'sig1',
      );
      expect(hit1After, isNotNull);
      expect(hit2After, isNotNull);
      expect(File(p1).existsSync(), isTrue);
      expect(File(p2).existsSync(), isTrue);
    },
  );
}
