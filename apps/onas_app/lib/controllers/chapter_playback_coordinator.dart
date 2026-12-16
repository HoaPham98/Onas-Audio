import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;

import '../data/audio_cache_manager.dart';
import '../data/audiobook_repository.dart';
import '../data/onas_database.dart' show UtteranceAudioCacheData;
import '../epub/utterance_packer.dart';
import '../services/audio_player_backend.dart';
import '../services/engine_telemetry_tracker.dart';
import '../services/openai_remote_tts_client.dart';
import '../services/pcm_wav_writer.dart';
import '../services/speech_service.dart';
import '../services/synthesis_scheduler.dart';

/// Coordinates sequential chapter playback using pure 1x [SpeechEngineService],
/// [AudioPlayerBackend] (100% file-based gapless playlists), [AudiobookRepository],
/// and [AudioCacheManager], overlapping bounded `N = 2` lookahead WAV synthesis.
class ChapterPlaybackCoordinator {
  ChapterPlaybackCoordinator({
    required SpeechEngineService speechService,
    required AudioPlayerBackend audioPlayer,
    required AudiobookRepository repository,
    required AudioCacheManager cacheManager,
    String Function()? voiceIdProvider,
    int Function()? sampleRateProvider,
    Future<String> Function()? assetRootResolver,
    EngineTelemetryTracker? telemetryTracker,
    SynthesisScheduler? synthesisScheduler,
    OpenAiRemoteTtsClient? remoteClient,
    TtsProviderMode Function()? providerModeProvider,
    RemoteTtsConfig Function()? remoteConfigProvider,
    this.nextChapterIdProvider,
    this.shouldPrefetchNextChapter,
    this.onUtteranceRangeChanged,
    this.onPositionSecondsChanged,
    this.onChapterFinished,
    this.onPlaybackError,
    this.onBufferingChanged,
    this.onBufferedSecondsChanged,
    this.onDurationSecondsChanged,
    this.onPrerenderProgress,
  }) : _speech = speechService,
       _audioPlayer = audioPlayer,
       _repository = repository,
       _cacheManager = cacheManager,
       _voiceIdProvider = voiceIdProvider ?? (() => 'ngoc_huyen'),
       _sampleRateProvider = sampleRateProvider,
       _assetRootResolver = assetRootResolver,
       _telemetryTracker = telemetryTracker,
       _remoteClient = remoteClient,
       _providerModeProvider = providerModeProvider,
       _remoteConfigProvider = remoteConfigProvider {
    _scheduler =
        synthesisScheduler ??
        SynthesisScheduler(
          speechService: _speech,
          cacheManager: _cacheManager,
          telemetryTracker: _telemetryTracker,
          assetRootResolver: _assetRootResolver,
          remoteClient: _remoteClient,
          providerModeProvider: _providerModeProvider,
          remoteConfigProvider: _remoteConfigProvider,
        );
    _positionSub = _audioPlayer.positionStream.listen(_onPlayerPosition);
    _cacheEventSub = _cacheManager.onUtteranceCached.listen(
      _onUtteranceCachedEvent,
    );
  }

  final SpeechEngineService _speech;
  final AudioPlayerBackend _audioPlayer;
  final AudiobookRepository _repository;
  final AudioCacheManager _cacheManager;
  final String Function() _voiceIdProvider;
  final int Function()? _sampleRateProvider;
  final Future<String> Function()? _assetRootResolver;
  final EngineTelemetryTracker? _telemetryTracker;
  final OpenAiRemoteTtsClient? _remoteClient;
  final TtsProviderMode Function()? _providerModeProvider;
  final RemoteTtsConfig Function()? _remoteConfigProvider;
  late final SynthesisScheduler _scheduler;

  bool get _isRemoteMode =>
      (_providerModeProvider?.call() ?? TtsProviderMode.local) ==
      TtsProviderMode.remoteOpenAi;

  final String? Function()? nextChapterIdProvider;
  final bool Function()? shouldPrefetchNextChapter;
  final void Function(int firstSentenceOrder, int lastSentenceOrder)?
  onUtteranceRangeChanged;
  final void Function(int positionInChapterSeconds)? onPositionSecondsChanged;
  final Future<void> Function()? onChapterFinished;
  final void Function(String message)? onPlaybackError;
  final void Function(bool isInitializingEngine, bool isBuffering)?
  onBufferingChanged;
  final void Function(int bufferedSeconds)? onBufferedSecondsChanged;
  final void Function(int durationSeconds)? onDurationSecondsChanged;
  final void Function(int doneCount, int totalCount)? onPrerenderProgress;

  static const int lookaheadCount = 2;

  PrefetchBudget get effectivePrefetchBudget {
    final tracker = _telemetryTracker;
    if (tracker != null) {
      return tracker.effectivePrefetchBudget(isRemoteMode: _isRemoteMode);
    }
    return _isRemoteMode
        ? PrefetchBudget.remoteDefault
        : PrefetchBudget.localNormal;
  }

  int get effectiveLookaheadCount => effectivePrefetchBudget.minUtterances;

  StreamSubscription<PlaybackPositionSnapshot>? _positionSub;
  StreamSubscription<UtteranceCachedEvent>? _cacheEventSub;
  int _generation = 0;
  int _prefetchGeneration = 0;
  bool _isRunning = false;
  bool _isPaused = false;
  bool _isArchiveMode = false;
  bool _isPrerenderingArchive = false;
  bool _chapterCompletionHandled = false;
  double _speed = 1.0;

  String? _activeBookId;
  String? _activeChapterId;
  String? _protectedChapterId;
  UtterancePackingConfig _activePackingConfig = const UtterancePackingConfig();
  List<PackedUtterance> _activeUtterances = const [];
  List<int> _utteranceDurationsMs = <int>[];
  ChapterArchiveRecord? _activeArchive;
  int _activeUtteranceIndex = 0;
  int _currentIntraUtteranceMs = 0;
  int _lastReportedPositionSec = -1;

  final List<int> _queuedUtteranceIndices = <int>[];
  int _nextAppendUtteranceIndex = 0;

  Future<void>? _activePrefetchLoop;
  Future<void> Function()? _activeLiveStreamAbort;
  bool _prefetchWakeRequested = false;
  bool _isSyncingQueue = false;
  bool _syncAgainRequested = false;
  bool _waitingForTailAppend = false;
  bool _nextChapterWarmupCompleted = false;
  final Set<int> _skippedUtteranceIndices = <int>{};

  bool get isRunning => _isRunning;
  bool get isPaused => _isPaused;
  List<PackedUtterance> get activeUtterances => _activeUtterances;
  int get activeUtteranceIndex => _activeUtteranceIndex;

  String get _packingSignature => _activePackingConfig.signature;

  void _onUtteranceCachedEvent(UtteranceCachedEvent event) {
    if (!_isRunning ||
        _isPaused ||
        _isArchiveMode ||
        _isPrerenderingArchive ||
        event.chapterId != _activeChapterId ||
        event.voiceId != _voiceIdProvider() ||
        event.packingSignature != _packingSignature) {
      return;
    }
    final bookId = _activeBookId;
    final chapterId = _activeChapterId;
    if (bookId == null || chapterId == null) return;
    unawaited(
      _syncQueueWithCache(
        bookId: bookId,
        chapterId: chapterId,
        voiceId: event.voiceId,
        myGen: _generation,
        prefetchGen: _prefetchGeneration,
      ),
    );
  }

