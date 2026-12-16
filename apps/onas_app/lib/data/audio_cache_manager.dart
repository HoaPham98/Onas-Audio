import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../epub/utterance_packer.dart';
import '../src/rust/api.dart' as rust_api;
import 'onas_database.dart';

typedef UtteranceCachedEvent = ({
  String chapterId,
  String utteranceId,
  String voiceId,
  String packingSignature,
});

class ChapterSegmentOffsetRecord {
  const ChapterSegmentOffsetRecord({
    required this.index,
    required this.startMs,
    required this.endMs,
  });

  final int index;
  final int startMs;
  final int endMs;

  Map<String, dynamic> toJson() => {
    'index': index,
    'startMs': startMs,
    'endMs': endMs,
  };

  factory ChapterSegmentOffsetRecord.fromJson(Map<String, dynamic> json) {
    return ChapterSegmentOffsetRecord(
      index: (json['index'] as num).toInt(),
      startMs: (json['startMs'] as num).toInt(),
      endMs: (json['endMs'] as num).toInt(),
    );
  }
}

class ChapterArchiveRecord {
  const ChapterArchiveRecord({
    required this.row,
    required this.offsets,
  });

  final ChapterAudioArchive row;
  final List<ChapterSegmentOffsetRecord> offsets;
}

typedef MergeChapterWavFn =
    Future<rust_api.MergedChapterInfo> Function({
      required List<rust_api.MergeSegmentRequest> segments,
      required String outputPath,
      required int defaultSampleRate,
    });

/// Manages per-utterance WAV cache, per-chapter WAV assembly, pinning,
/// book-delete disk cleanup, and 500 MB LRU eviction.
class AudioCacheManager {
  AudioCacheManager(
    this._db, {
    Future<Directory> Function()? cacheRootProvider,
    this.maxCacheBytes = 500 * 1024 * 1024,
    MergeChapterWavFn? mergeChapterWavFn,
  }) : _cacheRootProvider = cacheRootProvider ?? _defaultCacheRoot,
       _mergeChapterWav = mergeChapterWavFn ?? rust_api.mergeChapterWav;

  final OnasDatabase _db;
  final Future<Directory> Function() _cacheRootProvider;
  final int maxCacheBytes;
  final MergeChapterWavFn _mergeChapterWav;

  final Map<String, int> _protectedChapterRefCounts = <String, int>{};
  final Map<String, Set<({String voiceId, String packingSignature})>>
  _deferredCleanupTargets =
      <String, Set<({String voiceId, String packingSignature})>>{};
  final StreamController<UtteranceCachedEvent> _utteranceCachedController =
      StreamController<UtteranceCachedEvent>.broadcast();

  Stream<UtteranceCachedEvent> get onUtteranceCached =>
      _utteranceCachedController.stream;

  void protectChapterUtterances(String chapterId) {
    _protectedChapterRefCounts[chapterId] =
        (_protectedChapterRefCounts[chapterId] ?? 0) + 1;
  }

  Future<void> releaseChapterUtterances({
    required String chapterId,
    required String voiceId,
    required String packingSignature,
  }) async {
    final current = _protectedChapterRefCounts[chapterId] ?? 0;
    if (current <= 1) {
      _protectedChapterRefCounts.remove(chapterId);
      final targets = _deferredCleanupTargets.remove(chapterId);
      if (targets == null || targets.isEmpty) return;
      try {
        for (final target in targets) {
          final archive = await lookupChapterArchive(
            chapterId: chapterId,
            voiceId: target.voiceId,
            packingSignature: target.packingSignature,
          );
          if (archive != null) {
            await _cleanupUtteranceFragments(
              chapterId: chapterId,
              voiceId: target.voiceId,
              packingSignature: target.packingSignature,
            );
          }
        }
      } catch (_) {}
    } else {
      _protectedChapterRefCounts[chapterId] = current - 1;
    }
  }

  static Future<Directory> _defaultCacheRoot() async {
    final supportDir = await getApplicationSupportDirectory();
    return Directory(p.join(supportDir.path, 'audio_cache'));
  }

