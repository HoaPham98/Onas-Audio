import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart' show Color, ThemeMode;

import '../epub/epub_isolate_parser.dart';
import '../epub/utterance_packer.dart';
import '../models/audiobook_models.dart';
import '../services/audio_player_backend.dart';
import '../services/device_compute_specs.dart';
import '../services/engine_telemetry_tracker.dart';
import '../services/openai_remote_tts_client.dart';
import '../src/rust/engine.dart'
    show ComputeBackendPreference, LocalTtsEngineKind;
import '../theme/onas_theme.dart';
import '../utils/vietnamese_nfc.dart';
import 'onas_database.dart' hide Chapter, Sentence;

/// Persisted user preferences restored on app launch.
class PersistedAppSettings {
  const PersistedAppSettings({
    this.themeMode = ThemeMode.system,
    this.lightPreset = OnasLightPreset.ivoryOnSand,
    this.playbackSpeed = 1.0,
    this.selectedVoice,
    this.activeBookId,
    this.packingConfig = const UtterancePackingConfig(),
    this.audioPlayerEngine = AudioPlayerEngine.soloud,
    this.readerViewMode = ReaderViewMode.bookPage,
    this.readerFontFamily = ReaderFontFamily.serif,
    this.readerFontSize = 18.0,
    this.synthesisPolicy = PlaybackSynthesisPolicy.auto,
    this.telemetryTotalSynthMs = 0,
    this.telemetryTotalAudioMs = 0,
    this.telemetrySampleCount = 0,
    this.telemetryLastTtfaMs,
    this.ttsComputeBackend = ComputeBackendPreference.cpu,
    this.ttsThreads = 4,
    this.localTtsEngine = LocalTtsEngineKind.vieNeuV3Turbo,
    this.localTtsVoice = 'ngoc_huyen',
    this.viPocketNoiseScale = 0.667,
    this.viPocketLengthScale = 1.0,
    this.viPocketNoiseScaleW = 0.45,
    this.ttsProviderMode = TtsProviderMode.local,
    this.remoteBaseUrl = '',
    this.remoteApiKey = '',
    this.remoteModel = '',
    this.remoteVoice = '',
    this.remoteSampleRate = 24000,
    this.remoteCachedModels = const <String>[],
    this.remoteCachedVoices = const <RemoteVoiceOption>[],
  });

  final ThemeMode themeMode;
  final OnasLightPreset lightPreset;
  final double playbackSpeed;
  final String? selectedVoice;
  final String? activeBookId;
  final UtterancePackingConfig packingConfig;
  final AudioPlayerEngine audioPlayerEngine;
  final ReaderViewMode readerViewMode;
  final ReaderFontFamily readerFontFamily;
  final double readerFontSize;
  final PlaybackSynthesisPolicy synthesisPolicy;
  final int telemetryTotalSynthMs;
  final int telemetryTotalAudioMs;
  final int telemetrySampleCount;
  final double? telemetryLastTtfaMs;
  final ComputeBackendPreference ttsComputeBackend;
  final int ttsThreads;
  final LocalTtsEngineKind localTtsEngine;
  final String localTtsVoice;
  final double viPocketNoiseScale;
  final double viPocketLengthScale;
  final double viPocketNoiseScaleW;
  final TtsProviderMode ttsProviderMode;
  final String remoteBaseUrl;
  final String remoteApiKey;
  final String remoteModel;
  final String remoteVoice;
  final int remoteSampleRate;
  final List<String> remoteCachedModels;
  final List<RemoteVoiceOption> remoteCachedVoices;

  RemoteTtsConfig toRemoteTtsConfig() => RemoteTtsConfig(
    baseUrl: remoteBaseUrl,
    apiKey: remoteApiKey,
    model: remoteModel,
    voice: remoteVoice,
    sampleRate: remoteSampleRate,
    cachedModels: remoteCachedModels,
    cachedVoices: remoteCachedVoices,
  );
}

/// Repository mediating between [OnasDatabase] (Drift/SQLite) and UI controllers.
class AudiobookRepository {
  AudiobookRepository(this._db);

  final OnasDatabase _db;