  Future<void> _releaseProtectedChapter() async {
    final chapterId = _protectedChapterId;
    if (chapterId == null) return;
    _protectedChapterId = null;
    await _cacheManager.releaseChapterUtterances(
      chapterId: chapterId,
      voiceId: _voiceIdProvider(),
      packingSignature: _packingSignature,
    );
  }

  Future<void> _waitPrefetchIdle() async {
    final loop = _activePrefetchLoop;
    if (loop != null) {
      await loop;
    }
  }

  Future<void> _abortActiveLiveRemoteStream() async {
    final abort = _activeLiveStreamAbort;
    _activeLiveStreamAbort = null;
    if (abort != null) {
      try {
        await abort();
      } catch (_) {}
    }
  }

  Future<bool> ensureEngineReady() async {
    if (_isRemoteMode) {
      final cfg = _remoteConfigProvider?.call();
      if (cfg == null || !cfg.isConfigured) {
        onBufferingChanged?.call(false, false);
        onPlaybackError?.call(
          'Chưa cấu hình OpenAI TTS Endpoint hoặc Model. '
          'Vào tab Engine & Cài đặt để thiết lập.',
        );
        return false;
      }
      return true;
    }
    try {
      final ready = await _scheduler.ensureEngineReady(
        onBufferingChanged: onBufferingChanged,
      );
      if (!ready) {
        onPlaybackError?.call(
          'Thiếu dữ liệu giọng đọc offline (~240 MB). '
          'Vào tab Engine & Cài đặt để tải xuống.',
        );
      }
      return ready;
    } catch (e) {
      onBufferingChanged?.call(false, false);
      onPlaybackError?.call('Không thể khởi tạo engine đọc: $e');
      return false;
    }
  }

  Future<void> startChapterPlayback({
    required String bookId,
    required String chapterId,
    required int startSentenceOrder,
    required double speed,
    int startOffsetMs = 0,
  }) async {
    final myGen = ++_generation;
    final myPrefetchGen = ++_prefetchGeneration;
    _isRunning = true;
    _isPaused = false;
    _isArchiveMode = false;
    _isPrerenderingArchive = false;
    _activeArchive = null;
    _chapterCompletionHandled = false;
    _waitingForTailAppend = false;
    _nextChapterWarmupCompleted = false;
    _skippedUtteranceIndices.clear();
    _speed = speed.clamp(0.8, 2.0);
    _activeBookId = bookId;
    _activeChapterId = chapterId;
    _queuedUtteranceIndices.clear();
    _nextAppendUtteranceIndex = 0;
    _currentIntraUtteranceMs = 0;
    _lastReportedPositionSec = -1;

    await _abortActiveLiveRemoteStream();
    _scheduler.cancelOwner('playback');
    await _waitPrefetchIdle();
    await _releaseProtectedChapter();
    try {
      await _audioPlayer.stop();
    } catch (_) {}

    if (_generation != myGen) return;

    final settings = await _repository.loadAppSettings();
    _activePackingConfig = settings.packingConfig;
    final utterances = await _repository.loadOrRepackUtterances(
      chapterId,
      config: _activePackingConfig,
    );
    if (_generation != myGen) return;

    _activeUtterances = utterances;
    if (utterances.isEmpty) {
      _isRunning = false;
      onBufferedSecondsChanged?.call(0);
      await onChapterFinished?.call();
      return;
    }

    var startIdx = utterances.indexWhere(
      (u) => u.lastSentenceOrder >= startSentenceOrder,
    );
    if (startIdx < 0) startIdx = 0;
    _activeUtteranceIndex = startIdx;

    final voiceId = _voiceIdProvider();
    final sig = _packingSignature;
    final safeStartOffset = startOffsetMs < 0 ? 0 : startOffsetMs;

    // Path A: Replay directly from merged chapter archive when complete.
    final archive = await _cacheManager.lookupChapterArchive(
      chapterId: chapterId,
      voiceId: voiceId,
      packingSignature: sig,
    );
    if (_generation != myGen) return;

    if (archive != null && archive.offsets.length == utterances.length) {
      _isArchiveMode = true;
      _activeArchive = archive;
      _utteranceDurationsMs = [
        for (final off in archive.offsets)
          (off.endMs - off.startMs).clamp(0, 1 << 30),
      ];
      onDurationSecondsChanged?.call((archive.row.durationMs / 1000).round());
      onBufferedSecondsChanged?.call((archive.row.durationMs / 1000).round());

      final off = archive.offsets[startIdx];
      final targetMs = (off.startMs + safeStartOffset).clamp(
        0,
        archive.row.durationMs > 0 ? archive.row.durationMs - 1 : 0,
      );
      _currentIntraUtteranceMs = (targetMs - off.startMs).clamp(
        0,
        off.endMs - off.startMs,
      );
      final startUtt = utterances[startIdx];
      onUtteranceRangeChanged?.call(
        startUtt.firstSentenceOrder,
        startUtt.lastSentenceOrder,
      );
      _emitPositionSeconds(targetMs ~/ 1000);
      onBufferingChanged?.call(false, false);

      await _audioPlayer.setSpeed(_speed);
      await _audioPlayer.setQueue(
        [
          AudioQueueItem(
            filePath: archive.row.filePath,
            tag: PlaybackSegmentTag(
              segmentId: '${chapterId}_archive',
              bookId: bookId,
              chapterId: chapterId,
              utteranceIndex: startIdx,
              firstSentenceOrder: startUtt.firstSentenceOrder,
              lastSentenceOrder: startUtt.lastSentenceOrder,
              isArchive: true,
            ),
          ),
        ],
        initialIndex: 0,
        initialPositionMs: targetMs,
        autoPlay: true,
      );

      if (_generation == myGen &&
          _remainingSpeakableCountAfter(startIdx) < effectiveLookaheadCount) {
        _triggerPrefetchPump(
          bookId: bookId,
          chapterId: chapterId,
          voiceId: voiceId,
          myGen: myGen,
          prefetchGen: myPrefetchGen,
        );
      }
      return;
    }

    // Path A-PreRender: When adaptive policy (avgRTF >= 1.30 or alwaysPrerender)
    // requires full-chapter pre-render before playback, synthesize and assemble
    // the chapter archive first while reporting per-sentence progress.
    if (!_isRemoteMode && (_telemetryTracker?.shouldPrerenderChapter ?? false)) {
      final assembled = await _prerenderFullChapterArchive(
        bookId: bookId,
        chapterId: chapterId,
        voiceId: voiceId,
        packingSignature: sig,
        utterances: utterances,
        myGen: myGen,
      );
      onPrerenderProgress?.call(0, 0);
      if (_generation != myGen) return;
      if (assembled != null && assembled.offsets.length == utterances.length) {
        _isArchiveMode = true;
        _activeArchive = assembled;
        _utteranceDurationsMs = [
          for (final off in assembled.offsets)
            (off.endMs - off.startMs).clamp(0, 1 << 30),
        ];
        onDurationSecondsChanged?.call(
          (assembled.row.durationMs / 1000).round(),
        );
        onBufferedSecondsChanged?.call(
          (assembled.row.durationMs / 1000).round(),
        );
        final off = assembled.offsets[startIdx];
        final targetMs = (off.startMs + safeStartOffset).clamp(
          0,
          assembled.row.durationMs > 0 ? assembled.row.durationMs - 1 : 0,
        );
        _currentIntraUtteranceMs = (targetMs - off.startMs).clamp(
          0,
          off.endMs - off.startMs,
        );
        final startUtt = utterances[startIdx];
        onUtteranceRangeChanged?.call(
          startUtt.firstSentenceOrder,
          startUtt.lastSentenceOrder,
        );
        _emitPositionSeconds(targetMs ~/ 1000);
        onBufferingChanged?.call(false, false);

        await _audioPlayer.setSpeed(_speed);
        await _audioPlayer.setQueue(
          [
            AudioQueueItem(
              filePath: assembled.row.filePath,
              tag: PlaybackSegmentTag(
                segmentId: '${chapterId}_archive',
                bookId: bookId,
                chapterId: chapterId,
                utteranceIndex: startIdx,
                firstSentenceOrder: startUtt.firstSentenceOrder,
                lastSentenceOrder: startUtt.lastSentenceOrder,
                isArchive: true,
              ),
            ),
          ],
          initialIndex: 0,
          initialPositionMs: targetMs,
          autoPlay: true,
        );
        return;
      }
    }

    // Path B: File-based utterance playlist with baked silences and bounded lookahead append.
    _protectedChapterId = chapterId;
    _cacheManager.protectChapterUtterances(chapterId);
    await _initHybridTimelineAndBufferedSeconds(
      chapterId: chapterId,
      voiceId: voiceId,
      utterances: utterances,
    );
    if (_generation != myGen) return;

    try {
      final startUtt = utterances[startIdx];
      if (_isRemoteMode && startUtt.isSpeakable && _remoteClient != null) {
        final uttId = '${chapterId}_u_${startUtt.orderIndex}';
        final cached = await _cacheManager.lookupUtteranceCache(
          utteranceId: uttId,
          voiceId: voiceId,
          packingSignature: sig,
        );
        if (_generation != myGen) return;
        if (cached == null) {
          final startedLive = await _startLiveRemoteTeeStream(
            bookId: bookId,
            chapterId: chapterId,
            startIdx: startIdx,
            startUtt: startUtt,
            voiceId: voiceId,
            packingSignature: sig,
            myGen: myGen,
            myPrefetchGen: myPrefetchGen,
          );
          if (!startedLive || _generation != myGen) return;
          return;
        }
      }

      final firstItem = await _prepareQueueItemForUtterance(
        bookId: bookId,
        chapterId: chapterId,
        utteranceIndex: startIdx,
        voiceId: voiceId,
        myGen: myGen,
      );
      if (firstItem == null || _generation != myGen) return;

      final firstDur = _utteranceDurationsMs[startIdx];
      final clampedOffset = firstDur > 0
          ? safeStartOffset.clamp(0, firstDur - 1)
          : 0;
      _currentIntraUtteranceMs = clampedOffset;

      onUtteranceRangeChanged?.call(
        startUtt.firstSentenceOrder,
        startUtt.lastSentenceOrder,
      );
      _emitPositionSeconds(
        (_cumulativeStartMs(startIdx) + clampedOffset) ~/ 1000,
      );
      onBufferingChanged?.call(false, false);

      _queuedUtteranceIndices
        ..clear()
        ..add(startIdx);
      _nextAppendUtteranceIndex = startIdx + 1;

      await _audioPlayer.setSpeed(_speed);
      await _audioPlayer.setQueue(
        [firstItem],
        initialIndex: 0,
        initialPositionMs: clampedOffset,
        autoPlay: true,
      );

      unawaited(
        _syncQueueWithCache(
          bookId: bookId,
          chapterId: chapterId,
          voiceId: voiceId,
          myGen: myGen,
          prefetchGen: _prefetchGeneration,
        ),
      );
    } catch (e) {
      onBufferingChanged?.call(false, false);
      if (_generation != myGen) return;
      _isRunning = false;
      onPlaybackError?.call('Lỗi phát âm thanh: $e');
    }
  }