  String _safeTag(String raw) =>
      raw.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

  Future<String> buildUtteranceWavPath({
    required String bookId,
    required String chapterId,
    required String utteranceId,
    required String voiceId,
    required String packingSignature,
  }) async {
    final root = await _cacheRootProvider();
    final dir = Directory(
      p.join(root.path, _safeTag(bookId), _safeTag(chapterId)),
    );
    await dir.create(recursive: true);
    final sigTag = _safeTag(packingSignature);
    final fileName =
        '${_safeTag(voiceId)}_${sigTag}_${_safeTag(utteranceId)}.wav';
    return p.join(dir.path, fileName);
  }

  Future<String> buildChapterWavPath({
    required String bookId,
    required String chapterId,
    required String voiceId,
    required String packingSignature,
  }) async {
    final root = await _cacheRootProvider();
    final dir = Directory(
      p.join(root.path, _safeTag(bookId), _safeTag(chapterId)),
    );
    await dir.create(recursive: true);
    final sigTag = _safeTag(packingSignature);
    final fileName = 'chapter_${_safeTag(voiceId)}_$sigTag.wav';
    return p.join(dir.path, fileName);
  }

  Future<String> buildSilenceWavPath(
    int durationMs, {
    int sampleRate = 48000,
  }) async {
    final root = await _cacheRootProvider();
    await root.create(recursive: true);
    final fileName = sampleRate == 48000
        ? 'silence_${durationMs}ms.wav'
        : 'silence_${durationMs}ms_${sampleRate}hz.wav';
    return p.join(root.path, fileName);
  }

  Future<UtteranceAudioCacheData?> lookupUtteranceCache({
    required String utteranceId,
    required String voiceId,
    required String packingSignature,
  }) async {
    final query = _db.select(_db.utteranceAudioCache)
      ..where(
        (t) =>
            t.utteranceId.equals(utteranceId) &
            t.voiceId.equals(voiceId) &
            t.packingSignature.equals(packingSignature),
      );
    final row = await query.getSingleOrNull();
    if (row == null) return null;

    if (!File(row.filePath).existsSync()) {
      await (_db.delete(
        _db.utteranceAudioCache,
      )..where((t) => t.id.equals(row.id))).go();
      return null;
    }

    final now = DateTime.now();
    await (_db.update(_db.utteranceAudioCache)
          ..where((t) => t.id.equals(row.id)))
        .write(UtteranceAudioCacheCompanion(lastAccessedAt: Value(now)));
    return row;
  }

  Future<Map<String, UtteranceAudioCacheData>> lookupChapterUtteranceCaches({
    required String chapterId,
    required String voiceId,
    required String packingSignature,
  }) async {
    final rows =
        await (_db.select(_db.utteranceAudioCache)..where(
              (t) =>
                  t.chapterId.equals(chapterId) &
                  t.voiceId.equals(voiceId) &
                  t.packingSignature.equals(packingSignature),
            ))
            .get();
    final result = <String, UtteranceAudioCacheData>{};
    for (final row in rows) {
      if (!File(row.filePath).existsSync()) {
        await (_db.delete(
          _db.utteranceAudioCache,
        )..where((t) => t.id.equals(row.id))).go();
        continue;
      }
      result[row.utteranceId] = row;
    }
    return result;
  }

