import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:mockito/mockito.dart';
import 'package:onas_app/controllers/chapter_playback_coordinator.dart';
import 'package:onas_app/controllers/player_controller.dart';
import 'package:onas_app/controllers/prerender_queue_controller.dart';
import 'package:onas_app/data/audio_cache_manager.dart';
import 'package:onas_app/data/audiobook_repository.dart';
import 'package:onas_app/data/onas_database.dart' hide Chapter;
import 'package:onas_app/epub/utterance_packer.dart';
import 'package:onas_app/models/audiobook_models.dart';
import 'package:onas_app/services/audio_player_backend.dart';
import 'package:onas_app/services/engine_telemetry_tracker.dart';
import 'package:onas_app/services/speech_service.dart';
import 'package:onas_app/services/synthesis_scheduler.dart';
import 'package:onas_app/src/rust/api.dart' as rust_api;

import 'tts_controller_test.mocks.dart';

class FakeAudioPlayerBackend implements AudioPlayerBackend {
  final StreamController<PlaybackPositionSnapshot> _controller =
      StreamController<PlaybackPositionSnapshot>.broadcast();
  final List<AudioQueueItem> queue = <AudioQueueItem>[];
  final List<(int? segmentIndex, int positionMs)> seekCalls =
      <(int? segmentIndex, int positionMs)>[];
  double speed = 1.0;
  bool isPlaying = false;
  int pauseCount = 0;
  int playCount = 0;
  int stopCount = 0;
  PlaybackPositionSnapshot _snapshot = PlaybackPositionSnapshot.empty;

  @override
  Stream<PlaybackPositionSnapshot> get positionStream => _controller.stream;

  @override
  PlaybackPositionSnapshot get currentSnapshot => _snapshot;

  @override
  Future<void> setQueue(
    List<AudioQueueItem> items, {
    int initialIndex = 0,
    int initialPositionMs = 0,
    bool autoPlay = true,
  }) async {
    queue
      ..clear()
      ..addAll(items);
    isPlaying = autoPlay && items.isNotEmpty;
    if (isPlaying) playCount++;
    if (items.isNotEmpty) {
      final idx = initialIndex.clamp(0, items.length - 1);
      _snapshot = PlaybackPositionSnapshot(
        segmentIndex: idx,
        segmentTag: items[idx].tag,
        positionMs: initialPositionMs,
        durationMs: 2000,
        isPlaying: isPlaying,
        isCompleted: false,
      );
      _controller.add(_snapshot);
    }
  }

  @override
  Future<void> appendQueueItem(AudioQueueItem item) async {
    queue.add(item);
  }

  @override
  Future<void> play() async {
    isPlaying = true;
    playCount++;
    _snapshot = PlaybackPositionSnapshot(
      segmentIndex: _snapshot.segmentIndex,
      segmentTag: _snapshot.segmentTag,
      positionMs: _snapshot.positionMs,
      durationMs: _snapshot.durationMs,
      isPlaying: true,
      isCompleted: false,
    );
    _controller.add(_snapshot);
  }

  @override
  Future<void> pause() async {
    isPlaying = false;
    pauseCount++;
    _snapshot = PlaybackPositionSnapshot(
      segmentIndex: _snapshot.segmentIndex,
      segmentTag: _snapshot.segmentTag,
      positionMs: _snapshot.positionMs,
      durationMs: _snapshot.durationMs,
      isPlaying: false,
      isCompleted: false,
    );
    _controller.add(_snapshot);
  }

  @override
  Future<void> stop() async {
    isPlaying = false;
    stopCount++;
    queue.clear();
    _snapshot = PlaybackPositionSnapshot.empty;
    _controller.add(_snapshot);
  }

  @override
  Future<void> seek({int? segmentIndex, required int positionMs}) async {
    seekCalls.add((segmentIndex, positionMs));
    final idx = segmentIndex ?? _snapshot.segmentIndex;
    final tag = (idx != null && idx >= 0 && idx < queue.length)
        ? queue[idx].tag
        : _snapshot.segmentTag;
    _snapshot = PlaybackPositionSnapshot(
      segmentIndex: idx,
      segmentTag: tag,
      positionMs: positionMs,
      durationMs: _snapshot.durationMs,
      isPlaying: isPlaying,
      isCompleted: false,
    );
    _controller.add(_snapshot);
  }

  @override
  Future<void> setSpeed(double value) async {
    speed = value.clamp(0.8, 2.0);
  }