  static const _kThemeMode = 'themeMode';
  static const _kLightPreset = 'lightPreset';
  static const _kPlaybackSpeed = 'playbackSpeed';
  static const _kSelectedVoice = 'selectedVoice';
  static const _kActiveBookId = 'activeBookId';
  static const _kPackingConfig = 'packingConfigJson';
  static const _kAudioPlayerEngine = 'audioPlayerEngine';
  static const _kReaderViewMode = 'readerViewMode';
  static const _kReaderFontFamily = 'readerFontFamily';
  static const _kReaderFontSize = 'readerFontSize';
  static const _kSynthesisPolicy = 'synthesisPolicy';
  static const _kTelemetrySynthMs = 'telemetryTotalSynthMs';
  static const _kTelemetryAudioMs = 'telemetryTotalAudioMs';
  static const _kTelemetrySamples = 'telemetrySampleCount';
  static const _kTelemetryLastTtfa = 'telemetryLastTtfaMs';
  static const _kTtsComputeBackend = 'ttsComputeBackend';
  static const _kTtsThreads = 'ttsThreads';
  static const _kLocalTtsEngine = 'localTtsEngine';
  static const _kLocalTtsVoice = 'localTtsVoice';
  static const _kViPocketNoiseScale = 'viPocketNoiseScale';
  static const _kViPocketLengthScale = 'viPocketLengthScale';
  static const _kViPocketNoiseScaleW = 'viPocketNoiseScaleW';
  static const _kTtsProviderMode = 'ttsProviderMode';
  static const _kRemoteBaseUrl = 'remoteBaseUrl';
  static const _kRemoteApiKey = 'remoteApiKey';
  static const _kRemoteModel = 'remoteModel';
  static const _kRemoteVoice = 'remoteVoice';
  static const _kRemoteSampleRate = 'remoteSampleRate';
  static const _kRemoteCachedModelsJson = 'remoteCachedModelsJson';
  static const _kRemoteCachedVoicesJson = 'remoteCachedVoicesJson';

  static const List<int> _coverPaletteColors = [
    0xFFB45309,
    0xFF92400E,
    0xFF1E3A8A,
    0xFF065F46,
    0xFF7C2D12,
    0xFF4338CA,
  ];

  /// Seeds starter Vietnamese/English books once when the database is empty.
  Future<void> seedIfEmpty({
    UtterancePackingConfig packingConfig = const UtterancePackingConfig(),
  }) async {
    final existing = await (_db.select(_db.books)..limit(1)).get();
    if (existing.isNotEmpty) return;

    final samples = buildSampleLibrary();
    await _db.transaction(() async {
      for (var bIdx = 0; bIdx < samples.length; bIdx++) {
        final book = samples[bIdx];
        await _db
            .into(_db.books)
            .insert(
              BooksCompanion.insert(
                id: book.id,
                title: book.title,
                author: book.author,
                language: Value(book.language),
                coverColor: book.coverColor.toARGB32(),
                progress: Value(book.progress),
                createdAt: Value(
                  DateTime.now().subtract(Duration(minutes: bIdx)),
                ),
              ),
            );

        for (var cIdx = 0; cIdx < book.chapters.length; cIdx++) {
          final ch = book.chapters[cIdx];
          await _db
              .into(_db.chapters)
              .insert(
                ChaptersCompanion.insert(
                  id: ch.id,
                  bookId: book.id,
                  orderIndex: cIdx,
                  title: ch.title,
                  totalDurationSeconds: Value(ch.totalDurationSeconds),
                ),
              );

          final paraId = '${ch.id}-p0';
          await _db
              .into(_db.paragraphs)
              .insert(
                ParagraphsCompanion.insert(
                  id: paraId,
                  chapterId: ch.id,
                  orderIndex: 0,
                  kind: 'body',
                ),
              );

          final packInputs = <PackableSentenceInput>[];
          for (var sIdx = 0; sIdx < ch.sentences.length; sIdx++) {
            final s = ch.sentences[sIdx];
            await _db
                .into(_db.sentences)
                .insert(
                  SentencesCompanion.insert(
                    id: s.id,
                    chapterId: ch.id,
                    paragraphId: paraId,
                    orderIndex: sIdx,
                    displayText: s.text,
                    durationSeconds: Value(s.durationSeconds),
                  ),
                );
            packInputs.add(
              PackableSentenceInput(
                orderIndex: sIdx,
                paragraphId: paraId,
                paragraphKind: 'body',
                displayText: s.text,
              ),
            );
          }

          final packed = UtterancePacker.pack(
            packInputs,
            config: packingConfig,
          );
          await _insertUtterancesBatch(
            ch.id,
            packingConfig.signature,
            packed,
          );
        }
      }
    });
  }