  Future<bool> _startLiveRemoteTeeStream({
    required String bookId,
    required String chapterId,
    required int startIdx,
    required PackedUtterance startUtt,
    required String voiceId,
    required String packingSignature,
    required int myGen,
    required int myPrefetchGen,
  }) async {
    final ready = await ensureEngineReady();
    if (!ready || _generation != myGen) return false;

    final cfg = _remoteConfigProvider?.call();
    final client = _remoteClient;
    if (cfg == null || client == null || !cfg.isConfigured) {
      return false;
    }

    onBufferingChanged?.call(false, true);
    final uttId = '${chapterId}_u_${startUtt.orderIndex}';
    final wavPath = await _cacheManager.buildUtteranceWavPath(
      bookId: bookId,
      chapterId: chapterId,
      utteranceId: uttId,
      voiceId: voiceId,
      packingSignature: packingSignature,
    );
    if (_generation != myGen) {
      onBufferingChanged?.call(false, false);
      return false;
    }

    final speechStream = await client.streamSpeechPcm(
      config: cfg,
      text: startUtt.speechText,
    );
    if (_generation != myGen) {
      speechStream.cancel();
      onBufferingChanged?.call(false, false);
      return false;
    }

    final writer = await AtomicPcmWavWriter.create(
      wavPath,
      sampleRate: speechStream.sampleRate,
      channels: speechStream.channels,
    );
    if (_generation != myGen) {
      speechStream.cancel();
      await writer.abort();
      onBufferingChanged?.call(false, false);
      return false;
    }

    final playerStreamCtrl = StreamController<Uint8List>();
    var aborted = false;
    var firstChunkSeen = false;

    _activeLiveStreamAbort = () async {
      if (aborted) return;
      aborted = true;
      speechStream.cancel();
      if (!playerStreamCtrl.isClosed) {
        await playerStreamCtrl.close();
      }
      await writer.abort();
    };

    _currentIntraUtteranceMs = 0;
    onUtteranceRangeChanged?.call(
      startUtt.firstSentenceOrder,
      startUtt.lastSentenceOrder,
    );
    _emitPositionSeconds(_cumulativeStartMs(startIdx) ~/ 1000);

    _queuedUtteranceIndices
      ..clear()
      ..add(startIdx);
    _nextAppendUtteranceIndex = startIdx + 1;

    await _audioPlayer.setSpeed(_speed);
    await _audioPlayer.setQueue(
      [
        AudioQueueItem(
          tag: PlaybackSegmentTag(
            segmentId: uttId,
            bookId: bookId,
            chapterId: chapterId,
            utteranceIndex: startIdx,
            firstSentenceOrder: startUtt.firstSentenceOrder,
            lastSentenceOrder: startUtt.lastSentenceOrder,
          ),
          pcmStream: PcmAudioStreamSpec(
            pcmStream: playerStreamCtrl.stream,
            sampleRate: speechStream.sampleRate,
            channels: speechStream.channels,
            onCancel: () {
              unawaited(_abortActiveLiveRemoteStream());
            },
          ),
        ),
      ],
      initialIndex: 0,
      initialPositionMs: 0,
      autoPlay: true,
    );

    unawaited(() async {
      try {
        await for (final chunk in speechStream.pcmChunks) {
          if (aborted || _generation != myGen) break;
          if (!firstChunkSeen) {
            firstChunkSeen = true;
            onBufferingChanged?.call(false, false);
          }
          if (!playerStreamCtrl.isClosed) {
            playerStreamCtrl.add(chunk);
          }
          await writer.addPcmBytes(chunk);
        }

        if (aborted || _generation != myGen) {
          await writer.abort();
          return;
        }

        onBufferingChanged?.call(false, false);
        if (!playerStreamCtrl.isClosed) {
          await playerStreamCtrl.close();
        }
        await writer.appendSilenceMs(startUtt.pauseMs);
        final wavRes = await writer.finalize();
        if (aborted || _generation != myGen) return;
        _activeLiveStreamAbort = null;

        await _cacheManager.recordUtteranceCache(
          bookId: bookId,
          chapterId: chapterId,
          utteranceId: uttId,
          voiceId: voiceId,
          packingSignature: packingSignature,
          filePath: wavRes.filePath,
          durationMs: wavRes.durationMs,
          sizeBytes: wavRes.sizeBytes,
        );
        if (_generation == myGen && startIdx < _utteranceDurationsMs.length) {
          _utteranceDurationsMs[startIdx] = wavRes.durationMs;
          onDurationSecondsChanged?.call((_totalTimelineMs() / 1000).round());
          await _refreshBufferedSeconds(
            chapterId: chapterId,
            voiceId: voiceId,
            utterances: _activeUtterances,
          );
        }
        if (_generation == myGen && _isRunning) {
          unawaited(
            _syncQueueWithCache(
              bookId: bookId,
              chapterId: chapterId,
              voiceId: voiceId,
              myGen: myGen,
              prefetchGen: myPrefetchGen,
            ),
          );
        }
      } catch (err) {
        onBufferingChanged?.call(false, false);
        await writer.abort();
        _activeLiveStreamAbort = null;
        if (!aborted && _generation == myGen) {
          if (!playerStreamCtrl.isClosed) {
            playerStreamCtrl.addError(err);
            await playerStreamCtrl.close();
          }
          _isRunning = false;
          onPlaybackError?.call('Lỗi streaming âm thanh: $err');
        }
      }
    }());

    return true;
  }