  void emitPosition({
    required int segmentIndex,
    required int positionMs,
    int durationMs = 2000,
    bool completed = false,
  }) {
    final tag = (segmentIndex >= 0 && segmentIndex < queue.length)
        ? queue[segmentIndex].tag
        : null;
    _snapshot = PlaybackPositionSnapshot(
      segmentIndex: segmentIndex,
      segmentTag: tag,
      positionMs: positionMs,
      durationMs: durationMs,
      isPlaying: !completed,
      isCompleted: completed,
    );
    _controller.add(_snapshot);
  }

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

EngineStatus _status(EnginePhase phase) => EngineStatus(
  phase: phase,
  assetRoot: '/assets',
  threads: 4,
  buildVersion: '0.5.0',
  lastError: null,
  activeEngine: LocalTtsEngineKind.vieNeuV3Turbo,
  activeVoice: 'ngoc_huyen',
  sampleRate: 48000,
);

void main() {
  late OnasDatabase db;
  late AudiobookRepository repo;
  late Directory tempDir;
  late AudioCacheManager cache;
  late MockSpeechEngineService mockSpeech;
  late FakeAudioPlayerBackend fakePlayer;

  setUp(() async {
    db = OnasDatabase.inMemory();
    repo = AudiobookRepository(db);
    tempDir = await Directory.systemTemp.createTemp('onas_coord_test_');
    cache = AudioCacheManager(
      db,
      cacheRootProvider: () async => tempDir,
      mergeChapterWavFn:
          ({
            required List<rust_api.MergeSegmentRequest> segments,
            required String outputPath,
            required int defaultSampleRate,
          }) async {
            final file = File(outputPath);
            await file.parent.create(recursive: true);
            await file.writeAsBytes(List<int>.filled(64, 1));
            return rust_api.MergedChapterInfo(
              filePath: outputPath,
              durationMs: BigInt.from(4020),
              sizeBytes: BigInt.from(64),
              segmentOffsets: [
                rust_api.ChapterSegmentOffset(
                  index: 0,
                  startMs: BigInt.zero,
                  endMs: BigInt.from(2000),
                ),
                rust_api.ChapterSegmentOffset(
                  index: 1,
                  startMs: BigInt.from(2000),
                  endMs: BigInt.from(2020),
                ),
                rust_api.ChapterSegmentOffset(
                  index: 2,
                  startMs: BigInt.from(2020),
                  endMs: BigInt.from(4020),
                ),
              ],
            );
          },
    );
    mockSpeech = MockSpeechEngineService();
    fakePlayer = FakeAudioPlayerBackend();

    when(mockSpeech.cancelSynthesis()).thenAnswer((_) async {});
    when(mockSpeech.subscribeMetrics())
        .thenAnswer((_) => const Stream<StreamingMetricsEvent>.empty());
    when(mockSpeech.defaultAssetRoot()).thenAnswer((_) async => '/assets');
    when(mockSpeech.checkAssets(any)).thenAnswer(
      (_) async =>
          const AssetStatus(root: '/assets', allReady: true, items: []),
    );
    when(
      mockSpeech.initEngine(
        assetRoot: anyNamed('assetRoot'),
        threads: anyNamed('threads'),
        backend: anyNamed('backend'),
      ),
    ).thenAnswer((_) async => _status(EnginePhase.ready));
    when(
      mockSpeech.writeSilenceWav(
        outputPath: anyNamed('outputPath'),
        durationMs: anyNamed('durationMs'),
        sampleRate: anyNamed('sampleRate'),
      ),
    ).thenAnswer((inv) async {
      final path = inv.namedArguments[#outputPath] as String;
      final dur = inv.namedArguments[#durationMs] as int;
      final file = File(path);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(List<int>.filled(44, 0));
      return rust_api.WavCacheInfo(
        filePath: path,
        durationMs: BigInt.from(dur),
        sizeBytes: BigInt.from(44),
      );
    });

    await db
        .into(db.books)
        .insert(
          BooksCompanion.insert(
            id: 'b1',
            title: 'Book 1',
            author: 'Author',
            coverColor: 0xFF334455,
          ),
        );
    await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            id: 'c1',
            bookId: 'b1',
            orderIndex: 0,
            title: 'Ch 1',
          ),
        );
    await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            id: 'c2',
            bookId: 'b1',
            orderIndex: 1,
            title: 'Ch 2',
          ),
        );
    await db
        .into(db.paragraphs)
        .insert(
          ParagraphsCompanion.insert(
            id: 'p1',
            chapterId: 'c1',
            orderIndex: 0,
            kind: 'body',
          ),
        );
    for (var i = 0; i < 2; i++) {
      await db
          .into(db.sentences)
          .insert(
            SentencesCompanion.insert(
              id: 's$i',
              chapterId: 'c1',
              paragraphId: 'p1',
              orderIndex: i,
              displayText: 'Sentence $i.',
            ),
          );
    }
    final sig = const UtterancePackingConfig().signature;
    await db
        .into(db.ttsUtterances)
        .insert(
          TtsUtterancesCompanion.insert(
            id: 'c1_u_0',
            chapterId: 'c1',
            orderIndex: 0,
            firstSentenceOrder: 0,
            lastSentenceOrder: 0,
            configSignature: sig,
            speechText: 'Sentence 0.',
            pauseMs: const Value(500),
            isSpeakable: const Value(true),
          ),
        );
    await db
        .into(db.ttsUtterances)
        .insert(
          TtsUtterancesCompanion.insert(
            id: 'c1_u_1',
            chapterId: 'c1',
            orderIndex: 1,
            firstSentenceOrder: 0,
            lastSentenceOrder: 0,
            configSignature: sig,
            speechText: '',
            pauseMs: const Value(800),
            isSpeakable: const Value(false),
          ),
        );
    await db
        .into(db.ttsUtterances)
        .insert(
          TtsUtterancesCompanion.insert(
            id: 'c1_u_2',
            chapterId: 'c1',
            orderIndex: 2,
            firstSentenceOrder: 1,
            lastSentenceOrder: 1,
            configSignature: sig,
            speechText: 'Sentence 1.',
            pauseMs: const Value(0),
            isSpeakable: const Value(true),
          ),
        );
  });

  tearDown(() async {
    await fakePlayer.dispose();
    await db.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('synthesizes U0 with baked pause, appends silence & prefetched U2, and replays archive', () async {
    var statusCall = 0;
    when(mockSpeech.getStatus()).thenAnswer((_) async {
      statusCall++;
      return _status(
        statusCall == 1 ? EnginePhase.uninitialized : EnginePhase.ready,
      );
    });
    when(
      mockSpeech.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    ).thenAnswer((inv) async {
      final path = inv.namedArguments[#cacheWavPath] as String;
      await File(path).parent.create(recursive: true);
      await File(path).writeAsBytes(List<int>.filled(48, 4));
      return rust_api.WavCacheInfo(
        filePath: path,
        durationMs: BigInt.from(2000),
        sizeBytes: BigInt.from(48),
      );
    });

    final ranges = <(int, int)>[];
    var finishedCount = 0;

    final coordinator = ChapterPlaybackCoordinator(
      speechService: mockSpeech,
      audioPlayer: fakePlayer,
      repository: repo,
      cacheManager: cache,
      onUtteranceRangeChanged: (a, b) => ranges.add((a, b)),
      onChapterFinished: () async => finishedCount++,
    );

    await coordinator.startChapterPlayback(
      bookId: 'b1',
      chapterId: 'c1',
      startSentenceOrder: 0,
      speed: 1.25,
    );
    await Future<void>.delayed(const Duration(milliseconds: 80));

    verify(
      mockSpeech.initEngine(
        assetRoot: '/assets',
        threads: 4,
        backend: ComputeBackendPreference.cpu,
      ),
    ).called(1);
    expect(fakePlayer.speed, 1.25);
    verify(
      mockSpeech.synthesizeToWav(
        text: 'Sentence 0.',
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: 500,
      ),
    ).called(1);
    verify(
      mockSpeech.synthesizeToWav(
        text: 'Sentence 1.',
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: 0,
      ),
    ).called(1);
    verify(
      mockSpeech.writeSilenceWav(
        outputPath: anyNamed('outputPath'),
        durationMs: 800,
        sampleRate: 48000,
      ),
    ).called(1);

    // Playlist contains U0 -> silence(800ms) -> U2 seamlessly!
    expect(fakePlayer.queue.length, 3);
    expect(fakePlayer.queue[0].tag.utteranceIndex, 0);
    expect(fakePlayer.queue[1].tag.utteranceIndex, 1);
    expect(fakePlayer.queue[2].tag.utteranceIndex, 2);

    // Advance through queued items via real position stream.
    fakePlayer.emitPosition(segmentIndex: 1, positionMs: 0);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    fakePlayer.emitPosition(segmentIndex: 2, positionMs: 500);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    fakePlayer.emitPosition(segmentIndex: 2, positionMs: 2000, completed: true);
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(finishedCount, 1);
    expect(ranges, [(0, 0), (0, 0), (1, 1)]);

    // Second run: archive exists -> replays directly from chapter.wav with zero TTS!
    clearInteractions(mockSpeech);
    await coordinator.startChapterPlayback(
      bookId: 'b1',
      chapterId: 'c1',
      startSentenceOrder: 0,
      speed: 1.0,
    );
    expect(fakePlayer.queue.length, 1);
    expect(fakePlayer.queue.first.tag.isArchive, isTrue);
    verifyNever(
      mockSpeech.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    );
    await coordinator.dispose();
  });

  test(
    'supports true pause/resume and hybrid intra-utterance seekRelativeMs',
    () async {
      when(mockSpeech.getStatus())
          .thenAnswer((_) async => _status(EnginePhase.ready));
      when(
        mockSpeech.synthesizeToWav(
          text: anyNamed('text'),
          cacheWavPath: anyNamed('cacheWavPath'),
          trailingPauseMs: anyNamed('trailingPauseMs'),
        ),
      ).thenAnswer((inv) async {
        final path = inv.namedArguments[#cacheWavPath] as String;
        await File(path).parent.create(recursive: true);
        await File(path).writeAsBytes(List<int>.filled(48, 4));
        return rust_api.WavCacheInfo(
          filePath: path,
          durationMs: BigInt.from(10000),
          sizeBytes: BigInt.from(48),
        );
      });

      final positions = <int>[];
      final coordinator = ChapterPlaybackCoordinator(
        speechService: mockSpeech,
        audioPlayer: fakePlayer,
        repository: repo,
        cacheManager: cache,
        onPositionSecondsChanged: positions.add,
      );

      await coordinator.startChapterPlayback(
        bookId: 'b1',
        chapterId: 'c1',
        startSentenceOrder: 0,
        speed: 1.0,
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));

      // Simulate playing 4000ms into U0 (total U0 duration 10000ms).
      fakePlayer.emitPosition(segmentIndex: 0, positionMs: 4000);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(positions.last, 4);

      // Pause preserves queue and does not stop backend; resume calls play().
      await coordinator.pause();
      expect(coordinator.isPaused, isTrue);
      expect(fakePlayer.pauseCount, 1);
      final stopBeforeResume = fakePlayer.stopCount;

      expect(await coordinator.resume(), isTrue);
      expect(coordinator.isPaused, isFalse);
      expect(fakePlayer.stopCount, stopBeforeResume);
      expect(fakePlayer.playCount, 2);

      // Seek +8000ms from 4000ms -> 12000ms (which falls inside queued U2 at 12000 - 10800 = 1200ms).
      await coordinator.seekRelativeMs(deltaMs: 8000, resumePlayback: true);
      expect(fakePlayer.seekCalls.last, (2, 1200));

      // Absolute seekToChapterMs back into U0 at 2500ms.
      await coordinator.seekToChapterMs(targetMs: 2500, resumePlayback: true);
      expect(fakePlayer.seekCalls.last, (0, 2500));

      await coordinator.dispose();
    },
  );

  test('PlayerController true pause/resume & skips next-chapter warmup on endOfChapter', () async {
    await db
        .into(db.paragraphs)
        .insert(
          ParagraphsCompanion.insert(
            id: 'p2',
            chapterId: 'c2',
            orderIndex: 0,
            kind: 'body',
          ),
        );
    await db
        .into(db.sentences)
        .insert(
          SentencesCompanion.insert(
            id: 's2_0',
            chapterId: 'c2',
            paragraphId: 'p2',
            orderIndex: 0,
            displayText: 'Ch 2 Sentence 0.',
          ),
        );
    final sig = const UtterancePackingConfig().signature;
    await db
        .into(db.ttsUtterances)
        .insert(
          TtsUtterancesCompanion.insert(
            id: 'c2_u_0',
            chapterId: 'c2',
            orderIndex: 0,
            firstSentenceOrder: 0,
            lastSentenceOrder: 0,
            configSignature: sig,
            speechText: 'Ch 2 Sentence 0.',
            pauseMs: const Value(0),
            isSpeakable: const Value(true),
          ),
        );

    when(mockSpeech.getStatus())
        .thenAnswer((_) async => _status(EnginePhase.ready));
    when(
      mockSpeech.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    ).thenAnswer((inv) async {
      final path = inv.namedArguments[#cacheWavPath] as String;
      await File(path).parent.create(recursive: true);
      await File(path).writeAsBytes(List<int>.filled(48, 4));
      return rust_api.WavCacheInfo(
        filePath: path,
        durationMs: BigInt.from(1500),
        sizeBytes: BigInt.from(48),
      );
    });

    final book = Audiobook(
      id: 'b1',
      title: 'Book 1',
      author: 'Author',
      language: 'VI',
      coverColor: const Color(0xFF334455),
      chapters: [
        Chapter(id: 'c1', title: 'Ch 1', sentences: []),
        Chapter(id: 'c2', title: 'Ch 2', sentences: []),
      ],
    );

    final player = PlayerController(
      initialBook: book,
      repository: repo,
      speechService: mockSpeech,
      cacheManager: cache,
      audioPlayer: fakePlayer,
    );
    expect(player.hasPreviousChapter, isFalse);
    expect(player.hasNextChapter, isTrue);

    player.setSleepTimer(kSleepTimerEndOfChapter);
    player.togglePlayPause();
    await Future<void>.delayed(const Duration(milliseconds: 120));

    // Never synthesized Ch 2 utterance 0 because end-of-chapter sleep timer was active.
    verifyNever(
      mockSpeech.synthesizeToWav(
        text: 'Ch 2 Sentence 0.',
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    );
    expect(player.bufferedSecondsInChapter, greaterThan(0));

    // True pause/resume via PlayerController.
    player.togglePlayPause();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(player.isPlaying, isFalse);
    expect(fakePlayer.pauseCount, 1);

    player.togglePlayPause();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(player.isPlaying, isTrue);
    expect(fakePlayer.playCount, 2);

    // Completing final segment stops playback instead of advancing to Ch 2.
    fakePlayer.emitPosition(segmentIndex: 2, positionMs: 1500, completed: true);
    await Future<void>.delayed(const Duration(milliseconds: 60));

    expect(player.isPlaying, isFalse);
    expect(player.chapterIndex, 0);
    expect(player.sleepTimerMinutes, isNull);
    player.dispose();
  });

  test('6+ utterance mid-chapter playback bounds lookahead to N=2 and slides cleanly past segment 2', () async {
    final sig = const UtterancePackingConfig().signature;
    await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            id: 'c_long',
            bookId: 'b1',
            orderIndex: 2,
            title: 'Ch Long',
          ),
        );
    await db
        .into(db.paragraphs)
        .insert(
          ParagraphsCompanion.insert(
            id: 'p_long',
            chapterId: 'c_long',
            orderIndex: 0,
            kind: 'body',
          ),
        );
    for (var i = 0; i < 7; i++) {
      await db
          .into(db.sentences)
          .insert(
            SentencesCompanion.insert(
              id: 'sl_$i',
              chapterId: 'c_long',
              paragraphId: 'p_long',
              orderIndex: i,
              displayText: 'Long sentence $i.',
            ),
          );
      await db
          .into(db.ttsUtterances)
          .insert(
            TtsUtterancesCompanion.insert(
              id: 'c_long_u_$i',
              chapterId: 'c_long',
              orderIndex: i,
              firstSentenceOrder: i,
              lastSentenceOrder: i,
              configSignature: sig,
              speechText: 'Long sentence $i.',
              pauseMs: const Value(200),
              isSpeakable: const Value(true),
            ),
          );
    }

    when(mockSpeech.getStatus())
        .thenAnswer((_) async => _status(EnginePhase.ready));
    when(
      mockSpeech.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    ).thenAnswer((inv) async {
      final path = inv.namedArguments[#cacheWavPath] as String;
      await File(path).parent.create(recursive: true);
      await File(path).writeAsBytes(List<int>.filled(44, 3));
      return rust_api.WavCacheInfo(
        filePath: path,
        durationMs: BigInt.from(900),
        sizeBytes: BigInt.from(44),
      );
    });
    final synthCalls = <String>[];
    when(
      mockSpeech.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    ).thenAnswer((inv) async {
      final text = inv.namedArguments[#text] as String;
      final path = inv.namedArguments[#cacheWavPath] as String;
      synthCalls.add(text);
      await File(path).parent.create(recursive: true);
      await File(path).writeAsBytes(List<int>.filled(48, 4));
      return rust_api.WavCacheInfo(
        filePath: path,
        durationMs: BigInt.from(10000),
        sizeBytes: BigInt.from(48),
      );
    });

    var finished = 0;
    final coordinator = ChapterPlaybackCoordinator(
      speechService: mockSpeech,
      audioPlayer: fakePlayer,
      repository: repo,
      cacheManager: cache,
      onChapterFinished: () async => finished++,
    );

    // Start at mid-chapter utterance U2 -> should synthesize U2 and bounded N=2 lookahead [U3, U4].
    await coordinator.startChapterPlayback(
      bookId: 'b1',
      chapterId: 'c_long',
      startSentenceOrder: 2,
      speed: 1.0,
    );
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(synthCalls, [
      'Long sentence 2.',
      'Long sentence 3.',
      'Long sentence 4.',
      'Long sentence 5.',
      'Long sentence 6.',
    ]);
    expect(fakePlayer.queue.map((q) => q.tag.utteranceIndex).toList(), [
      2,
      3,
      4,
      5,
      6,
    ]);

    // Advance position through U3 -> U4 -> U5 -> U6 -> completed.
    fakePlayer.emitPosition(segmentIndex: 1, positionMs: 100);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    fakePlayer.emitPosition(segmentIndex: 2, positionMs: 100);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    fakePlayer.emitPosition(segmentIndex: 3, positionMs: 100);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    fakePlayer.emitPosition(segmentIndex: 4, positionMs: 1500, completed: true);
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(synthCalls, [
      'Long sentence 2.',
      'Long sentence 3.',
      'Long sentence 4.',
      'Long sentence 5.',
      'Long sentence 6.',
    ]);
    expect(fakePlayer.queue.map((q) => q.tag.utteranceIndex).toList(), [
      2,
      3,
      4,
      5,
      6,
    ]);
    expect(finished, 1);
    await coordinator.dispose();
  });

  test('next-chapter warmup completes near chapter end and transitions without self-deadlock', () async {
    await db
        .into(db.paragraphs)
        .insert(
          ParagraphsCompanion.insert(
            id: 'p2',
            chapterId: 'c2',
            orderIndex: 0,
            kind: 'body',
          ),
        );
    await db
        .into(db.sentences)
        .insert(
          SentencesCompanion.insert(
            id: 's2_0',
            chapterId: 'c2',
            paragraphId: 'p2',
            orderIndex: 0,
            displayText: 'Ch 2 Sentence 0.',
          ),
        );
    final sig = const UtterancePackingConfig().signature;
    await db
        .into(db.ttsUtterances)
        .insert(
          TtsUtterancesCompanion.insert(
            id: 'c2_u_0',
            chapterId: 'c2',
            orderIndex: 0,
            firstSentenceOrder: 0,
            lastSentenceOrder: 0,
            configSignature: sig,
            speechText: 'Ch 2 Sentence 0.',
            pauseMs: const Value(0),
            isSpeakable: const Value(true),
          ),
        );

    when(mockSpeech.getStatus())
        .thenAnswer((_) async => _status(EnginePhase.ready));
    when(
      mockSpeech.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    ).thenAnswer((inv) async {
      final path = inv.namedArguments[#cacheWavPath] as String;
      await File(path).parent.create(recursive: true);
      await File(path).writeAsBytes(List<int>.filled(44, 3));
      return rust_api.WavCacheInfo(
        filePath: path,
        durationMs: BigInt.from(900),
        sizeBytes: BigInt.from(44),
      );
    });
    final synthTexts = <String>[];
    when(
      mockSpeech.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    ).thenAnswer((inv) async {
      final text = inv.namedArguments[#text] as String;
      final path = inv.namedArguments[#cacheWavPath] as String;
      synthTexts.add(text);
      await File(path).parent.create(recursive: true);
      await File(path).writeAsBytes(List<int>.filled(48, 4));
      return rust_api.WavCacheInfo(
        filePath: path,
        durationMs: BigInt.from(1200),
        sizeBytes: BigInt.from(48),
      );
    });

    var activeChapter = 'c1';
    final coordinator = ChapterPlaybackCoordinator(
      speechService: mockSpeech,
      audioPlayer: fakePlayer,
      repository: repo,
      cacheManager: cache,
      nextChapterIdProvider: () => activeChapter == 'c1' ? 'c2' : null,
    );

    await coordinator.startChapterPlayback(
      bookId: 'b1',
      chapterId: 'c1',
      startSentenceOrder: 0,
      speed: 1.0,
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));

    // c1 only has 1 speakable ahead (U2 < lookaheadCount 2), so c2_u_0 warms up automatically.
    expect(synthTexts, ['Sentence 0.', 'Sentence 1.', 'Ch 2 Sentence 0.']);

    // Transition immediately to c2 (must not deadlock and must hit cache for c2_u_0).
    activeChapter = 'c2';
    await coordinator.startChapterPlayback(
      bookId: 'b1',
      chapterId: 'c2',
      startSentenceOrder: 0,
      speed: 1.0,
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(fakePlayer.queue, hasLength(1));
    expect(fakePlayer.queue.first.tag.segmentId, 'c2_u_0');
    expect(synthTexts, ['Sentence 0.', 'Sentence 1.', 'Ch 2 Sentence 0.']);
    await coordinator.dispose();
  });

  test('recovers cleanly from tail stall when active utterance ends before next finishes synthesizing', () async {
    when(mockSpeech.getStatus())
        .thenAnswer((_) async => _status(EnginePhase.ready));
    when(
      mockSpeech.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    ).thenAnswer((inv) async {
      final path = inv.namedArguments[#cacheWavPath] as String;
      await File(path).parent.create(recursive: true);
      await File(path).writeAsBytes(List<int>.filled(44, 3));
      return rust_api.WavCacheInfo(
        filePath: path,
        durationMs: BigInt.from(900),
        sizeBytes: BigInt.from(44),
      );
    });
    final u2Gate = Completer<rust_api.WavCacheInfo?>();
    when(
      mockSpeech.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    ).thenAnswer((inv) async {
      final text = inv.namedArguments[#text] as String;
      final path = inv.namedArguments[#cacheWavPath] as String;
      await File(path).parent.create(recursive: true);
      await File(path).writeAsBytes(List<int>.filled(48, 4));
      if (text == 'Sentence 1.') {
        final info = await u2Gate.future;
        return info;
      }
      return rust_api.WavCacheInfo(
        filePath: path,
        durationMs: BigInt.from(1000),
        sizeBytes: BigInt.from(48),
      );
    });

    final bufferingStates = <bool>[];
    var finished = 0;
    final coordinator = ChapterPlaybackCoordinator(
      speechService: mockSpeech,
      audioPlayer: fakePlayer,
      repository: repo,
      cacheManager: cache,
      onBufferingChanged: (_, isBuf) => bufferingStates.add(isBuf),
      onChapterFinished: () async => finished++,
    );

    await coordinator.startChapterPlayback(
      bookId: 'b1',
      chapterId: 'c1',
      startSentenceOrder: 0,
      speed: 1.0,
    );
    await Future<void>.delayed(const Duration(milliseconds: 60));

    // U0 and silence U1 are queued, while U2 ('Sentence 1.') is still synthesizing.
    expect(fakePlayer.queue.map((q) => q.tag.utteranceIndex), [0, 1]);

    // Silence U1 completes before U2 finishes -> coordinator enters buffering stall state.
    fakePlayer.emitPosition(segmentIndex: 1, positionMs: 800, completed: true);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(finished, 0);
    expect(bufferingStates.last, isTrue);

    // Now U2 finishes caching: coordinator appends U2, clears buffering, seeks & resumes U2.
    final u2Path = await cache.buildUtteranceWavPath(
      bookId: 'b1',
      chapterId: 'c1',
      utteranceId: 'c1_u_2',
      voiceId: 'ngoc_huyen',
      packingSignature: const UtterancePackingConfig().signature,
    );
    await File(u2Path).parent.create(recursive: true);
    await File(u2Path).writeAsBytes(List<int>.filled(48, 4));
    u2Gate.complete(
      rust_api.WavCacheInfo(
        filePath: u2Path,
        durationMs: BigInt.from(1200),
        sizeBytes: BigInt.from(48),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(fakePlayer.queue.map((q) => q.tag.utteranceIndex), [0, 1, 2]);
    expect(fakePlayer.seekCalls.last, (2, 0));
    expect(fakePlayer.isPlaying, isTrue);
    expect(bufferingStates.last, isFalse);

    await coordinator.dispose();
  });

  test('retries transient prefetch error once and skips permanent error without stalling queue', () async {
    final sig = const UtterancePackingConfig().signature;
    await db
        .into(db.sentences)
        .insert(
          SentencesCompanion.insert(
            id: 's2',
            chapterId: 'c1',
            paragraphId: 'p1',
            orderIndex: 2,
            displayText: 'Sentence 2.',
          ),
        );
    await db
        .into(db.sentences)
        .insert(
          SentencesCompanion.insert(
            id: 's3',
            chapterId: 'c1',
            paragraphId: 'p1',
            orderIndex: 3,
            displayText: 'Sentence 3.',
          ),
        );
    await db
        .into(db.ttsUtterances)
        .insert(
          TtsUtterancesCompanion.insert(
            id: 'c1_u_3',
            chapterId: 'c1',
            orderIndex: 3,
            firstSentenceOrder: 2,
            lastSentenceOrder: 2,
            configSignature: sig,
            speechText: 'Sentence 2.',
            pauseMs: const Value(0),
            isSpeakable: const Value(true),
          ),
        );
    await db
        .into(db.ttsUtterances)
        .insert(
          TtsUtterancesCompanion.insert(
            id: 'c1_u_4',
            chapterId: 'c1',
            orderIndex: 4,
            firstSentenceOrder: 3,
            lastSentenceOrder: 3,
            configSignature: sig,
            speechText: 'Sentence 3.',
            pauseMs: const Value(0),
            isSpeakable: const Value(true),
          ),
        );

    when(mockSpeech.getStatus())
        .thenAnswer((_) async => _status(EnginePhase.ready));
    when(
      mockSpeech.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    ).thenAnswer((inv) async {
      final path = inv.namedArguments[#cacheWavPath] as String;
      await File(path).parent.create(recursive: true);
      await File(path).writeAsBytes(List<int>.filled(44, 3));
      return rust_api.WavCacheInfo(
        filePath: path,
        durationMs: BigInt.from(900),
        sizeBytes: BigInt.from(44),
      );
    });
    var sentence1Attempts = 0;
    when(
      mockSpeech.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    ).thenAnswer((inv) async {
      final text = inv.namedArguments[#text] as String;
      final path = inv.namedArguments[#cacheWavPath] as String;
      if (text == 'Sentence 1.') {
        sentence1Attempts++;
        if (sentence1Attempts == 1) {
          throw StateError('Synthesis already in progress');
        }
      }
      if (text == 'Sentence 2.') {
        throw StateError('Permanent phoneme error');
      }
      await File(path).parent.create(recursive: true);
      await File(path).writeAsBytes(List<int>.filled(48, 4));
      return rust_api.WavCacheInfo(
        filePath: path,
        durationMs: BigInt.from(1100),
        sizeBytes: BigInt.from(48),
      );
    });

    final coordinator = ChapterPlaybackCoordinator(
      speechService: mockSpeech,
      audioPlayer: fakePlayer,
      repository: repo,
      cacheManager: cache,
    );

    await coordinator.startChapterPlayback(
      bookId: 'b1',
      chapterId: 'c1',
      startSentenceOrder: 0,
      speed: 1.0,
    );
    await Future<void>.delayed(const Duration(milliseconds: 220));

    // Sentence 1 retried and succeeded; Sentence 2 permanently failed & skipped;
    // advance to U2 so lookahead reaches U4 ('Sentence 3.').
    fakePlayer.emitPosition(segmentIndex: 2, positionMs: 50);
    await Future<void>.delayed(const Duration(milliseconds: 120));

    expect(sentence1Attempts, 2);
    expect(fakePlayer.queue.map((q) => q.tag.utteranceIndex), [0, 1, 2, 4]);
    await coordinator.dispose();
  });

  test('uses adaptive lookahead N=4 when 0.85 <= avgRtf < 1.30 and pre-renders chapter archive when avgRtf >= 1.30', () async {
    final tracker = EngineTelemetryTracker(
      initialTotalSynthMs: 1000,
      initialTotalAudioMs: 1000,
      initialSampleCount: 1,
    );
    expect(tracker.effectiveLookaheadCount, 4);
    expect(tracker.shouldPrerenderChapter, isFalse);

    // Bump avgRtf >= 1.30 -> pre-render full chapter archive before playing
    tracker.recordSynthesis(synthMs: 2000, audioMs: 1000);
    expect(tracker.shouldPrerenderChapter, isTrue);

    when(mockSpeech.getStatus())
        .thenAnswer((_) async => _status(EnginePhase.ready));
    when(
      mockSpeech.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    ).thenAnswer((inv) async {
      final path = inv.namedArguments[#cacheWavPath] as String;
      await File(path).parent.create(recursive: true);
      await File(path).writeAsBytes(List<int>.filled(44, 3));
      return rust_api.WavCacheInfo(
        filePath: path,
        durationMs: BigInt.from(900),
        sizeBytes: BigInt.from(44),
      );
    });

    final progressEvents = <(int done, int total)>[];
    final coordinator = ChapterPlaybackCoordinator(
      speechService: mockSpeech,
      audioPlayer: fakePlayer,
      repository: repo,
      cacheManager: cache,
      telemetryTracker: tracker,
      onPrerenderProgress: (done, total) => progressEvents.add((done, total)),
    );

    await coordinator.startChapterPlayback(
      bookId: 'b1',
      chapterId: 'c1',
      startSentenceOrder: 0,
      speed: 1.0,
    );
    await Future<void>.delayed(const Duration(milliseconds: 220));

    // Assembled chapter archive is queued as a single archive AudioQueueItem.
    expect(fakePlayer.queue.length, 1);
    expect(fakePlayer.queue.first.tag.utteranceIndex, 0);
    expect(progressEvents, isNotEmpty);
    expect(progressEvents.last.$1, progressEvents.last.$2);
    await coordinator.dispose();
  });

  test(
    'PreRenderQueueController enqueues, pauses, resumes, and cancels chapters',
    () async {
      when(mockSpeech.getStatus())
          .thenAnswer((_) async => _status(EnginePhase.ready));
      final firstSynthStarted = Completer<void>();
      final allowFirstSynthFinish = Completer<void>();

      when(
        mockSpeech.synthesizeToWav(
          text: anyNamed('text'),
          cacheWavPath: anyNamed('cacheWavPath'),
          trailingPauseMs: anyNamed('trailingPauseMs'),
        ),
      ).thenAnswer((inv) async {
        final path = inv.namedArguments[#cacheWavPath] as String;
        if (!firstSynthStarted.isCompleted) {
          firstSynthStarted.complete();
          await allowFirstSynthFinish.future;
        }
        await File(path).parent.create(recursive: true);
        await File(path).writeAsBytes(List<int>.filled(44, 2));
        return rust_api.WavCacheInfo(
          filePath: path,
          durationMs: BigInt.from(900),
          sizeBytes: BigInt.from(44),
        );
      });

      final queueController = PreRenderQueueController(
        speechService: mockSpeech,
        repository: repo,
        cacheManager: cache,
      );
      const ch1 = Chapter(id: 'c1', title: 'Ch 1', sentences: []);
      const ch2 = Chapter(id: 'c2', title: 'Ch 2', sentences: []);
      const book = Audiobook(
        id: 'b1',
        title: 'Book 1',
        author: 'Author',
        language: 'vi',
        coverColor: Color(0xFF334455),
        chapters: [ch1, ch2],
      );

      final runFuture = queueController.enqueueChapters(
        book: book,
        chapters: const [ch1, ch2],
      );
      await firstSynthStarted.future;
      expect(queueController.isActive, isTrue);
      expect(queueController.totalChapters, 2);

      queueController.pause();
      expect(queueController.isPaused, isTrue);

      allowFirstSynthFinish.complete();
      await runFuture;

      final resumeFuture = queueController.resume();
      expect(queueController.isPaused, isFalse);
      await resumeFuture;

      queueController.cancel();
      expect(queueController.isActive, isFalse);
      queueController.dispose();
    },
  );

  test('plays partially cached chapter alongside active PreRenderQueueController, deduplicates in-flight utterance, and protects fragments until stop', () async {
    final sig = const UtterancePackingConfig().signature;
    await db
        .into(db.paragraphs)
        .insert(
          ParagraphsCompanion.insert(
            id: 'p2',
            chapterId: 'c2',
            orderIndex: 0,
            kind: 'body',
          ),
        );
    for (var i = 0; i < 4; i++) {
      await db
          .into(db.sentences)
          .insert(
            SentencesCompanion.insert(
              id: 'c2_s$i',
              chapterId: 'c2',
              paragraphId: 'p2',
              orderIndex: i,
              displayText: 'Ch2 Sentence $i.',
            ),
          );
      await db
          .into(db.ttsUtterances)
          .insert(
            TtsUtterancesCompanion.insert(
              id: 'c2_u_$i',
              chapterId: 'c2',
              orderIndex: i,
              firstSentenceOrder: i,
              lastSentenceOrder: i,
              configSignature: sig,
              speechText: 'Ch2 Sentence $i.',
              pauseMs: const Value(0),
              isSpeakable: const Value(true),
            ),
          );
    }

    // Pre-populate c2_u_0 and c2_u_1 in cache (like 14 cached segments).
    final u0Path = await cache.buildUtteranceWavPath(
      bookId: 'b1',
      chapterId: 'c2',
      utteranceId: 'c2_u_0',
      voiceId: 'ngoc_huyen',
      packingSignature: sig,
    );
    final u1Path = await cache.buildUtteranceWavPath(
      bookId: 'b1',
      chapterId: 'c2',
      utteranceId: 'c2_u_1',
      voiceId: 'ngoc_huyen',
      packingSignature: sig,
    );
    await File(u0Path).writeAsBytes(List<int>.filled(44, 1));
    await File(u1Path).writeAsBytes(List<int>.filled(44, 2));
    await cache.recordUtteranceCache(
      bookId: 'b1',
      chapterId: 'c2',
      utteranceId: 'c2_u_0',
      voiceId: 'ngoc_huyen',
      packingSignature: sig,
      filePath: u0Path,
      durationMs: 1000,
      sizeBytes: 44,
      pinned: true,
    );
    await cache.recordUtteranceCache(
      bookId: 'b1',
      chapterId: 'c2',
      utteranceId: 'c2_u_1',
      voiceId: 'ngoc_huyen',
      packingSignature: sig,
      filePath: u1Path,
      durationMs: 1000,
      sizeBytes: 44,
      pinned: true,
    );

    when(mockSpeech.getStatus())
        .thenAnswer((_) async => _status(EnginePhase.ready));
    final u2Started = Completer<void>();
    final allowU2Finish = Completer<void>();
    var u2SynthCount = 0;

    when(
      mockSpeech.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    ).thenAnswer((inv) async {
      final text = inv.namedArguments[#text] as String;
      final path = inv.namedArguments[#cacheWavPath] as String;
      if (text == 'Ch2 Sentence 2.') {
        u2SynthCount++;
        if (!u2Started.isCompleted) u2Started.complete();
        await allowU2Finish.future;
      }
      await File(path).parent.create(recursive: true);
      await File(path).writeAsBytes(List<int>.filled(44, 3));
      return rust_api.WavCacheInfo(
        filePath: path,
        durationMs: BigInt.from(900),
        sizeBytes: BigInt.from(44),
      );
    });

    final sharedScheduler = SynthesisScheduler(
      speechService: mockSpeech,
      cacheManager: cache,
    );
    final queueController = PreRenderQueueController(
      speechService: mockSpeech,
      repository: repo,
      cacheManager: cache,
      synthesisScheduler: sharedScheduler,
    );
    final coordinator = ChapterPlaybackCoordinator(
      speechService: mockSpeech,
      audioPlayer: fakePlayer,
      repository: repo,
      cacheManager: cache,
      synthesisScheduler: sharedScheduler,
    );

    const ch2 = Chapter(id: 'c2', title: 'Ch 2', sentences: []);
    const book = Audiobook(
      id: 'b1',
      title: 'Book 1',
      author: 'Author',
      language: 'vi',
      coverColor: Color(0xFF334455),
      chapters: [ch2],
    );

    // Start background pre-render on c2; pauses on c2_u_2.
    final queueFuture = queueController.enqueueChapters(
      book: book,
      chapters: const [ch2],
    );
    await u2Started.future;

    // Start live playback on c2 while c2_u_2 is synthesizing in background.
    await coordinator.startChapterPlayback(
      bookId: 'b1',
      chapterId: 'c2',
      startSentenceOrder: 0,
      speed: 1.0,
    );
    await Future<void>.delayed(const Duration(milliseconds: 60));

    // Blind global cancelSynthesis was NOT called; c2_u_0 & c2_u_1 play immediately.
    verifyNever(mockSpeech.cancelSynthesis());
    expect(fakePlayer.queue.map((q) => q.tag.utteranceIndex), [0, 1]);

    // Let c2_u_2 and c2_u_3 finish -> archive assembles while Path B is active.
    allowU2Finish.complete();
    await queueFuture;
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(queueController.errorMessage, isNull);
    expect(u2SynthCount, 1);
    // Fragments are still on disk because Path B is actively playing c2!
    expect(File(u0Path).existsSync(), isTrue);
    expect(File(u1Path).existsSync(), isTrue);

    // Stopping playback releases protection and cleans up redundant fragments.
    await coordinator.stop();
    expect(File(u0Path).existsSync(), isFalse);
    expect(File(u1Path).existsSync(), isFalse);
    final archive = await cache.lookupChapterArchive(
      chapterId: 'c2',
      voiceId: 'ngoc_huyen',
      packingSignature: sig,
    );
    expect(archive, isNotNull);

    await coordinator.dispose();
    queueController.dispose();
    sharedScheduler.dispose();
  });

  test('slow-device Option 2 reuses cached utterances and reports cached starting progress', () async {
    final sig = const UtterancePackingConfig().signature;
    await db
        .into(db.paragraphs)
        .insert(
          ParagraphsCompanion.insert(
            id: 'p2_opt2',
            chapterId: 'c2',
            orderIndex: 0,
            kind: 'body',
          ),
        );
    for (var i = 0; i < 3; i++) {
      await db
          .into(db.sentences)
          .insert(
            SentencesCompanion.insert(
              id: 'c2_opt2_s$i',
              chapterId: 'c2',
              paragraphId: 'p2_opt2',
              orderIndex: i,
              displayText: 'Opt2 Sentence $i.',
            ),
          );
      await db
          .into(db.ttsUtterances)
          .insert(
            TtsUtterancesCompanion.insert(
              id: 'c2_u_$i',
              chapterId: 'c2',
              orderIndex: i,
              firstSentenceOrder: i,
              lastSentenceOrder: i,
              configSignature: sig,
              speechText: 'Opt2 Sentence $i.',
              pauseMs: const Value(0),
              isSpeakable: const Value(true),
            ),
          );
    }

    // Cache c2_u_0 beforehand.
    final u0Path = await cache.buildUtteranceWavPath(
      bookId: 'b1',
      chapterId: 'c2',
      utteranceId: 'c2_u_0',
      voiceId: 'ngoc_huyen',
      packingSignature: sig,
    );
    await File(u0Path).writeAsBytes(List<int>.filled(44, 7));
    await cache.recordUtteranceCache(
      bookId: 'b1',
      chapterId: 'c2',
      utteranceId: 'c2_u_0',
      voiceId: 'ngoc_huyen',
      packingSignature: sig,
      filePath: u0Path,
      durationMs: 1000,
      sizeBytes: 44,
      pinned: true,
    );

    when(mockSpeech.getStatus())
        .thenAnswer((_) async => _status(EnginePhase.ready));
    final synthTexts = <String>[];
    when(
      mockSpeech.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    ).thenAnswer((inv) async {
      synthTexts.add(inv.namedArguments[#text] as String);
      final path = inv.namedArguments[#cacheWavPath] as String;
      await File(path).parent.create(recursive: true);
      await File(path).writeAsBytes(List<int>.filled(44, 8));
      return rust_api.WavCacheInfo(
        filePath: path,
        durationMs: BigInt.from(800),
        sizeBytes: BigInt.from(44),
      );
    });

    final tracker = EngineTelemetryTracker(
      initialTotalSynthMs: 1500,
      initialTotalAudioMs: 1000,
      initialSampleCount: 1,
    );
    expect(tracker.shouldPrerenderChapter, isTrue);

    final sharedScheduler = SynthesisScheduler(
      speechService: mockSpeech,
      cacheManager: cache,
      telemetryTracker: tracker,
    );
    final progress = <(int, int)>[];
    final coordinator = ChapterPlaybackCoordinator(
      speechService: mockSpeech,
      audioPlayer: fakePlayer,
      repository: repo,
      cacheManager: cache,
      telemetryTracker: tracker,
      synthesisScheduler: sharedScheduler,
      onPrerenderProgress: (done, total) => progress.add((done, total)),
    );

    await coordinator.startChapterPlayback(
      bookId: 'b1',
      chapterId: 'c2',
      startSentenceOrder: 0,
      speed: 1.0,
    );
    await Future<void>.delayed(const Duration(milliseconds: 120));

    // Progress started at 1/3 (reusing c2_u_0), synthesized only 1 & 2, queued archive.
    expect(progress, [(1, 3), (2, 3), (3, 3), (0, 0)]);
    expect(synthTexts, ['Opt2 Sentence 1.', 'Opt2 Sentence 2.']);
    expect(fakePlayer.queue.length, 1);

    await coordinator.dispose();
    sharedScheduler.dispose();
    tracker.dispose();
  });

  test('PlayerController.chapterDurationSeconds tracks actual synthesized duration from coordinator', () async {
    await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            id: 'c_dur',
            bookId: 'b1',
            orderIndex: 99,
            title: 'Ch Dur',
            totalDurationSeconds: const Value(20),
          ),
        );
    await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            id: 'c_dur2',
            bookId: 'b1',
            orderIndex: 100,
            title: 'Ch Dur 2',
            totalDurationSeconds: const Value(15),
          ),
        );
    await db
        .into(db.paragraphs)
        .insert(
          ParagraphsCompanion.insert(
            id: 'p_dur',
            chapterId: 'c_dur',
            orderIndex: 0,
            kind: 'body',
          ),
        );
    await db
        .into(db.sentences)
        .insert(
          SentencesCompanion.insert(
            id: 's_dur_0',
            chapterId: 'c_dur',
            paragraphId: 'p_dur',
            orderIndex: 0,
            displayText: 'Short real audio.',
            durationSeconds: const Value(20),
          ),
        );
    final sig = const UtterancePackingConfig().signature;
    await db
        .into(db.ttsUtterances)
        .insert(
          TtsUtterancesCompanion.insert(
            id: 'c_dur_u_0',
            chapterId: 'c_dur',
            orderIndex: 0,
            firstSentenceOrder: 0,
            lastSentenceOrder: 0,
            configSignature: sig,
            speechText: 'Short real audio.',
            pauseMs: const Value(0),
            isSpeakable: const Value(true),
          ),
        );

    when(mockSpeech.getStatus())
        .thenAnswer((_) async => _status(EnginePhase.ready));
    when(
      mockSpeech.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    ).thenAnswer((inv) async {
      final path = inv.namedArguments[#cacheWavPath] as String;
      await File(path).parent.create(recursive: true);
      await File(path).writeAsBytes(List<int>.filled(44, 9));
      return rust_api.WavCacheInfo(
        filePath: path,
        durationMs: BigInt.from(3000),
        sizeBytes: BigInt.from(44),
      );
    });

    final book = Audiobook(
      id: 'b1',
      title: 'Book 1',
      author: 'Author',
      language: 'VI',
      coverColor: const Color(0xFF334455),
      chapters: const [
        Chapter(
          id: 'c_dur',
          title: 'Ch Dur',
          sentences: [],
          cachedDurationSeconds: 20,
        ),
        Chapter(
          id: 'c_dur2',
          title: 'Ch Dur 2',
          sentences: [],
          cachedDurationSeconds: 15,
        ),
      ],
    );

    final player = PlayerController(
      initialBook: book,
      repository: repo,
      speechService: mockSpeech,
      cacheManager: cache,
      audioPlayer: fakePlayer,
    );
    expect(player.chapterDurationSeconds, 20);

    player.togglePlayPause();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(player.chapterDurationSeconds, 3);

    // Switching chapter clears the previous chapter's duration override.
    player.selectChapter(1);
    expect(player.chapterDurationSeconds, 15);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    player.dispose();
  });

  group('Hybrid time-budgeted lookahead', () {
    Future<void> seedSpeakableChapter(
      String chapterId,
      int orderIndex,
      int count, {
      String prefix = 'Utterance',
    }) async {
      final sig = const UtterancePackingConfig().signature;
      await db
          .into(db.chapters)
          .insert(
            ChaptersCompanion.insert(
              id: chapterId,
              bookId: 'b1',
              orderIndex: orderIndex,
              title: 'Ch $chapterId',
            ),
          );
      await db
          .into(db.paragraphs)
          .insert(
            ParagraphsCompanion.insert(
              id: 'p_$chapterId',
              chapterId: chapterId,
              orderIndex: 0,
              kind: 'body',
            ),
          );
      for (var i = 0; i < count; i++) {
        await db
            .into(db.sentences)
            .insert(
              SentencesCompanion.insert(
                id: 's_${chapterId}_$i',
                chapterId: chapterId,
                paragraphId: 'p_$chapterId',
                orderIndex: i,
                displayText: '$prefix $i.',
              ),
            );
        await db
            .into(db.ttsUtterances)
            .insert(
              TtsUtterancesCompanion.insert(
                id: '${chapterId}_u_$i',
                chapterId: chapterId,
                orderIndex: i,
                firstSentenceOrder: i,
                lastSentenceOrder: i,
                configSignature: sig,
                speechText: '$prefix $i.',
                pauseMs: const Value(200),
                isSpeakable: const Value(true),
              ),
            );
      }
    }

    test(
      'short dialogue utterances expand lookahead up to maxUtterances=6',
      () async {
        await seedSpeakableChapter('c_short_dlg', 10, 10, prefix: 'Short');
        when(mockSpeech.getStatus())
            .thenAnswer((_) async => _status(EnginePhase.ready));
        final synthCalls = <String>[];
        when(
          mockSpeech.synthesizeToWav(
            text: anyNamed('text'),
            cacheWavPath: anyNamed('cacheWavPath'),
            trailingPauseMs: anyNamed('trailingPauseMs'),
          ),
        ).thenAnswer((inv) async {
          final text = inv.namedArguments[#text] as String;
          final path = inv.namedArguments[#cacheWavPath] as String;
          synthCalls.add(text);
          await File(path).parent.create(recursive: true);
          await File(path).writeAsBytes(List<int>.filled(44, 1));
          return rust_api.WavCacheInfo(
            filePath: path,
            durationMs: BigInt.from(2000),
            sizeBytes: BigInt.from(44),
          );
        });

        final coordinator = ChapterPlaybackCoordinator(
          speechService: mockSpeech,
          audioPlayer: fakePlayer,
          repository: repo,
          cacheManager: cache,
        );
        await coordinator.startChapterPlayback(
          bookId: 'b1',
          chapterId: 'c_short_dlg',
          startSentenceOrder: 0,
          speed: 1.0,
        );
        await Future<void>.delayed(const Duration(milliseconds: 250));

        // U0 + uncapped lookahead until 40s target (or chapter end)
        expect(synthCalls, [
          'Short 0.',
          'Short 1.',
          'Short 2.',
          'Short 3.',
          'Short 4.',
          'Short 5.',
          'Short 6.',
          'Short 7.',
          'Short 8.',
          'Short 9.',
        ]);
        await coordinator.dispose();
      },
    );

    test('long prose stops after minUtterances=2 and setSpeed wakes prefetch when headroom drops', () async {
      await seedSpeakableChapter('c_prose', 11, 6, prefix: 'Prose');
      when(mockSpeech.getStatus())
          .thenAnswer((_) async => _status(EnginePhase.ready));
      final synthCalls = <String>[];
      when(
        mockSpeech.synthesizeToWav(
          text: anyNamed('text'),
          cacheWavPath: anyNamed('cacheWavPath'),
          trailingPauseMs: anyNamed('trailingPauseMs'),
        ),
      ).thenAnswer((inv) async {
        final text = inv.namedArguments[#text] as String;
        final path = inv.namedArguments[#cacheWavPath] as String;
        synthCalls.add(text);
        await File(path).parent.create(recursive: true);
        await File(path).writeAsBytes(List<int>.filled(44, 2));
        return rust_api.WavCacheInfo(
          filePath: path,
          durationMs: BigInt.from(11000),
          sizeBytes: BigInt.from(44),
        );
      });

      final coordinator = ChapterPlaybackCoordinator(
        speechService: mockSpeech,
        audioPlayer: fakePlayer,
        repository: repo,
        cacheManager: cache,
      );
      await coordinator.startChapterPlayback(
        bookId: 'b1',
        chapterId: 'c_prose',
        startSentenceOrder: 0,
        speed: 1.0,
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));

      // 40s target buffers U1..U4 (44s >= 40s)
      expect(synthCalls, [
        'Prose 0.',
        'Prose 1.',
        'Prose 2.',
        'Prose 3.',
        'Prose 4.',
      ]);

      // Increasing speed to 1.8x reduces 44s -> 24.4s < 40s, waking prefetch for U5
      await coordinator.setSpeed(1.8);
      await Future<void>.delayed(const Duration(milliseconds: 220));
      expect(synthCalls, [
        'Prose 0.',
        'Prose 1.',
        'Prose 2.',
        'Prose 3.',
        'Prose 4.',
        'Prose 5.',
      ]);
      await coordinator.dispose();
    });

    test('deep-buffer avgRtf widens budget to (40s, 4, 8) while respecting sleep timer warmup suppression', () async {
      await seedSpeakableChapter('c_deep', 12, 10, prefix: 'Deep');
      await seedSpeakableChapter('c_deep_next', 13, 2, prefix: 'NextCh');
      when(mockSpeech.getStatus())
          .thenAnswer((_) async => _status(EnginePhase.ready));
      final synthCalls = <String>[];
      when(
        mockSpeech.synthesizeToWav(
          text: anyNamed('text'),
          cacheWavPath: anyNamed('cacheWavPath'),
          trailingPauseMs: anyNamed('trailingPauseMs'),
        ),
      ).thenAnswer((inv) async {
        final text = inv.namedArguments[#text] as String;
        final path = inv.namedArguments[#cacheWavPath] as String;
        synthCalls.add(text);
        await File(path).parent.create(recursive: true);
        await File(path).writeAsBytes(List<int>.filled(44, 3));
        return rust_api.WavCacheInfo(
          filePath: path,
          durationMs: BigInt.from(3000),
          sizeBytes: BigInt.from(44),
        );
      });

      final tracker = EngineTelemetryTracker(
        initialTotalSynthMs: 1000000,
        initialTotalAudioMs: 1000000,
        initialSampleCount: 500,
      );
      final coordinator = ChapterPlaybackCoordinator(
        speechService: mockSpeech,
        audioPlayer: fakePlayer,
        repository: repo,
        cacheManager: cache,
        telemetryTracker: tracker,
        nextChapterIdProvider: () => 'c_deep_next',
        shouldPrefetchNextChapter: () => false,
      );
      expect(
        coordinator.effectivePrefetchBudget,
        PrefetchBudget.localDeepBuffer,
      );

      await coordinator.startChapterPlayback(
        bookId: 'b1',
        chapterId: 'c_deep',
        startSentenceOrder: 0,
        speed: 1.0,
      );
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (synthCalls.length < 10 && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // U0 + uncapped lookahead [U1..U9] towards 40s
      expect(synthCalls, [
        'Deep 0.',
        'Deep 1.',
        'Deep 2.',
        'Deep 3.',
        'Deep 4.',
        'Deep 5.',
        'Deep 6.',
        'Deep 7.',
        'Deep 8.',
        'Deep 9.',
      ]);

      // Advance near end of chapter (U8) -> next-chapter warmup remains suppressed
      fakePlayer.emitPosition(segmentIndex: 8, positionMs: 100);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(synthCalls.any((t) => t.startsWith('NextCh')), isFalse);
      await coordinator.dispose();
    });
  });
}