  Future<ChapterArchiveRecord?> lookupChapterArchive({
    required String chapterId,
    required String voiceId,
    required String packingSignature,
  }) async {
    final query = _db.select(_db.chapterAudioArchives)
      ..where(
        (t) =>
            t.chapterId.equals(chapterId) &
            t.voiceId.equals(voiceId) &
            t.packingSignature.equals(packingSignature),
      );
    final row = await query.getSingleOrNull();
    if (row == null) return null;

    if (!File(row.filePath).existsSync()) {
      await (_db.delete(
        _db.chapterAudioArchives,
      )..where((t) => t.id.equals(row.id))).go();
      return null;
    }

    final now = DateTime.now();
    await (_db.update(_db.chapterAudioArchives)
          ..where((t) => t.id.equals(row.id)))
        .write(ChapterAudioArchivesCompanion(lastAccessedAt: Value(now)));

    final decoded = jsonDecode(row.segmentOffsetsJson) as List<dynamic>;
    final offsets = decoded
        .map(
          (e) =>
              ChapterSegmentOffsetRecord.fromJson(e as Map<String, dynamic>),
        )
        .toList(growable: false);
    return ChapterArchiveRecord(row: row, offsets: offsets);
  }

  Future<void> recordUtteranceCache({
    required String bookId,
    required String chapterId,
    required String utteranceId,
    required String voiceId,
    required String packingSignature,
    required String filePath,
    required int durationMs,
    required int sizeBytes,
    bool pinned = false,
    DateTime? accessedAt,
  }) async {
    final id = '$utteranceId::$voiceId::$packingSignature';
    final now = accessedAt ?? DateTime.now();
    await _db
        .into(_db.utteranceAudioCache)
        .insertOnConflictUpdate(
          UtteranceAudioCacheCompanion.insert(
            id: id,
            bookId: bookId,
            chapterId: chapterId,
            utteranceId: utteranceId,
            voiceId: voiceId,
            packingSignature: packingSignature,
            filePath: filePath,
            durationMs: durationMs,
            sizeBytes: sizeBytes,
            pinned: Value(pinned),
            lastAccessedAt: Value(now),
            createdAt: Value(now),
          ),
        );
    await enforceLruBudget(excludeUtteranceRowId: id);
    if (!_utteranceCachedController.isClosed) {
      _utteranceCachedController.add((
        chapterId: chapterId,
        utteranceId: utteranceId,
        voiceId: voiceId,
        packingSignature: packingSignature,
      ));
    }
  }

  Future<ChapterArchiveRecord?> assembleChapterArchive({
    required String bookId,
    required String chapterId,
    required String voiceId,
    required String packingSignature,
    required List<PackedUtterance> utterances,
    int defaultSampleRate = 48000,
    bool pinned = false,
  }) async {
    if (utterances.isEmpty) return null;

    final wasPinned =
        pinned ||
        await isChapterPinned(
          chapterId: chapterId,
          voiceId: voiceId,
          packingSignature: packingSignature,
        );

    final cachedRows = await (_db.select(_db.utteranceAudioCache)
          ..where(
            (t) =>
                t.chapterId.equals(chapterId) &
                t.voiceId.equals(voiceId) &
                t.packingSignature.equals(packingSignature),
          ))
        .get();
    final byUtterance = {for (final r in cachedRows) r.utteranceId: r};

    final requests = <rust_api.MergeSegmentRequest>[];
    for (final utt in utterances) {
      if (utt.isSpeakable) {
        final uttId = '${chapterId}_u_${utt.orderIndex}';
        final cached = byUtterance[uttId];
        if (cached == null || !File(cached.filePath).existsSync()) {
          return null;
        }
        // Trailing silence is already baked into cached utterance WAVs, so pass
        // pauseMs = 0 to prevent double silence during chapter assembly.
        requests.add(
          rust_api.MergeSegmentRequest(
            wavPath: cached.filePath,
            pauseMs: 0,
          ),
        );
      } else {
        requests.add(
          rust_api.MergeSegmentRequest(
            wavPath: null,
            pauseMs: utt.pauseMs,
          ),
        );
      }
    }

    final outPath = await buildChapterWavPath(
      bookId: bookId,
      chapterId: chapterId,
      voiceId: voiceId,
      packingSignature: packingSignature,
    );
    final merged = await _mergeChapterWav(
      segments: requests,
      outputPath: outPath,
      defaultSampleRate: defaultSampleRate,
    );

    final offsets = merged.segmentOffsets
        .map(
          (o) => ChapterSegmentOffsetRecord(
            index: o.index,
            startMs: o.startMs.toInt(),
            endMs: o.endMs.toInt(),
          ),
        )
        .toList(growable: false);

    final id = '$chapterId::$voiceId::$packingSignature';
    final now = DateTime.now();
    final isProtected = (_protectedChapterRefCounts[chapterId] ?? 0) > 0;
    await _db.transaction(() async {
      await _db
          .into(_db.chapterAudioArchives)
          .insertOnConflictUpdate(
            ChapterAudioArchivesCompanion.insert(
              id: id,
              bookId: bookId,
              chapterId: chapterId,
              voiceId: voiceId,
              packingSignature: packingSignature,
              filePath: merged.filePath,
              durationMs: merged.durationMs.toInt(),
              sizeBytes: merged.sizeBytes.toInt(),
              segmentOffsetsJson: jsonEncode(
                offsets.map((o) => o.toJson()).toList(growable: false),
              ),
              pinned: Value(wasPinned),
              lastAccessedAt: Value(now),
              createdAt: Value(now),
            ),
          );
      if (!isProtected) {
        await (_db.delete(_db.utteranceAudioCache)
              ..where(
                (t) =>
                    t.chapterId.equals(chapterId) &
                    t.voiceId.equals(voiceId) &
                    t.packingSignature.equals(packingSignature),
              ))
            .go();
      }
    });

    if (isProtected) {
      _deferredCleanupTargets
          .putIfAbsent(
            chapterId,
            () => <({String voiceId, String packingSignature})>{},
          )
          .add((voiceId: voiceId, packingSignature: packingSignature));
    } else {
      for (final row in cachedRows) {
        await _deleteFileQuietly(row.filePath);
      }
    }

    await enforceLruBudget();
    return lookupChapterArchive(
      chapterId: chapterId,
      voiceId: voiceId,
      packingSignature: packingSignature,
    );
  }