  Future<AudioQueueItem?> _prepareQueueItemForUtterance({
    required String bookId,
    required String chapterId,
    required int utteranceIndex,
    required String voiceId,
    required int myGen,
  }) async {
    final utt = _activeUtterances[utteranceIndex];
    final uttId = '${chapterId}_u_${utt.orderIndex}';
    final sig = _packingSignature;

    if (!utt.isSpeakable) {
      final pauseMs = utt.pauseMs > 0 ? utt.pauseMs : 500;
      final silencePath = await _ensureSilenceWav(pauseMs);
      if (_generation != myGen) return null;
      return AudioQueueItem(
        filePath: silencePath,
        tag: PlaybackSegmentTag(
          segmentId: uttId,
          bookId: bookId,
          chapterId: chapterId,
          utteranceIndex: utteranceIndex,
          firstSentenceOrder: utt.firstSentenceOrder,
          lastSentenceOrder: utt.lastSentenceOrder,
        ),
      );
    }

    final cached = await _cacheManager.lookupUtteranceCache(
      utteranceId: uttId,
      voiceId: voiceId,
      packingSignature: sig,
    );
    if (_generation != myGen) return null;

    if (cached != null) {
      _utteranceDurationsMs[utteranceIndex] = cached.durationMs;
      onDurationSecondsChanged?.call((_totalTimelineMs() / 1000).round());
      return AudioQueueItem(
        filePath: cached.filePath,
        tag: PlaybackSegmentTag(
          segmentId: uttId,
          bookId: bookId,
          chapterId: chapterId,
          utteranceIndex: utteranceIndex,
          firstSentenceOrder: utt.firstSentenceOrder,
          lastSentenceOrder: utt.lastSentenceOrder,
        ),
      );
    }

    onBufferingChanged?.call(false, true);
    _prefetchGeneration++;
    _scheduler.cancelOwner('playback');
    await _waitPrefetchIdle();
    if (_generation != myGen) return null;

    // Re-check cache in case background pre-render completed before cancelling.
    final cachedAfterWait = await _cacheManager.lookupUtteranceCache(
      utteranceId: uttId,
      voiceId: voiceId,
      packingSignature: sig,
    );
    if (_generation != myGen) return null;
    if (cachedAfterWait != null) {
      onBufferingChanged?.call(false, false);
      _utteranceDurationsMs[utteranceIndex] = cachedAfterWait.durationMs;
      return AudioQueueItem(
        filePath: cachedAfterWait.filePath,
        tag: PlaybackSegmentTag(
          segmentId: uttId,
          bookId: bookId,
          chapterId: chapterId,
          utteranceIndex: utteranceIndex,
          firstSentenceOrder: utt.firstSentenceOrder,
          lastSentenceOrder: utt.lastSentenceOrder,
        ),
      );
    }

    final ready = await ensureEngineReady();
    if (!ready || _generation != myGen) return null;

    UtteranceAudioCacheData? synthesized;
    try {
      synthesized = await _scheduler.getOrSynthesizeUtterance(
        ownerId: 'playback',
        priority: SynthesisPriority.high,
        bookId: bookId,
        chapterId: chapterId,
        utteranceId: uttId,
        voiceId: voiceId,
        packingSignature: sig,
        speechText: utt.speechText,
        trailingPauseMs: utt.pauseMs,
      );
    } on SynthesisCancelledException {
      onBufferingChanged?.call(false, false);
      return null;
    }
    onBufferingChanged?.call(false, false);
    if (_generation != myGen || synthesized == null) return null;

    _utteranceDurationsMs[utteranceIndex] = synthesized.durationMs;
    onDurationSecondsChanged?.call((_totalTimelineMs() / 1000).round());
    await _refreshBufferedSeconds(
      chapterId: chapterId,
      voiceId: voiceId,
      utterances: _activeUtterances,
    );

    return AudioQueueItem(
      filePath: synthesized.filePath,
      tag: PlaybackSegmentTag(
        segmentId: uttId,
        bookId: bookId,
        chapterId: chapterId,
        utteranceIndex: utteranceIndex,
        firstSentenceOrder: utt.firstSentenceOrder,
        lastSentenceOrder: utt.lastSentenceOrder,
      ),
    );
  }

  int get _activeSampleRate =>
      _sampleRateProvider?.call() ??
      (_isRemoteMode ? (_remoteConfigProvider?.call().sampleRate ?? 24000) : 48000);

  Future<String> _ensureSilenceWav(int durationMs) async {
    final safeMs = durationMs <= 0 ? 500 : durationMs;
    final sampleRate = _activeSampleRate;
    final path = await _cacheManager.buildSilenceWavPath(
      safeMs,
      sampleRate: sampleRate,
    );
    if (!File(path).existsSync()) {
      await _speech.writeSilenceWav(
        outputPath: path,
        durationMs: safeMs,
        sampleRate: sampleRate,
      );
    }
    return path;
  }