  /// Watches library books with chapter TOC headers (sentences stay lazy).
  Stream<List<Audiobook>> watchBooks({String query = ''}) {
    final trimmed = query.trim().toLowerCase();
    return (_db.select(_db.books)..orderBy([
          (t) => OrderingTerm(expression: t.createdAt, mode: OrderingMode.desc),
        ]))
        .watch()
        .asyncMap((rows) async {
          final filtered = trimmed.isEmpty
              ? rows
              : rows.where(
                  (r) =>
                      r.title.toLowerCase().contains(trimmed) ||
                      r.author.toLowerCase().contains(trimmed),
                );

          final result = <Audiobook>[];
          for (final row in filtered) {
            final chRows =
                await (_db.select(_db.chapters)
                      ..where((c) => c.bookId.equals(row.id))
                      ..orderBy([(c) => OrderingTerm.asc(c.orderIndex)]))
                    .get();

            result.add(
              Audiobook(
                id: row.id,
                title: row.title,
                author: row.author,
                language: row.language,
                coverColor: Color(row.coverColor),
                coverImagePath: row.coverImagePath,
                progress: row.progress,
                currentChapterIndex: row.currentChapterIndex,
                currentSentenceIndex: row.currentSentenceIndex,
                chapters: chRows
                    .map(
                      (c) => Chapter(
                        id: c.id,
                        title: c.title,
                        sentences: const [],
                        cachedDurationSeconds: c.totalDurationSeconds,
                      ),
                    )
                    .toList(growable: false),
              ),
            );
          }
          return result;
        });
  }

  /// Loads only the requested chapter's display sentences from SQLite.
  Future<List<Sentence>> loadChapterSentences(String chapterId) async {
    final paraRows =
        await (_db.select(_db.paragraphs)
              ..where((p) => p.chapterId.equals(chapterId)))
            .get();
    final kindByParaId = {for (final p in paraRows) p.id: p.kind};

    final rows =
        await (_db.select(_db.sentences)
              ..where((s) => s.chapterId.equals(chapterId))
              ..orderBy([(s) => OrderingTerm.asc(s.orderIndex)]))
            .get();

    return rows
        .map(
          (r) => Sentence(
            id: r.id,
            text: normalizeVietnameseNfc(r.displayText),
            durationSeconds: r.durationSeconds,
            paragraphId: r.paragraphId,
            paragraphKind: kindByParaId[r.paragraphId] ?? 'body',
          ),
        )
        .toList(growable: false);
  }

  /// Returns cached `tts_utterances` for [chapterId] matching [config.signature],
  /// or re-packs from immutable `paragraphs` + `sentences` in `< 1 ms`.
  Future<List<PackedUtterance>> loadOrRepackUtterances(
    String chapterId, {
    UtterancePackingConfig config = const UtterancePackingConfig(),
  }) async {
    final cached =
        await (_db.select(_db.ttsUtterances)
              ..where(
                (u) =>
                    u.chapterId.equals(chapterId) &
                    u.configSignature.equals(config.signature),
              )
              ..orderBy([(u) => OrderingTerm.asc(u.orderIndex)]))
            .get();

    if (cached.isNotEmpty) {
      return cached
          .map(
            (r) => PackedUtterance(
              orderIndex: r.orderIndex,
              firstSentenceOrder: r.firstSentenceOrder,
              lastSentenceOrder: r.lastSentenceOrder,
              speechText: r.speechText,
              pauseMs: r.pauseMs,
              isSpeakable: r.isSpeakable,
            ),
          )
          .toList(growable: false);
    }

    final paraRows =
        await (_db.select(_db.paragraphs)
              ..where((p) => p.chapterId.equals(chapterId)))
            .get();
    final kindByParaId = {for (final p in paraRows) p.id: p.kind};

    final sentenceRows =
        await (_db.select(_db.sentences)
              ..where((s) => s.chapterId.equals(chapterId))
              ..orderBy([(s) => OrderingTerm.asc(s.orderIndex)]))
            .get();

    final inputs = sentenceRows
        .map(
          (s) => PackableSentenceInput(
            orderIndex: s.orderIndex,
            paragraphId: s.paragraphId,
            paragraphKind: kindByParaId[s.paragraphId] ?? 'body',
            displayText: s.displayText,
          ),
        )
        .toList(growable: false);

    final repacked = UtterancePacker.pack(inputs, config: config);

    await _db.transaction(() async {
      await (_db.delete(_db.ttsUtterances)
            ..where((u) => u.chapterId.equals(chapterId)))
          .go();
      await _insertUtterancesBatch(chapterId, config.signature, repacked);
    });

    return repacked;
  }