  Future<void> _cleanupUtteranceFragments({
    required String chapterId,
    required String voiceId,
    required String packingSignature,
  }) async {
    final rows =
        await (_db.select(_db.utteranceAudioCache)..where(
              (t) =>
                  t.chapterId.equals(chapterId) &
                  t.voiceId.equals(voiceId) &
                  t.packingSignature.equals(packingSignature),
            ))
            .get();
    if (rows.isEmpty) return;
    await (_db.delete(_db.utteranceAudioCache)..where(
          (t) =>
              t.chapterId.equals(chapterId) &
              t.voiceId.equals(voiceId) &
              t.packingSignature.equals(packingSignature),
        ))
        .go();
    for (final row in rows) {
      await _deleteFileQuietly(row.filePath);
    }
  }

  Future<void> setChapterPinned({
    required String chapterId,
    required String voiceId,
    required String packingSignature,
    required bool pinned,
  }) async {
    await (_db.update(_db.utteranceAudioCache)
          ..where(
            (t) =>
                t.chapterId.equals(chapterId) &
                t.voiceId.equals(voiceId) &
                t.packingSignature.equals(packingSignature),
          ))
        .write(UtteranceAudioCacheCompanion(pinned: Value(pinned)));
    await (_db.update(_db.chapterAudioArchives)
          ..where(
            (t) =>
                t.chapterId.equals(chapterId) &
                t.voiceId.equals(voiceId) &
                t.packingSignature.equals(packingSignature),
          ))
        .write(ChapterAudioArchivesCompanion(pinned: Value(pinned)));
  }

  Future<bool> isChapterPinned({
    required String chapterId,
    required String voiceId,
    required String packingSignature,
  }) async {
    final archive = await (_db.select(_db.chapterAudioArchives)
          ..where(
            (t) =>
                t.chapterId.equals(chapterId) &
                t.voiceId.equals(voiceId) &
                t.packingSignature.equals(packingSignature),
          ))
        .getSingleOrNull();
    if (archive != null) return archive.pinned;

    final utts = await (_db.select(_db.utteranceAudioCache)
          ..where(
            (t) =>
                t.chapterId.equals(chapterId) &
                t.voiceId.equals(voiceId) &
                t.packingSignature.equals(packingSignature) &
                t.pinned.equals(true),
          )
          ..limit(1))
        .get();
    return utts.isNotEmpty;
  }