  /// Appends all contiguous cached/silence utterances starting at
  /// [_nextAppendUtteranceIndex], resumes playback if waiting at tail EOF,
  /// and wakes the single serial prefetch loop bounded to `lookaheadCount`.
  Future<void> _syncQueueWithCache({
    required String bookId,
    required String chapterId,
    required String voiceId,
    required int myGen,
    required int prefetchGen,
  }) async {
    if (_isSyncingQueue) {
      _syncAgainRequested = true;
      return;
    }
    _isSyncingQueue = true;
    try {
      do {
        _syncAgainRequested = false;
        if (_generation != myGen || prefetchGen != _prefetchGeneration) return;
        final sig = _packingSignature;

        while (_nextAppendUtteranceIndex < _activeUtterances.length) {
          if (_generation != myGen || prefetchGen != _prefetchGeneration) return;
          final idx = _nextAppendUtteranceIndex;
          if (_skippedUtteranceIndices.contains(idx)) {
            _nextAppendUtteranceIndex++;
            continue;
          }

          final utt = _activeUtterances[idx];
          final uttId = '${chapterId}_u_${utt.orderIndex}';
          final AudioQueueItem item;

          if (!utt.isSpeakable) {
            final silencePath = await _ensureSilenceWav(utt.pauseMs);
            if (_generation != myGen || prefetchGen != _prefetchGeneration) {
              return;
            }
            item = AudioQueueItem(
              filePath: silencePath,
              tag: PlaybackSegmentTag(
                segmentId: uttId,
                bookId: bookId,
                chapterId: chapterId,
                utteranceIndex: idx,
                firstSentenceOrder: utt.firstSentenceOrder,
                lastSentenceOrder: utt.lastSentenceOrder,
              ),
            );
          } else {
            final cached = await _cacheManager.lookupUtteranceCache(
              utteranceId: uttId,
              voiceId: voiceId,
              packingSignature: sig,
            );
            if (_generation != myGen || prefetchGen != _prefetchGeneration) {
              return;
            }
            if (cached == null) {
              break;
            }
            _utteranceDurationsMs[idx] = cached.durationMs;
            onDurationSecondsChanged?.call((_totalTimelineMs() / 1000).round());
            item = AudioQueueItem(
              filePath: cached.filePath,
              tag: PlaybackSegmentTag(
                segmentId: uttId,
                bookId: bookId,
                chapterId: chapterId,
                utteranceIndex: idx,
                firstSentenceOrder: utt.firstSentenceOrder,
                lastSentenceOrder: utt.lastSentenceOrder,
              ),
            );
          }

          await _audioPlayer.appendQueueItem(item);
          if (_generation != myGen || prefetchGen != _prefetchGeneration) return;
          _queuedUtteranceIndices.add(idx);
          _nextAppendUtteranceIndex++;

          if (_waitingForTailAppend) {
            _waitingForTailAppend = false;
            onBufferingChanged?.call(false, false);
            if (_audioPlayer.currentSnapshot.isCompleted && !_isPaused) {
              final targetQueuePos = _queuedUtteranceIndices.length - 1;
              await _audioPlayer.seek(
                segmentIndex: targetQueuePos,
                positionMs: 0,
              );
              await _audioPlayer.play();
            }
          }
        }

        if (_waitingForTailAppend &&
            _nextAppendUtteranceIndex >= _activeUtterances.length &&
            !_chapterCompletionHandled) {
          _waitingForTailAppend = false;
          onBufferingChanged?.call(false, false);
          _completePlaylistChapter(bookId: bookId, chapterId: chapterId);
          return;
        }

        _triggerPrefetchPump(
          bookId: bookId,
          chapterId: chapterId,
          voiceId: voiceId,
          myGen: myGen,
          prefetchGen: prefetchGen,
        );
      } while (_syncAgainRequested);
    } finally {
      _isSyncingQueue = false;
    }
  }

  void _triggerPrefetchPump({
    required String bookId,
    required String chapterId,
    required String voiceId,
    required int myGen,
    required int prefetchGen,
  }) {
    if (!_isRunning ||
        _generation != myGen ||
        prefetchGen != _prefetchGeneration) {
      return;
    }
    if (_activePrefetchLoop != null) {
      _prefetchWakeRequested = true;
      return;
    }

    late final Future<void> loop;
    loop = _runPrefetchLoop(
      bookId: bookId,
      chapterId: chapterId,
      voiceId: voiceId,
      myGen: myGen,
      prefetchGen: prefetchGen,
    ).whenComplete(() {
      if (identical(_activePrefetchLoop, loop)) {
        _activePrefetchLoop = null;
      }
    });
    _activePrefetchLoop = loop;
  }

  Future<void> _runPrefetchLoop({
    required String bookId,
    required String chapterId,
    required String voiceId,
    required int myGen,
    required int prefetchGen,
  }) async {
    do {
      _prefetchWakeRequested = false;
      if (!_isRunning ||
          _generation != myGen ||
          prefetchGen != _prefetchGeneration) {
        return;
      }

      if (!_isArchiveMode) {
        final targetIdx = await _findNextUncachedLookaheadTarget(
          chapterId: chapterId,
          voiceId: voiceId,
          myGen: myGen,
          prefetchGen: prefetchGen,
        );
        if (!_isRunning ||
            _generation != myGen ||
            prefetchGen != _prefetchGeneration) {
          return;
        }

        if (targetIdx != null) {
          await _synthesizePrefetchUtterance(
            targetBookId: bookId,
            targetChapterId: chapterId,
            targetUttIndex: targetIdx,
            targetUtt: _activeUtterances[targetIdx],
            voiceId: voiceId,
            myGen: myGen,
            prefetchGen: prefetchGen,
            refreshActiveChapterMetrics: true,
          );
          if (!_isRunning ||
              _generation != myGen ||
              prefetchGen != _prefetchGeneration) {
            return;
          }
          await _syncQueueWithCache(
            bookId: bookId,
            chapterId: chapterId,
            voiceId: voiceId,
            myGen: myGen,
            prefetchGen: prefetchGen,
          );
          _prefetchWakeRequested = true;
          continue;
        }
      }

      if (!_nextChapterWarmupCompleted &&
          _remainingSpeakableCountAfter(_activeUtteranceIndex) <
              effectiveLookaheadCount &&
          (shouldPrefetchNextChapter?.call() ?? true)) {
        await _warmupNextChapterFirstUtterance(
          bookId: bookId,
          chapterId: chapterId,
          voiceId: voiceId,
          myGen: myGen,
          prefetchGen: prefetchGen,
        );
        _nextChapterWarmupCompleted = true;
      }
    } while (_prefetchWakeRequested &&
        _isRunning &&
        _generation == myGen &&
        prefetchGen == _prefetchGeneration);
  }

  int _remainingSpeakableCountAfter(int index) {
    final target = effectiveLookaheadCount;
    var count = 0;
    for (var i = index + 1; i < _activeUtterances.length; i++) {
      if (_skippedUtteranceIndices.contains(i)) continue;
      if (_activeUtterances[i].isSpeakable) {
        count++;
        if (count >= target) return count;
      }
    }
    return count;
  }

  Future<int?> _findNextUncachedLookaheadTarget({
    required String chapterId,
    required String voiceId,
    required int myGen,
    required int prefetchGen,
  }) async {
    final utterances = _activeUtterances;
    if (utterances.isEmpty) return null;

    final sig = _packingSignature;
    final budget = effectivePrefetchBudget;
    final speed = _speed <= 0 ? 1.0 : _speed;
    var speakableSeen = 0;
    var accumulatedAudioMs = 0;
    for (
      var idx = _activeUtteranceIndex + 1;
      idx < utterances.length;
      idx++
    ) {
      if (_generation != myGen || prefetchGen != _prefetchGeneration) {
        return null;
      }
      if (_skippedUtteranceIndices.contains(idx)) continue;
      final u = utterances[idx];
      if (!u.isSpeakable) {
        accumulatedAudioMs += u.pauseMs > 0 ? u.pauseMs : 500;
        continue;
      }
      if (speakableSeen >= budget.maxUtterances) {
        return null;
      }

      final uttId = '${chapterId}_u_${u.orderIndex}';
      final cached = await _cacheManager.lookupUtteranceCache(
        utteranceId: uttId,
        voiceId: voiceId,
        packingSignature: sig,
      );
      if (cached != null) {
        speakableSeen++;
        accumulatedAudioMs += cached.durationMs;
        if (idx < _utteranceDurationsMs.length) {
          _utteranceDurationsMs[idx] = cached.durationMs;
        }
        continue;
      }

      final effectiveRealMs = accumulatedAudioMs / speed;
      if (speakableSeen >= budget.minUtterances &&
          effectiveRealMs >= budget.targetRealMs) {
        return null;
      }
      return idx;
    }
    return null;
  }