  /// Inserts a parsed EPUB atomically and returns its [Audiobook] summary.
  Future<Audiobook> importParsedEpub(
    ParsedEpub parsed, {
    String? sourcePath,
    String? coverImagePath,
    UtterancePackingConfig packingConfig = const UtterancePackingConfig(),
  }) async {
    final now = DateTime.now();
    final bookId = 'book-${now.microsecondsSinceEpoch}';
    final colorValue =
        _coverPaletteColors[parsed.title.hashCode.abs() %
            _coverPaletteColors.length];

    final chapterSummaries = <Chapter>[];

    await _db.transaction(() async {
      await _db
          .into(_db.books)
          .insert(
            BooksCompanion.insert(
              id: bookId,
              title: parsed.title,
              author: parsed.author,
              language: Value(parsed.language),
              coverColor: colorValue,
              coverImagePath: Value(coverImagePath),
              sourcePath: Value(sourcePath),
              createdAt: Value(now),
            ),
          );

      for (final ch in parsed.chapters) {
        final chapterId = '$bookId-ch-${ch.orderIndex}';
        await _db
            .into(_db.chapters)
            .insert(
              ChaptersCompanion.insert(
                id: chapterId,
                bookId: bookId,
                orderIndex: ch.orderIndex,
                title: ch.title,
                totalDurationSeconds: Value(ch.totalDurationSeconds),
              ),
            );

        chapterSummaries.add(
          Chapter(
            id: chapterId,
            title: ch.title,
            sentences: const [],
            cachedDurationSeconds: ch.totalDurationSeconds,
          ),
        );

        await _db.batch((batch) {
          batch.insertAll(
            _db.paragraphs,
            ch.paragraphs
                .map(
                  (p) => ParagraphsCompanion.insert(
                    id: '$chapterId-p-${p.orderIndex}',
                    chapterId: chapterId,
                    orderIndex: p.orderIndex,
                    kind: p.kind,
                  ),
                )
                .toList(growable: false),
          );

          batch.insertAll(
            _db.sentences,
            ch.sentences
                .map(
                  (s) => SentencesCompanion.insert(
                    id: '$chapterId-s-${s.orderIndex}',
                    chapterId: chapterId,
                    paragraphId: '$chapterId-p-${s.paragraphOrder}',
                    orderIndex: s.orderIndex,
                    displayText: s.displayText,
                    durationSeconds: Value(s.durationSeconds),
                  ),
                )
                .toList(growable: false),
          );

          batch.insertAll(
            _db.ttsUtterances,
            ch.utterances
                .map(
                  (u) => TtsUtterancesCompanion.insert(
                    id: '$chapterId-u-${u.orderIndex}',
                    chapterId: chapterId,
                    configSignature: packingConfig.signature,
                    orderIndex: u.orderIndex,
                    firstSentenceOrder: u.firstSentenceOrder,
                    lastSentenceOrder: u.lastSentenceOrder,
                    speechText: u.speechText,
                    pauseMs: Value(u.pauseMs),
                    isSpeakable: Value(u.isSpeakable),
                  ),
                )
                .toList(growable: false),
          );
        });
      }
    });

    return Audiobook(
      id: bookId,
      title: parsed.title,
      author: parsed.author,
      language: parsed.language,
      coverColor: Color(colorValue),
      coverImagePath: coverImagePath,
      progress: 0.0,
      chapters: chapterSummaries,
    );
  }

  /// Deletes [bookId] and cascades to chapters, paragraphs, sentences, utterances, bookmarks.
  Future<void> deleteBook(String bookId) async {
    await (_db.delete(_db.books)..where((b) => b.id.equals(bookId))).go();
  }

