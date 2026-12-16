import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:http/http.dart' as http;
import 'package:mockito/mockito.dart';
import 'package:onas_app/controllers/chapter_playback_coordinator.dart';
import 'package:onas_app/controllers/player_controller.dart';
import 'package:onas_app/controllers/tts_controller.dart';
import 'package:onas_app/data/audio_cache_manager.dart';
import 'package:onas_app/data/audiobook_repository.dart';
import 'package:onas_app/data/onas_database.dart' hide Chapter;
import 'package:onas_app/epub/epub_isolate_parser.dart';
import 'package:onas_app/epub/utterance_packer.dart';
import 'package:onas_app/services/audio_player_backend.dart';
import 'package:onas_app/services/engine_telemetry_tracker.dart';
import 'package:onas_app/services/openai_remote_tts_client.dart';
import 'package:onas_app/services/speech_service.dart';
import 'package:onas_app/services/synthesis_scheduler.dart';

import 'tts_controller_test.mocks.dart';

class _FakeStreamBackend implements AudioPlayerBackend {
  final StreamController<PlaybackPositionSnapshot> _ctrl =
      StreamController<PlaybackPositionSnapshot>.broadcast();
  final List<AudioQueueItem> queue = <AudioQueueItem>[];
  final List<Uint8List> streamedPlayerChunks = <Uint8List>[];
  StreamSubscription<Uint8List>? _streamSub;
  PlaybackPositionSnapshot _snapshot = PlaybackPositionSnapshot.empty;

  @override
  Stream<PlaybackPositionSnapshot> get positionStream => _ctrl.stream;

  @override
  PlaybackPositionSnapshot get currentSnapshot => _snapshot;

  @override
  Future<void> setQueue(
    List<AudioQueueItem> items, {
    int initialIndex = 0,
    int initialPositionMs = 0,
    bool autoPlay = true,
  }) async {
    await _streamSub?.cancel();
    queue
      ..clear()
      ..addAll(items);
    if (items.isNotEmpty) {
      final first = items[initialIndex];
      final spec = first.pcmStream;
      if (spec != null) {
        _streamSub = spec.pcmStream.listen(streamedPlayerChunks.add);
      }
      _snapshot = PlaybackPositionSnapshot(
        segmentIndex: initialIndex,
        segmentTag: first.tag,
        positionMs: initialPositionMs,
        durationMs: 1000,
        isPlaying: autoPlay,
        isCompleted: false,
      );
      _ctrl.add(_snapshot);
    }
  }

  @override
  Future<void> appendQueueItem(AudioQueueItem item) async {
    queue.add(item);
  }

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> stop() async {
    await _streamSub?.cancel();
    _streamSub = null;
    _snapshot = PlaybackPositionSnapshot.empty;
    if (!_ctrl.isClosed) _ctrl.add(_snapshot);
  }

  @override
  Future<void> seek({int? segmentIndex, required int positionMs}) async {}

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> dispose() async {
    await _streamSub?.cancel();
    await _ctrl.close();
  }
}

class _FakeHttpStreamClient extends http.BaseClient {
  _FakeHttpStreamClient(this.onSpeech);

  final List<String> Function(String inputText) onSpeech;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = jsonDecode(utf8.decode(await request.finalize().toBytes()))
        as Map<String, dynamic>;
    final input = (body['input'] ?? '').toString();
    final chunks = onSpeech(input)
        .map((s) => Uint8List.fromList(utf8.encode(s)))
        .toList();
    // Emit valid even-byte PCM frames (2400 bytes = 50ms at 24kHz mono s16le).
    final pcmStream = Stream<List<int>>.fromIterable(
      chunks.map((c) => Uint8List(2400)..setRange(0, c.length, c)),
    );
    return http.StreamedResponse(pcmStream, 200);
  }
}