  Future<int> totalCacheBytes() async {
    final uttRows = await _db.select(_db.utteranceAudioCache).get();
    final chapRows = await _db.select(_db.chapterAudioArchives).get();
    var total = 0;
    for (final r in uttRows) {
      total += r.sizeBytes;
    }
    for (final r in chapRows) {
      total += r.sizeBytes;
    }
    return total;
  }

  Future<void> enforceLruBudget({String? excludeUtteranceRowId}) async {
    var total = await totalCacheBytes();
    if (total <= maxCacheBytes) return;

    final protectedChapters = _protectedChapterRefCounts.keys.toList(
      growable: false,
    );

    while (total > maxCacheBytes) {
      final uttQuery = _db.select(_db.utteranceAudioCache)
        ..where((t) {
          Expression<bool> cond = t.pinned.equals(false);
          if (excludeUtteranceRowId != null) {
            cond = cond & t.id.equals(excludeUtteranceRowId).not();
          }
          if (protectedChapters.isNotEmpty) {
            cond = cond & t.chapterId.isNotIn(protectedChapters);
          }
          return cond;
        })
        ..orderBy([(t) => OrderingTerm.asc(t.lastAccessedAt)])
        ..limit(1);
      final oldestUtt = await uttQuery.getSingleOrNull();

      final chapQuery = _db.select(_db.chapterAudioArchives)
        ..where((t) {
          Expression<bool> cond = t.pinned.equals(false);
          if (protectedChapters.isNotEmpty) {
            cond = cond & t.chapterId.isNotIn(protectedChapters);
          }
          return cond;
        })
        ..orderBy([(t) => OrderingTerm.asc(t.lastAccessedAt)])
        ..limit(1);
      final oldestChap = await chapQuery.getSingleOrNull();

      if (oldestUtt == null && oldestChap == null) break;

      final evictUtt = oldestUtt != null &&
          (oldestChap == null ||
              !oldestUtt.lastAccessedAt.isAfter(oldestChap.lastAccessedAt));

      if (evictUtt) {
        await _deleteFileQuietly(oldestUtt.filePath);
        await (_db.delete(
          _db.utteranceAudioCache,
        )..where((t) => t.id.equals(oldestUtt.id))).go();
        total -= oldestUtt.sizeBytes;
      } else if (oldestChap != null) {
        await _deleteFileQuietly(oldestChap.filePath);
        await (_db.delete(
          _db.chapterAudioArchives,
        )..where((t) => t.id.equals(oldestChap.id))).go();
        total -= oldestChap.sizeBytes;
      }
    }
  }

  Future<void> deleteBookCache(String bookId) async {
    final utts = await (_db.select(
      _db.utteranceAudioCache,
    )..where((t) => t.bookId.equals(bookId))).get();
    for (final u in utts) {
      await _deleteFileQuietly(u.filePath);
    }

    final chaps = await (_db.select(
      _db.chapterAudioArchives,
    )..where((t) => t.bookId.equals(bookId))).get();
    for (final c in chaps) {
      await _deleteFileQuietly(c.filePath);
    }

    await (_db.delete(
      _db.utteranceAudioCache,
    )..where((t) => t.bookId.equals(bookId))).go();
    await (_db.delete(
      _db.chapterAudioArchives,
    )..where((t) => t.bookId.equals(bookId))).go();

    final root = await _cacheRootProvider();
    final bookDir = Directory(p.join(root.path, _safeTag(bookId)));
    if (bookDir.existsSync()) {
      await bookDir.delete(recursive: true);
    }
  }

  Future<void> _deleteFileQuietly(String path) async {
    try {
      final f = File(path);
      if (f.existsSync()) {
        await f.delete();
      }
    } catch (_) {}
  }
}