  /// Persists reading position and progress for [bookId].
  Future<void> saveReadingProgress({
    required String bookId,
    required int chapterIndex,
    required int sentenceIndex,
    required double progress,
  }) async {
    await (_db.update(_db.books)..where((b) => b.id.equals(bookId))).write(
      BooksCompanion(
        currentChapterIndex: Value(chapterIndex),
        currentSentenceIndex: Value(sentenceIndex),
        progress: Value(progress.clamp(0.0, 1.0)),
      ),
    );
  }

  Future<PersistedAppSettings> loadAppSettings({
    DeviceComputeSpecs? deviceSpecs,
  }) async {
    final specs = deviceSpecs ?? DeviceComputeSpecs.detect();
    final rows = await _db.select(_db.appSettings).get();
    final map = {for (final r in rows) r.key: r.value};

    final themeMode = ThemeMode.values.firstWhere(
      (m) => m.name == map[_kThemeMode],
      orElse: () => ThemeMode.system,
    );
    final lightPreset = OnasLightPreset.values.firstWhere(
      (p) => p.name == map[_kLightPreset],
      orElse: () => OnasLightPreset.ivoryOnSand,
    );
    final speed = double.tryParse(map[_kPlaybackSpeed] ?? '') ?? 1.0;

    var packingConfig = const UtterancePackingConfig();
    final rawPacking = map[_kPackingConfig];
    if (rawPacking != null && rawPacking.isNotEmpty) {
      try {
        packingConfig = UtterancePackingConfig.fromJsonString(rawPacking);
      } catch (_) {}
    }

    final audioPlayerEngine = AudioPlayerEngine.values.firstWhere(
      (e) => e.name == map[_kAudioPlayerEngine],
      orElse: () => AudioPlayerEngine.soloud,
    );
    final readerViewMode = ReaderViewMode.values.firstWhere(
      (m) => m.name == map[_kReaderViewMode],
      orElse: () => ReaderViewMode.bookPage,
    );
    final readerFontFamily = ReaderFontFamily.values.firstWhere(
      (f) => f.name == map[_kReaderFontFamily],
      orElse: () => ReaderFontFamily.serif,
    );
    final readerFontSize =
        (double.tryParse(map[_kReaderFontSize] ?? '') ?? 18.0).clamp(15.0, 24.0);
    final synthesisPolicy = PlaybackSynthesisPolicy.values.firstWhere(
      (p) => p.name == map[_kSynthesisPolicy],
      orElse: () => PlaybackSynthesisPolicy.auto,
    );
    final telemetryTotalSynthMs =
        int.tryParse(map[_kTelemetrySynthMs] ?? '') ?? 0;
    final telemetryTotalAudioMs =
        int.tryParse(map[_kTelemetryAudioMs] ?? '') ?? 0;
    final telemetrySampleCount =
        int.tryParse(map[_kTelemetrySamples] ?? '') ?? 0;
    final telemetryLastTtfaMs = double.tryParse(map[_kTelemetryLastTtfa] ?? '');
    final ttsComputeBackend = ComputeBackendPreference.values.firstWhere(
      (b) => b.name == map[_kTtsComputeBackend],
      orElse: () => ComputeBackendPreference.cpu,
    );
    final rawThreads = int.tryParse(map[_kTtsThreads] ?? '');
    final ttsThreads = specs.clampThreads(
      rawThreads ?? specs.recommendedThreads,
    );
    final rawLocalEngine = map[_kLocalTtsEngine];
    final localTtsEngine =
        (rawLocalEngine == 'kokoroViWeb' || rawLocalEngine == 'kokoroViLite')
        ? LocalTtsEngineKind.viPocketV1
        : LocalTtsEngineKind.values.firstWhere(
            (e) => e.name == rawLocalEngine,
            orElse: () => LocalTtsEngineKind.vieNeuV3Turbo,
          );
    final rawLocalVoice = map[_kLocalTtsVoice]?.trim() ?? '';
    final localTtsVoice = localTtsEngine == LocalTtsEngineKind.viPocketV1
        ? 'vipocket_v1'
        : (rawLocalVoice.isNotEmpty ? rawLocalVoice : 'ngoc_huyen');
    final viPocketNoiseScale =
        (double.tryParse(map[_kViPocketNoiseScale] ?? '') ?? 0.667)
            .clamp(0.0, 5.0)
            .toDouble();
    final viPocketLengthScale =
        (double.tryParse(map[_kViPocketLengthScale] ?? '') ?? 1.0)
            .clamp(0.25, 4.0)
            .toDouble();
    final viPocketNoiseScaleW =
        (double.tryParse(map[_kViPocketNoiseScaleW] ?? '') ?? 0.45)
            .clamp(0.0, 5.0)
            .toDouble();
    final ttsProviderMode = TtsProviderMode.values.firstWhere(
      (m) => m.name == map[_kTtsProviderMode],
      orElse: () => TtsProviderMode.local,
    );
    final rawRemoteSampleRate = int.tryParse(map[_kRemoteSampleRate] ?? '');
    final remoteSampleRate =
        (rawRemoteSampleRate != null && rawRemoteSampleRate >= 8000)
        ? rawRemoteSampleRate
        : 24000;
    final remoteCachedModels = _decodeStringList(
      map[_kRemoteCachedModelsJson],
    );
    final remoteCachedVoices = RemoteVoiceOption.listFromJsonString(
      map[_kRemoteCachedVoicesJson] ?? '',
    );

    return PersistedAppSettings(
      themeMode: themeMode,
      lightPreset: lightPreset,
      playbackSpeed: speed.clamp(0.8, 2.0),
      selectedVoice: map[_kSelectedVoice],
      activeBookId: map[_kActiveBookId],
      packingConfig: packingConfig,
      audioPlayerEngine: audioPlayerEngine,
      readerViewMode: readerViewMode,
      readerFontFamily: readerFontFamily,
      readerFontSize: readerFontSize,
      synthesisPolicy: synthesisPolicy,
      telemetryTotalSynthMs: telemetryTotalSynthMs,
      telemetryTotalAudioMs: telemetryTotalAudioMs,
      telemetrySampleCount: telemetrySampleCount,
      telemetryLastTtfaMs: telemetryLastTtfaMs,
      ttsComputeBackend: ttsComputeBackend,
      ttsThreads: ttsThreads,
      localTtsEngine: localTtsEngine,
      localTtsVoice: localTtsVoice,
      viPocketNoiseScale: viPocketNoiseScale,
      viPocketLengthScale: viPocketLengthScale,
      viPocketNoiseScaleW: viPocketNoiseScaleW,
      ttsProviderMode: ttsProviderMode,
      remoteBaseUrl: map[_kRemoteBaseUrl] ?? '',
      remoteApiKey: map[_kRemoteApiKey] ?? '',
      remoteModel: map[_kRemoteModel] ?? '',
      remoteVoice: map[_kRemoteVoice] ?? '',
      remoteSampleRate: remoteSampleRate,
      remoteCachedModels: remoteCachedModels,
      remoteCachedVoices: remoteCachedVoices,
    );
  }