  Future<void> _warmupNextChapterFirstUtterance({
    required String bookId,
    required String chapterId,
    required String voiceId,
    required int myGen,
    required int prefetchGen,
  }) async {
    if (prefetchGen != _prefetchGeneration || _generation != myGen || !_isRunning) {
      return;
    }
    final nextChapterId = nextChapterIdProvider?.call();
    if (nextChapterId == null || nextChapterId == chapterId) return;

    final nextUtts = await _repository.loadOrRepackUtterances(nextChapterId);
    if (prefetchGen != _prefetchGeneration || _generation != myGen || !_isRunning) {
      return;
    }

    for (var idx = 0; idx < nextUtts.length; idx++) {
      final u = nextUtts[idx];
      if (!u.isSpeakable) continue;
      await _synthesizePrefetchUtterance(
        targetBookId: bookId,
        targetChapterId: nextChapterId,
        targetUttIndex: idx,
        targetUtt: u,
        voiceId: voiceId,
        myGen: myGen,
        prefetchGen: prefetchGen,
        refreshActiveChapterMetrics: false,
      );
      break;
    }
  }

  Future<void> _synthesizePrefetchUtterance({
    required String targetBookId,
    required String targetChapterId,
    required int targetUttIndex,
    required PackedUtterance targetUtt,
    required String voiceId,
    required int myGen,
    required int prefetchGen,
    required bool refreshActiveChapterMetrics,
  }) async {
    if (prefetchGen != _prefetchGeneration || _generation != myGen) return;
    final uttId = '${targetChapterId}_u_${targetUtt.orderIndex}';
    final sig = _packingSignature;

    final existing = await _cacheManager.lookupUtteranceCache(
      utteranceId: uttId,
      voiceId: voiceId,
      packingSignature: sig,
    );
    if (existing != null) {
      if (refreshActiveChapterMetrics &&
          targetChapterId == _activeChapterId &&
          targetUttIndex < _utteranceDurationsMs.length) {
        _utteranceDurationsMs[targetUttIndex] = existing.durationMs;
        onDurationSecondsChanged?.call((_totalTimelineMs() / 1000).round());
      }
      return;
    }

    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      if (prefetchGen != _prefetchGeneration || _generation != myGen) return;
      try {
        final ready = await ensureEngineReady();
        if (!ready ||
            prefetchGen != _prefetchGeneration ||
            _generation != myGen) {
          return;
        }

        final cached = await _scheduler.getOrSynthesizeUtterance(
          ownerId: 'playback',
          priority: SynthesisPriority.high,
          bookId: targetBookId,
          chapterId: targetChapterId,
          utteranceId: uttId,
          voiceId: voiceId,
          packingSignature: sig,
          speechText: targetUtt.speechText,
          trailingPauseMs: targetUtt.pauseMs,
        );
        if (prefetchGen != _prefetchGeneration || _generation != myGen) return;

        if (cached == null) {
          lastError = StateError('synthesizeToWav returned null');
          debugPrint(
            '[OnasPrefetch] null output for $uttId (attempt ${attempt + 1}/2)',
          );
          if (attempt == 0) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            continue;
          }
          break;
        }

        if (refreshActiveChapterMetrics &&
            targetChapterId == _activeChapterId) {
          if (targetUttIndex < _utteranceDurationsMs.length) {
            _utteranceDurationsMs[targetUttIndex] = cached.durationMs;
            onDurationSecondsChanged?.call((_totalTimelineMs() / 1000).round());
          }
          await _refreshBufferedSeconds(
            chapterId: targetChapterId,
            voiceId: voiceId,
            utterances: _activeUtterances,
          );
        }
        return;
      } on SynthesisCancelledException {
        return;
      } catch (e) {
        lastError = e;
        if (prefetchGen != _prefetchGeneration || _generation != myGen) return;
        debugPrint(
          '[OnasPrefetch] error synthesizing $uttId '
          '(attempt ${attempt + 1}/2): $e',
        );
        if (attempt == 0) {
          await Future<void>.delayed(
            Duration(milliseconds: _isRemoteMode ? 300 : 50),
          );
        }
      }
    }

    if (refreshActiveChapterMetrics &&
        targetChapterId == _activeChapterId &&
        prefetchGen == _prefetchGeneration &&
        _generation == myGen) {
      if (lastError is RemoteTtsAuthException) {
        _waitingForTailAppend = false;
        _isRunning = false;
        onBufferingChanged?.call(false, false);
        onPlaybackError?.call('$lastError');
        return;
      }
      debugPrint(
        '[OnasPrefetch] skipping $uttId after retries (lastError: $lastError)',
      );
      _skippedUtteranceIndices.add(targetUttIndex);
    }
  }

  Future<void> _resumeQueuedIndex(int queuePos, int expectedGen) async {
    if (!_isRunning || _isPaused || _generation != expectedGen) return;
    if (queuePos < 0 || queuePos >= _queuedUtteranceIndices.length) return;
    final uttIdx = _queuedUtteranceIndices[queuePos];
    _activeUtteranceIndex = uttIdx;
    _currentIntraUtteranceMs = 0;
    final utt = _activeUtterances[uttIdx];
    onUtteranceRangeChanged?.call(
      utt.firstSentenceOrder,
      utt.lastSentenceOrder,
    );
    _emitPositionSeconds(_cumulativeStartMs(uttIdx) ~/ 1000);
    await _audioPlayer.seek(segmentIndex: queuePos, positionMs: 0);
    await _audioPlayer.play();
    final chapterId = _activeChapterId;
    final bookId = _activeBookId;
    if (chapterId != null && bookId != null && _generation == expectedGen) {
      unawaited(
        _syncQueueWithCache(
          bookId: bookId,
          chapterId: chapterId,
          voiceId: _voiceIdProvider(),
          myGen: expectedGen,
          prefetchGen: _prefetchGeneration,
        ),
      );
    }
  }

  void _completePlaylistChapter({
    required String bookId,
    required String chapterId,
  }) {
    if (_chapterCompletionHandled) return;
    _chapterCompletionHandled = true;
    _isRunning = false;
    final voiceId = _voiceIdProvider();
    final sig = _packingSignature;
    final utterances = _activeUtterances;
    unawaited(
      _cacheManager.assembleChapterArchive(
        bookId: bookId,
        chapterId: chapterId,
        voiceId: voiceId,
        packingSignature: sig,
        utterances: utterances,
        defaultSampleRate: _activeSampleRate,
      ),
    );
    unawaited(onChapterFinished?.call());
  }

  void _onPlayerPosition(PlaybackPositionSnapshot snap) {
    if (!_isRunning || _isPaused) return;
    final chapterId = _activeChapterId;
    final bookId = _activeBookId;
    if (chapterId == null || bookId == null || _activeUtterances.isEmpty) {
      return;
    }

    if (_isArchiveMode && _activeArchive != null) {
      final archive = _activeArchive!;
      if (snap.segmentTag?.chapterId != null &&
          snap.segmentTag!.chapterId != chapterId) {
        return;
      }
      final idx = _resolveArchiveOffsetIndex(archive.offsets, snap.positionMs);
      final off = archive.offsets[idx];
      _currentIntraUtteranceMs = (snap.positionMs - off.startMs).clamp(
        0,
        off.endMs - off.startMs,
      );
      if (idx != _activeUtteranceIndex) {
        _activeUtteranceIndex = idx;
        final utt = _activeUtterances[idx];
        onUtteranceRangeChanged?.call(
          utt.firstSentenceOrder,
          utt.lastSentenceOrder,
        );
        if (_remainingSpeakableCountAfter(idx) < effectiveLookaheadCount) {
          _triggerPrefetchPump(
            bookId: bookId,
            chapterId: chapterId,
            voiceId: _voiceIdProvider(),
            myGen: _generation,
            prefetchGen: _prefetchGeneration,
          );
        }
      }
      _emitPositionSeconds(snap.positionMs ~/ 1000);

      if (snap.isCompleted && !_chapterCompletionHandled) {
        _chapterCompletionHandled = true;
        _isRunning = false;
        unawaited(onChapterFinished?.call());
      }
      return;
    }

    // Playlist mode
    int? uttIdx = snap.segmentTag?.utteranceIndex;
    if (uttIdx == null &&
        snap.segmentIndex != null &&
        snap.segmentIndex! >= 0 &&
        snap.segmentIndex! < _queuedUtteranceIndices.length) {
      uttIdx = _queuedUtteranceIndices[snap.segmentIndex!];
    }
    if (uttIdx != null &&
        uttIdx >= 0 &&
        uttIdx < _activeUtterances.length) {
      _currentIntraUtteranceMs = snap.positionMs;
      if (uttIdx != _activeUtteranceIndex) {
        _activeUtteranceIndex = uttIdx;
        final utt = _activeUtterances[uttIdx];
        onUtteranceRangeChanged?.call(
          utt.firstSentenceOrder,
          utt.lastSentenceOrder,
        );
        unawaited(
          _syncQueueWithCache(
            bookId: bookId,
            chapterId: chapterId,
            voiceId: _voiceIdProvider(),
            myGen: _generation,
            prefetchGen: _prefetchGeneration,
          ),
        );
      }
      _emitPositionSeconds(
        (_cumulativeStartMs(uttIdx) + _currentIntraUtteranceMs) ~/ 1000,
      );
    }

    if (snap.isCompleted && !_chapterCompletionHandled) {
      final segPos = snap.segmentIndex;
      if (segPos != null && segPos + 1 < _queuedUtteranceIndices.length) {
        unawaited(_resumeQueuedIndex(segPos + 1, _generation));
        return;
      }

      if (_nextAppendUtteranceIndex < _activeUtterances.length) {
        if (!_waitingForTailAppend) {
          _waitingForTailAppend = true;
          onBufferingChanged?.call(false, true);
          unawaited(
            _syncQueueWithCache(
              bookId: bookId,
              chapterId: chapterId,
              voiceId: _voiceIdProvider(),
              myGen: _generation,
              prefetchGen: _prefetchGeneration,
            ),
          );
        }
      } else {
        _completePlaylistChapter(bookId: bookId, chapterId: chapterId);
      }
    }
  }

  int _resolveArchiveOffsetIndex(
    List<ChapterSegmentOffsetRecord> offsets,
    int positionMs,
  ) {
    var low = 0;
    var high = offsets.length - 1;
    var best = 0;
    while (low <= high) {
      final mid = (low + high) >> 1;
      final off = offsets[mid];
      if (positionMs < off.startMs) {
        high = mid - 1;
      } else if (positionMs > off.endMs) {
        best = mid;
        low = mid + 1;
      } else {
        return mid;
      }
    }
    return best.clamp(0, offsets.length - 1);
  }

  Future<void> _initHybridTimelineAndBufferedSeconds({
    required String chapterId,
    required String voiceId,
    required List<PackedUtterance> utterances,
  }) async {
    final durations = List<int>.filled(utterances.length, 0);
    var bufferedMs = 0;
    final sig = _packingSignature;
    for (var i = 0; i < utterances.length; i++) {
      final u = utterances[i];
      if (!u.isSpeakable) {
        durations[i] = u.pauseMs;
        bufferedMs += u.pauseMs;
        continue;
      }
      final uttId = '${chapterId}_u_${u.orderIndex}';
      final cached = await _cacheManager.lookupUtteranceCache(
        utteranceId: uttId,
        voiceId: voiceId,
        packingSignature: sig,
      );
      if (cached != null) {
        durations[i] = cached.durationMs;
        bufferedMs += cached.durationMs;
      } else {
        durations[i] = _estimateUtteranceDurationMs(u);
      }
    }
    _utteranceDurationsMs = durations;
    onDurationSecondsChanged?.call((_totalTimelineMs() / 1000).round());
    onBufferedSecondsChanged?.call((bufferedMs / 1000).round());
  }

  Future<void> _refreshBufferedSeconds({
    required String chapterId,
    required String voiceId,
    required List<PackedUtterance> utterances,
  }) async {
    var totalMs = 0;
    final sig = _packingSignature;
    for (final u in utterances) {
      if (!u.isSpeakable) {
        totalMs += u.pauseMs;
        continue;
      }
      final uttId = '${chapterId}_u_${u.orderIndex}';
      final cached = await _cacheManager.lookupUtteranceCache(
        utteranceId: uttId,
        voiceId: voiceId,
        packingSignature: sig,
      );
      if (cached != null) {
        totalMs += cached.durationMs;
      }
    }
    onBufferedSecondsChanged?.call((totalMs / 1000).round());
  }

  int _estimateUtteranceDurationMs(PackedUtterance u) {
    final words = u.speechText
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .length;
    final speechMs = ((words / 3.0) * 1000).round().clamp(800, 15000);
    return speechMs + u.pauseMs;
  }

  int _cumulativeStartMs(int uttIndex) {
    var acc = 0;
    final limit = uttIndex.clamp(0, _utteranceDurationsMs.length);
    for (var i = 0; i < limit; i++) {
      acc += _utteranceDurationsMs[i];
    }
    return acc;
  }

  int _totalTimelineMs() {
    var acc = 0;
    for (final d in _utteranceDurationsMs) {
      acc += d;
    }
    return acc;
  }

  void _emitPositionSeconds(int seconds) {
    final safe = seconds < 0 ? 0 : seconds;
    if (_lastReportedPositionSec == safe) return;
    _lastReportedPositionSec = safe;
    onPositionSecondsChanged?.call(safe);
  }

  Future<void> setSpeed(double speed) async {
    final prevSpeed = _speed;
    _speed = speed.clamp(0.8, 2.0);
    await _audioPlayer.setSpeed(_speed);
    if (_speed > prevSpeed &&
        _isRunning &&
        !_isPaused &&
        !_isArchiveMode &&
        _activeBookId != null &&
        _activeChapterId != null) {
      _triggerPrefetchPump(
        bookId: _activeBookId!,
        chapterId: _activeChapterId!,
        voiceId: _voiceIdProvider(),
        myGen: _generation,
        prefetchGen: _prefetchGeneration,
      );
    }
  }

  Future<void> pause() async {
    if (!_isRunning || _isPaused) return;
    _isPaused = true;
    await _audioPlayer.pause();
  }

  Future<bool> resume() async {
    if (!_isRunning || !_isPaused) return false;
    _isPaused = false;
    await _audioPlayer.play();
    return true;
  }

  Future<void> seekRelativeMs({
    required int deltaMs,
    required bool resumePlayback,
  }) async {
    final bookId = _activeBookId;
    final chapterId = _activeChapterId;
    if (bookId == null || chapterId == null || _activeUtterances.isEmpty) {
      return;
    }

    final int currentChapterMs;
    if (_isArchiveMode && _activeArchive != null) {
      final archive = _activeArchive!;
      final snapPos = _audioPlayer.currentSnapshot.positionMs;
      currentChapterMs = snapPos > 0
          ? snapPos
          : archive.offsets[_activeUtteranceIndex.clamp(
                  0,
                  archive.offsets.length - 1,
                )]
                .startMs;
    } else {
      currentChapterMs =
          _cumulativeStartMs(_activeUtteranceIndex) + _currentIntraUtteranceMs;
    }

    await seekToChapterMs(
      targetMs: currentChapterMs + deltaMs,
      resumePlayback: resumePlayback,
    );
  }

  /// Seeks to an absolute millisecond offset within the active chapter across
  /// either a merged `chapter.wav` archive or the hybrid utterance playlist.
  Future<void> seekToChapterMs({
    required int targetMs,
    required bool resumePlayback,
  }) async {
    final bookId = _activeBookId;
    final chapterId = _activeChapterId;
    if (bookId == null || chapterId == null || _activeUtterances.isEmpty) {
      return;
    }

    if (_isArchiveMode && _activeArchive != null) {
      final archive = _activeArchive!;
      final clampedMs = targetMs.clamp(0, archive.row.durationMs);
      final targetIdx = _resolveArchiveOffsetIndex(archive.offsets, clampedMs);
      final off = archive.offsets[targetIdx];
      _activeUtteranceIndex = targetIdx;
      _currentIntraUtteranceMs = (clampedMs - off.startMs).clamp(
        0,
        off.endMs - off.startMs,
      );
      final targetUtt = _activeUtterances[targetIdx];
      onUtteranceRangeChanged?.call(
        targetUtt.firstSentenceOrder,
        targetUtt.lastSentenceOrder,
      );
      _emitPositionSeconds(clampedMs ~/ 1000);
      await _audioPlayer.seek(segmentIndex: 0, positionMs: clampedMs);
      if (resumePlayback && _isPaused) {
        await resume();
      }
      return;
    }

    final totalMs = _totalTimelineMs();
    final clampedMs = targetMs.clamp(0, totalMs);

    var targetIdx = 0;
    var inUttOffsetMs = 0;
    var acc = 0;
    for (var i = 0; i < _utteranceDurationsMs.length; i++) {
      final dur = _utteranceDurationsMs[i];
      if (clampedMs <= acc + dur || i == _utteranceDurationsMs.length - 1) {
        targetIdx = i;
        inUttOffsetMs = (clampedMs - acc).clamp(0, dur);
        break;
      }
      acc += dur;
    }

    final targetUtt = _activeUtterances[targetIdx];
    final queuePos = _queuedUtteranceIndices.indexOf(targetIdx);
    if (queuePos >= 0) {
      _waitingForTailAppend = false;
      _activeUtteranceIndex = targetIdx;
      _currentIntraUtteranceMs = inUttOffsetMs;
      onUtteranceRangeChanged?.call(
        targetUtt.firstSentenceOrder,
        targetUtt.lastSentenceOrder,
      );
      _emitPositionSeconds(clampedMs ~/ 1000);
      await _audioPlayer.seek(segmentIndex: queuePos, positionMs: inUttOffsetMs);
      if (resumePlayback && _isPaused) {
        await resume();
      }
      unawaited(
        _syncQueueWithCache(
          bookId: bookId,
          chapterId: chapterId,
          voiceId: _voiceIdProvider(),
          myGen: _generation,
          prefetchGen: _prefetchGeneration,
        ),
      );
      return;
    }

    _prefetchGeneration++;
    _waitingForTailAppend = false;
    _nextChapterWarmupCompleted = false;
    await _abortActiveLiveRemoteStream();
    _scheduler.cancelOwner('playback');
    await _waitPrefetchIdle();

    _activeUtteranceIndex = targetIdx;
    _currentIntraUtteranceMs = inUttOffsetMs;
    onUtteranceRangeChanged?.call(
      targetUtt.firstSentenceOrder,
      targetUtt.lastSentenceOrder,
    );
    _emitPositionSeconds(clampedMs ~/ 1000);

    if (resumePlayback) {
      await startChapterPlayback(
        bookId: bookId,
        chapterId: chapterId,
        startSentenceOrder: targetUtt.firstSentenceOrder,
        speed: _speed,
        startOffsetMs: inUttOffsetMs,
      );
    } else {
      _isRunning = false;
      _isPaused = false;
      try {
        await _audioPlayer.stop();
      } catch (_) {}
    }
  }

  Future<void> stop() async {
    _generation++;
    _prefetchGeneration++;
    _isRunning = false;
    _isPaused = false;
    _isArchiveMode = false;
    _isPrerenderingArchive = false;
    _activeArchive = null;
    _waitingForTailAppend = false;
    _nextChapterWarmupCompleted = false;
    _skippedUtteranceIndices.clear();
    _queuedUtteranceIndices.clear();
    _nextAppendUtteranceIndex = 0;
    _currentIntraUtteranceMs = 0;
    onBufferingChanged?.call(false, false);
    onPrerenderProgress?.call(0, 0);
    await _abortActiveLiveRemoteStream();
    _scheduler.cancelOwner('playback');
    await _waitPrefetchIdle();
    await _releaseProtectedChapter();
    try {
      await _audioPlayer.stop();
    } catch (_) {}
  }

  Future<ChapterArchiveRecord?> _prerenderFullChapterArchive({
    required String bookId,
    required String chapterId,
    required String voiceId,
    required String packingSignature,
    required List<PackedUtterance> utterances,
    required int myGen,
  }) async {
    final speakables = [
      for (var i = 0; i < utterances.length; i++)
        if (utterances[i].isSpeakable) (i, utterances[i]),
    ];
    final total = speakables.length;
    if (total == 0) return null;

    _isPrerenderingArchive = true;
    try {
      final cachedMap = await _cacheManager.lookupChapterUtteranceCaches(
        chapterId: chapterId,
        voiceId: voiceId,
        packingSignature: packingSignature,
      );
      if (_generation != myGen) return null;

      var done = speakables
          .where((e) => cachedMap.containsKey('${chapterId}_u_${e.$2.orderIndex}'))
          .length;
      onPrerenderProgress?.call(done, total);
      final engineReady = await ensureEngineReady();
      if (!engineReady || _generation != myGen) return null;

      for (final (_, utt) in speakables) {
        if (_generation != myGen) return null;
        final uttId = '${chapterId}_u_${utt.orderIndex}';
        if (cachedMap.containsKey(uttId)) {
          continue;
        }
        try {
          final cached = await _scheduler.getOrSynthesizeUtterance(
            ownerId: 'playback',
            priority: SynthesisPriority.high,
            bookId: bookId,
            chapterId: chapterId,
            utteranceId: uttId,
            voiceId: voiceId,
            packingSignature: packingSignature,
            speechText: utt.speechText,
            trailingPauseMs: utt.pauseMs,
          );
          if (_generation != myGen || cached == null) return null;
        } on SynthesisCancelledException {
          return null;
        }
        done++;
        onPrerenderProgress?.call(done, total);
      }

      if (_generation != myGen) return null;
      return await _cacheManager.assembleChapterArchive(
        bookId: bookId,
        chapterId: chapterId,
        voiceId: voiceId,
        packingSignature: packingSignature,
        utterances: utterances,
        defaultSampleRate: _activeSampleRate,
      );
    } finally {
      _isPrerenderingArchive = false;
    }
  }

  Future<void> dispose() async {
    await _cacheEventSub?.cancel();
    await _positionSub?.cancel();
    await stop();
  }
}