void main() {
  late OnasDatabase db;
  late AudiobookRepository repo;
  late Directory tempDir;
  late AudioCacheManager cacheManager;
  late MockSpeechEngineService mockSpeech;

  setUp(() async {
    db = OnasDatabase.inMemory();
    repo = AudiobookRepository(db);
    tempDir = await Directory.systemTemp.createTemp('onas_remote_coord_');
    cacheManager = AudioCacheManager(db, cacheRootProvider: () async => tempDir);
    mockSpeech = MockSpeechEngineService();

    when(mockSpeech.subscribeStatus()).thenAnswer((_) => const Stream.empty());
    when(mockSpeech.subscribeMetrics()).thenAnswer((_) => const Stream.empty());
    when(mockSpeech.getStatus()).thenAnswer(
      (_) async => const EngineStatus(
        phase: EnginePhase.uninitialized,
        threads: 4,
        buildVersion: '0.5.0',
        activeEngine: LocalTtsEngineKind.vieNeuV3Turbo,
        activeVoice: 'ngoc_huyen',
        sampleRate: 48000,
      ),
    );
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<(String bookId, String chapterId)> seedTwoUtteranceChapter() async {
    final book = await repo.importParsedEpub(
      const ParsedEpub(
        title: 'Sách Remote',
        author: 'Tác giả',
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
                displayText: 'Câu một.',
                durationSeconds: 3,
              ),
              ParsedSentence(
                orderIndex: 1,
                paragraphOrder: 0,
                displayText: 'Câu hai.',
                durationSeconds: 3,
              ),
            ],
            utterances: [
              PackedUtterance(
                orderIndex: 0,
                firstSentenceOrder: 0,
                lastSentenceOrder: 0,
                speechText: 'Câu một.',
                pauseMs: 0,
                isSpeakable: true,
              ),
              PackedUtterance(
                orderIndex: 1,
                firstSentenceOrder: 1,
                lastSentenceOrder: 1,
                speechText: 'Câu hai.',
                pauseMs: 0,
                isSpeakable: true,
              ),
            ],
            totalDurationSeconds: 6,
          ),
        ],
      ),
    );
    return (book.id, book.chapters.first.id);
  }

  group('Remote OpenAI playback integration', () {
    test('reports actionable error when remote endpoint/model missing and never calls local initEngine', () async {
      final (bookId, chapterId) = await seedTwoUtteranceChapter();
      final player = _FakeStreamBackend();
      String? lastError;

      final coordinator = ChapterPlaybackCoordinator(
        speechService: mockSpeech,
        audioPlayer: player,
        repository: repo,
        cacheManager: cacheManager,
        providerModeProvider: () => TtsProviderMode.remoteOpenAi,
        remoteConfigProvider: () => const RemoteTtsConfig(),
        onPlaybackError: (msg) => lastError = msg,
      );

      await coordinator.startChapterPlayback(
        bookId: bookId,
        chapterId: chapterId,
        startSentenceOrder: 0,
        speed: 1.0,
      );

      expect(lastError, contains('OpenAI TTS'));
      verifyNever(
        mockSpeech.initEngine(
          assetRoot: anyNamed('assetRoot'),
          threads: anyNamed('threads'),
          backend: anyNamed('backend'),
        ),
      );
      await coordinator.dispose();
    });

    test('live tee-streams uncached utterance 0, writes WAV cache under remote namespace, prefetches utterance 1, and replays cached with 0 HTTP calls', () async {
      final (bookId, chapterId) = await seedTwoUtteranceChapter();
      final httpInputs = <String>[];
      final remoteClient = OpenAiRemoteTtsClient(
        clientFactory: () => _FakeHttpStreamClient((input) {
          httpInputs.add(input);
          return <String>['chunk_a', 'chunk_b'];
        }),
      );

      const remoteConfig = RemoteTtsConfig(
        baseUrl: 'https://api.example.com',
        apiKey: 'test-api-key',
        model: 'vieneu-v3-turbo',
        voice: 'ngoc_huyen',
        sampleRate: 24000,
      );

      final scheduler = SynthesisScheduler(
        speechService: mockSpeech,
        cacheManager: cacheManager,
        remoteClient: remoteClient,
        providerModeProvider: () => TtsProviderMode.remoteOpenAi,
        remoteConfigProvider: () => remoteConfig,
      );
      final player = _FakeStreamBackend();

      final coordinator = ChapterPlaybackCoordinator(
        speechService: mockSpeech,
        audioPlayer: player,
        repository: repo,
        cacheManager: cacheManager,
        synthesisScheduler: scheduler,
        voiceIdProvider: () => remoteConfig.namespacedVoiceId,
        remoteClient: remoteClient,
        providerModeProvider: () => TtsProviderMode.remoteOpenAi,
        remoteConfigProvider: () => remoteConfig,
      );

      await coordinator.startChapterPlayback(
        bookId: bookId,
        chapterId: chapterId,
        startSentenceOrder: 0,
        speed: 1.0,
      );

      // Utterance 0 started as a live PCM stream in SoLoud.
      expect(player.queue.first.isPcmStream, isTrue);

      // Wait for tee stream + prefetch of utterance 1 to finish.
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(httpInputs, containsAll(['Câu một.', 'Câu hai.']));
      expect(player.streamedPlayerChunks, hasLength(2));
      expect(player.queue.length, 2);
      expect(player.queue[1].isPcmStream, isFalse);
      expect(File(player.queue[1].filePath).existsSync(), isTrue);

      final cachedU0 = await cacheManager.lookupUtteranceCache(
        utteranceId: '${chapterId}_u_0',
        voiceId: remoteConfig.namespacedVoiceId,
        packingSignature: const UtterancePackingConfig().signature,
      );
      expect(cachedU0, isNotNull);
      expect(File(cachedU0!.filePath).existsSync(), isTrue);

      // Replay from disk -> 0 new HTTP requests and starts from file WAV!
      httpInputs.clear();
      await coordinator.startChapterPlayback(
        bookId: bookId,
        chapterId: chapterId,
        startSentenceOrder: 0,
        speed: 1.0,
      );
      expect(httpInputs, isEmpty);
      expect(player.queue.first.isPcmStream, isFalse);

      verifyNever(
        mockSpeech.synthesizeToWav(
          text: anyNamed('text'),
          cacheWavPath: anyNamed('cacheWavPath'),
          trailingPauseMs: anyNamed('trailingPauseMs'),
        ),
      );
      await coordinator.dispose();
    });

    test('TtsController skips local GGUF autoInitializeIfReady when remoteOpenAi is active', () async {
      when(mockSpeech.defaultAssetRoot()).thenAnswer((_) async => tempDir.path);
      when(mockSpeech.checkAssets(any)).thenAnswer(
        (_) async => const AssetStatus(
          root: '',
          allReady: true,
          items: <AssetFileStatus>[],
        ),
      );

      final tts = TtsController(
        mockSpeech,
        initialProviderMode: TtsProviderMode.remoteOpenAi,
        initialRemoteConfig: const RemoteTtsConfig(
          baseUrl: 'https://api.example.com',
          model: 'vieneu-v3-turbo',
        ),
      );

      await tts.autoInitializeIfReady();

      verifyNever(
        mockSpeech.initEngine(
          assetRoot: anyNamed('assetRoot'),
          threads: anyNamed('threads'),
          backend: anyNamed('backend'),
        ),
      );
      expect(tts.canSpeak, isTrue);
      tts.dispose();
    });

    test('PlayerController resolves dynamic remote voices, namespaces voiceId, and refreshes pin state', () async {
      final (bookId, chapterId) = await seedTwoUtteranceChapter();
      var config = const RemoteTtsConfig(
        baseUrl: 'https://api.example.com',
        model: 'vieneu-v3-turbo',
        voice: 'ngoc_huyen',
        cachedVoices: [
          RemoteVoiceOption(
            id: 'ngoc_huyen',
            name: 'Ngọc Huyền',
            label: 'Ngọc Huyền — Nữ · Bắc',
          ),
          RemoteVoiceOption(
            id: 'minh_quan_pro',
            name: 'Minh Quân Pro',
            label: 'Minh Quân Pro — Nam · Bắc',
          ),
        ],
      );

      final playerCtrl = PlayerController(
        repository: repo,
        speechService: mockSpeech,
        cacheManager: cacheManager,
        audioPlayer: _FakeStreamBackend(),
        providerModeProvider: () => TtsProviderMode.remoteOpenAi,
        remoteConfigProvider: () => config,
        onRemoteVoiceChanged: (voiceId) async {
          config = config.copyWith(voice: voiceId);
        },
      );

      expect(playerCtrl.isRemoteMode, isTrue);
      expect(playerCtrl.availableVoices.map((v) => v.id), [
        'ngoc_huyen',
        'minh_quan_pro',
      ]);
      final firstEffective = playerCtrl.effectiveVoiceId;

      final loadedBooks = await repo.watchBooks().first;
      playerCtrl.loadBook(
        loadedBooks.firstWhere((b) => b.id == bookId),
        autoPlay: false,
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      await playerCtrl.selectVoiceOption('minh_quan_pro');
      expect(config.voice, 'minh_quan_pro');
      expect(playerCtrl.effectiveVoiceId, isNot(firstEffective));
      expect(playerCtrl.effectiveVoiceId, contains(':minh_quan_pro'));
      expect(chapterId, isNotEmpty);

      playerCtrl.dispose();
    });

    test('remote mode uses (18s, 2, 6) hybrid budget and expands short utterances up to maxUtterances=6', () async {
      final book = await repo.importParsedEpub(
        ParsedEpub(
          title: 'Sách Remote Ngắn',
          author: 'Tác giả',
          language: 'VI',
          chapters: [
            ParsedChapter(
              orderIndex: 0,
              title: 'Chương Ngắn',
              paragraphs: const [ParsedParagraph(orderIndex: 0, kind: 'body')],
              sentences: [
                for (var i = 0; i < 9; i++)
                  ParsedSentence(
                    orderIndex: i,
                    paragraphOrder: 0,
                    displayText: 'Thoại $i.',
                    durationSeconds: 1,
                  ),
              ],
              utterances: [
                for (var i = 0; i < 9; i++)
                  PackedUtterance(
                    orderIndex: i,
                    firstSentenceOrder: i,
                    lastSentenceOrder: i,
                    speechText: 'Thoại $i.',
                    pauseMs: 0,
                    isSpeakable: true,
                  ),
              ],
              totalDurationSeconds: 9,
            ),
          ],
        ),
      );
      final chId = book.chapters.first.id;
      final synthesizedInputs = <String>[];
      final fakeClient = OpenAiRemoteTtsClient(
        clientFactory: () => _FakeHttpStreamClient((input) {
          synthesizedInputs.add(input);
          return <String>[input];
        }),
      );
      const remoteCfg = RemoteTtsConfig(
        baseUrl: 'https://api.example.com',
        model: 'vieneu-v3-turbo',
        voice: 'ngoc_huyen',
      );
      final scheduler = SynthesisScheduler(
        speechService: mockSpeech,
        cacheManager: cacheManager,
        remoteClient: fakeClient,
        providerModeProvider: () => TtsProviderMode.remoteOpenAi,
        remoteConfigProvider: () => remoteCfg,
      );
      final player = _FakeStreamBackend();
      final coordinator = ChapterPlaybackCoordinator(
        speechService: mockSpeech,
        audioPlayer: player,
        repository: repo,
        cacheManager: cacheManager,
        synthesisScheduler: scheduler,
        voiceIdProvider: () => 'remote:cfg:vieneu-v3-turbo:ngoc_huyen',
        remoteClient: fakeClient,
        providerModeProvider: () => TtsProviderMode.remoteOpenAi,
        remoteConfigProvider: () => remoteCfg,
      );

      expect(coordinator.effectivePrefetchBudget, PrefetchBudget.remoteDefault);

      await coordinator.startChapterPlayback(
        bookId: book.id,
        chapterId: chId,
        startSentenceOrder: 0,
        speed: 1.0,
      );
      await Future<void>.delayed(const Duration(milliseconds: 180));

      // Utterance 0 live-streamed + 6 prefetched utterances (Thoại 1..6); Thoại 7 & 8 capped
      expect(synthesizedInputs, [
        'Thoại 0.',
        'Thoại 1.',
        'Thoại 2.',
        'Thoại 3.',
        'Thoại 4.',
        'Thoại 5.',
        'Thoại 6.',
      ]);

      await coordinator.dispose();
      scheduler.dispose();
      await player.dispose();
    });
  });
}