  Future<void> saveThemeMode(ThemeMode mode) =>
      _putSetting(_kThemeMode, mode.name);

  Future<void> saveLightPreset(OnasLightPreset preset) =>
      _putSetting(_kLightPreset, preset.name);

  Future<void> savePlaybackSpeed(double speed) =>
      _putSetting(_kPlaybackSpeed, speed.toString());

  Future<void> saveSelectedVoice(String voice) =>
      _putSetting(_kSelectedVoice, voice);

  Future<void> saveActiveBookId(String bookId) =>
      _putSetting(_kActiveBookId, bookId);

  Future<void> savePackingConfig(UtterancePackingConfig config) =>
      _putSetting(_kPackingConfig, config.toJsonString());

  Future<void> saveAudioPlayerEngine(AudioPlayerEngine engine) =>
      _putSetting(_kAudioPlayerEngine, engine.name);

  Future<void> saveReaderViewMode(ReaderViewMode mode) =>
      _putSetting(_kReaderViewMode, mode.name);

  Future<void> saveReaderFontFamily(ReaderFontFamily family) =>
      _putSetting(_kReaderFontFamily, family.name);

  Future<void> saveReaderFontSize(double size) =>
      _putSetting(_kReaderFontSize, size.toString());

  Future<void> saveSynthesisPolicy(PlaybackSynthesisPolicy policy) =>
      _putSetting(_kSynthesisPolicy, policy.name);

  Future<void> saveTelemetryTotals(
    int synthMs,
    int audioMs,
    int samples,
    double? ttfaMs,
  ) async {
    await _putSetting(_kTelemetrySynthMs, synthMs.toString());
    await _putSetting(_kTelemetryAudioMs, audioMs.toString());
    await _putSetting(_kTelemetrySamples, samples.toString());
    await _putSetting(
      _kTelemetryLastTtfa,
      ttfaMs != null ? ttfaMs.toString() : '',
    );
  }

  Future<void> saveTtsComputeBackend(ComputeBackendPreference backend) =>
      _putSetting(_kTtsComputeBackend, backend.name);

  Future<void> saveTtsThreads(int threads) =>
      _putSetting(_kTtsThreads, threads.toString());

  Future<void> saveLocalTtsEngine(LocalTtsEngineKind engine) =>
      _putSetting(_kLocalTtsEngine, engine.name);

  Future<void> saveLocalTtsVoice(String voice) =>
      _putSetting(_kLocalTtsVoice, voice.trim());

  Future<void> saveViPocketScales({
    required double noiseScale,
    required double lengthScale,
    required double noiseScaleW,
  }) async {
    await _putSetting(_kViPocketNoiseScale, noiseScale.toStringAsFixed(3));
    await _putSetting(_kViPocketLengthScale, lengthScale.toStringAsFixed(3));
    await _putSetting(_kViPocketNoiseScaleW, noiseScaleW.toStringAsFixed(3));
  }

  Future<void> saveTtsProviderMode(TtsProviderMode mode) =>
      _putSetting(_kTtsProviderMode, mode.name);

  Future<void> saveRemoteBaseUrl(String baseUrl) =>
      _putSetting(_kRemoteBaseUrl, baseUrl.trim());

  Future<void> saveRemoteApiKey(String apiKey) =>
      _putSetting(_kRemoteApiKey, apiKey.trim());

  Future<void> saveRemoteModel(String model) =>
      _putSetting(_kRemoteModel, model.trim());

  Future<void> saveRemoteVoice(String voice) =>
      _putSetting(_kRemoteVoice, voice.trim());

  Future<void> saveRemoteSampleRate(int sampleRate) =>
      _putSetting(_kRemoteSampleRate, sampleRate.toString());

  Future<void> saveRemoteCachedModels(List<String> models) =>
      _putSetting(_kRemoteCachedModelsJson, jsonEncode(models));

  Future<void> saveRemoteCachedVoices(List<RemoteVoiceOption> voices) =>
      _putSetting(
        _kRemoteCachedVoicesJson,
        RemoteVoiceOption.listToJsonString(voices),
      );

  Future<void> saveRemoteTtsConfig(RemoteTtsConfig config) async {
    await saveRemoteBaseUrl(config.baseUrl);
    await saveRemoteApiKey(config.apiKey);
    await saveRemoteModel(config.model);
    await saveRemoteVoice(config.voice);
    await saveRemoteSampleRate(config.sampleRate);
    await saveRemoteCachedModels(config.cachedModels);
    await saveRemoteCachedVoices(config.cachedVoices);
  }

  static List<String> _decodeStringList(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const <String>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <String>[];
      return decoded
          .map((e) => e.toString().trim())
          .where((s) => s.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const <String>[];
    }
  }

  Future<void> _putSetting(String key, String value) async {
    await _db
        .into(_db.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion.insert(key: key, value: value),
        );
  }

  Future<void> _insertUtterancesBatch(
    String chapterId,
    String signature,
    List<PackedUtterance> utterances,
  ) async {
    if (utterances.isEmpty) return;
    await _db.batch((batch) {
      batch.insertAll(
        _db.ttsUtterances,
        utterances
            .map(
              (u) => TtsUtterancesCompanion.insert(
                id: '$chapterId-u-${u.orderIndex}',
                chapterId: chapterId,
                configSignature: signature,
                orderIndex: u.orderIndex,
                firstSentenceOrder: u.firstSentenceOrder,
                lastSentenceOrder: u.lastSentenceOrder,
                speechText: u.speechText,
                pauseMs: Value(u.pauseMs),
                isSpeakable: Value(u.isSpeakable),
              ),
            )
            .toList(growable: false),
      );
    });
  }
}
