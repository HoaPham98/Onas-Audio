import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/audio_cache_manager.dart';
import '../data/audiobook_repository.dart';
import '../epub/utterance_packer.dart';
import '../models/audiobook_models.dart';
import '../services/engine_telemetry_tracker.dart';
import '../services/speech_service.dart';
import '../services/synthesis_scheduler.dart';

/// Manages pauseable, resumable background pre-rendering of multiple chapters
/// into pinned offline `chapter.wav` archives.
class PreRenderQueueController extends ChangeNotifier {
  PreRenderQueueController({
    required SpeechEngineService speechService,
    required AudiobookRepository repository,
    required AudioCacheManager cacheManager,
    EngineTelemetryTracker? telemetryTracker,
    SynthesisScheduler? synthesisScheduler,
    String Function()? voiceIdProvider,
    int Function()? sampleRateProvider,
    Future<String> Function()? assetRootResolver,
    void Function(String bookId, String chapterId, int durationSeconds)?
    onChapterDurationUpdated,
  }) : _speech = speechService,
       _repository = repository,
       _cacheManager = cacheManager,
       _telemetryTracker = telemetryTracker,
       _voiceIdProvider = voiceIdProvider ?? (() => 'ngoc_huyen'),
       _sampleRateProvider = sampleRateProvider,
       _assetRootResolver = assetRootResolver,
       _onChapterDurationUpdated = onChapterDurationUpdated {
    _scheduler =
        synthesisScheduler ??
        SynthesisScheduler(
          speechService: _speech,
          cacheManager: _cacheManager,
          telemetryTracker: _telemetryTracker,
          assetRootResolver: _assetRootResolver,
        );
  }

  final SpeechEngineService _speech;
  final AudiobookRepository _repository;
  final AudioCacheManager _cacheManager;
  final EngineTelemetryTracker? _telemetryTracker;
  late final SynthesisScheduler _scheduler;
  final String Function() _voiceIdProvider;
  final int Function()? _sampleRateProvider;
  final Future<String> Function()? _assetRootResolver;
  final void Function(String bookId, String chapterId, int durationSeconds)?
  _onChapterDurationUpdated;

  final List<Chapter> _queue = <Chapter>[];
  final Set<String> _cachedChapterIds = <String>{};

  String? _bookId;
  String _bookTitle = '';
  bool _isRunning = false;
  bool _isPaused = false;
  bool _cancelRequested = false;
  int _totalChapters = 0;
  int _completedChapters = 0;
  String? _currentChapterTitle;
  int _currentUttDone = 0;
  int _currentUttTotal = 0;
  String? _errorMessage;

  bool get isActive => _isRunning || _isPaused;
  bool get isRunning => _isRunning;
  bool get isPaused => _isPaused;
  String? get bookId => _bookId;
  String get bookTitle => _bookTitle;
  int get totalChapters => _totalChapters;
  int get completedChapters => _completedChapters;
  String? get currentChapterTitle => _currentChapterTitle;
  int get currentUttDone => _currentUttDone;
  int get currentUttTotal => _currentUttTotal;
  String? get errorMessage => _errorMessage;

  bool isChapterCached(String chapterId) =>
      _cachedChapterIds.contains(chapterId);

  double get overallProgress {
    if (_totalChapters <= 0) return 0;
    final currentFrac = _currentUttTotal > 0
        ? (_currentUttDone / _currentUttTotal).clamp(0.0, 1.0)
        : 0.0;
    return ((_completedChapters + currentFrac) / _totalChapters).clamp(
      0.0,
      1.0,
    );
  }

  Future<void> refreshCachedChapters(Audiobook book) async {
    final voiceId = _voiceIdProvider();
    const sig = UtterancePackingConfig();
    final found = <String>{};
    for (final ch in book.chapters) {
      final archive = await _cacheManager.lookupChapterArchive(
        chapterId: ch.id,
        voiceId: voiceId,
        packingSignature: sig.signature,
      );
      if (archive != null) {
        found.add(ch.id);
      }
    }
    _cachedChapterIds
      ..clear()
      ..addAll(found);
    notifyListeners();
  }

  Future<void> enqueueChapters({
    required Audiobook book,
    required List<Chapter> chapters,
  }) async {
    if (chapters.isEmpty) return;
    _cancelRequested = false;
    _errorMessage = null;
    _bookId = book.id;
    _bookTitle = book.title;
    _queue
      ..clear()
      ..addAll(chapters);
    _totalChapters = chapters.length;
    _completedChapters = 0;
    _currentChapterTitle = null;
    _currentUttDone = 0;
    _currentUttTotal = 0;
    _isPaused = false;
    _isRunning = true;
    notifyListeners();

    await _processQueue();
  }

  void pause() {
    if (!_isRunning || _isPaused) return;
    _isPaused = true;
    _isRunning = false;
    _scheduler.cancelOwner('prerender');
    notifyListeners();
  }

  Future<void> resume() async {
    if (!_isPaused || _queue.isEmpty) return;
    _isPaused = false;
    _isRunning = true;
    _errorMessage = null;
    notifyListeners();
    await _processQueue();
  }

  void cancel() {
    _cancelRequested = true;
    _isRunning = false;
    _isPaused = false;
    _queue.clear();
    _currentChapterTitle = null;
    _currentUttDone = 0;
    _currentUttTotal = 0;
    _scheduler.cancelOwner('prerender');
    notifyListeners();
  }

  Future<void> _processQueue() async {
    try {
      await _ensureEngineReady();
      final voiceId = _voiceIdProvider();
      final settings = await _repository.loadAppSettings();
      final sig = settings.packingConfig.signature;

      while (_queue.isNotEmpty &&
          _isRunning &&
          !_isPaused &&
          !_cancelRequested) {
        final chapter = _queue.first;
        _currentChapterTitle = chapter.title;
        _currentUttDone = 0;
        _currentUttTotal = 0;
        notifyListeners();

        final existing = await _cacheManager.lookupChapterArchive(
          chapterId: chapter.id,
          voiceId: voiceId,
          packingSignature: sig,
        );
        if (existing != null) {
          _cachedChapterIds.add(chapter.id);
          await _cacheManager.setChapterPinned(
            chapterId: chapter.id,
            voiceId: voiceId,
            packingSignature: sig,
            pinned: true,
          );
          _queue.removeAt(0);
          _completedChapters++;
          notifyListeners();
          continue;
        }

        final utterances = await _repository.loadOrRepackUtterances(
          chapter.id,
          config: settings.packingConfig,
        );
        final speakables = utterances.where((u) => u.isSpeakable).toList();
        final cachedMap = await _cacheManager.lookupChapterUtteranceCaches(
          chapterId: chapter.id,
          voiceId: voiceId,
          packingSignature: sig,
        );
        _currentUttTotal = speakables.length;
        _currentUttDone = speakables
            .where(
              (u) => cachedMap.containsKey('${chapter.id}_u_${u.orderIndex}'),
            )
            .length;
        notifyListeners();

        for (final utt in speakables) {
          if (!_isRunning || _isPaused || _cancelRequested) {
            return;
          }
          final uttId = '${chapter.id}_u_${utt.orderIndex}';
          if (cachedMap.containsKey(uttId)) {
            final row = cachedMap[uttId]!;
            if (!row.pinned) {
              await _cacheManager.recordUtteranceCache(
                bookId: _bookId!,
                chapterId: chapter.id,
                utteranceId: uttId,
                voiceId: voiceId,
                packingSignature: sig,
                filePath: row.filePath,
                durationMs: row.durationMs,
                sizeBytes: row.sizeBytes,
                pinned: true,
              );
            }
            continue;
          }

          while (_isRunning && !_isPaused && !_cancelRequested) {
            try {
              final cached = await _scheduler.getOrSynthesizeUtterance(
                ownerId: 'prerender',
                priority: SynthesisPriority.low,
                bookId: _bookId!,
                chapterId: chapter.id,
                utteranceId: uttId,
                voiceId: voiceId,
                packingSignature: sig,
                speechText: utt.speechText,
                trailingPauseMs: utt.pauseMs,
                pinned: true,
              );
              if (!_isRunning || _isPaused || _cancelRequested) {
                return;
              }
              if (cached == null) {
                throw StateError('Không thể tạo âm thanh cho ${chapter.title}');
              }
              _currentUttDone++;
              notifyListeners();
              break;
            } on SynthesisPreemptedException {
              await _scheduler.waitForHighPriorityIdle();
              continue;
            } on SynthesisCancelledException {
              return;
            }
          }
        }

        if (!_isRunning || _isPaused || _cancelRequested) {
          return;
        }

        final assembled = await _cacheManager.assembleChapterArchive(
          bookId: _bookId!,
          chapterId: chapter.id,
          voiceId: voiceId,
          packingSignature: sig,
          utterances: utterances,
          defaultSampleRate: _sampleRateProvider?.call() ?? 48000,
        );
        if (assembled != null) {
          await _cacheManager.setChapterPinned(
            chapterId: chapter.id,
            voiceId: voiceId,
            packingSignature: sig,
            pinned: true,
          );
          _cachedChapterIds.add(chapter.id);
          final actualSec = (assembled.row.durationMs / 1000).round();
          if (actualSec > 0) {
            await _repository.updateChapterDurationSeconds(
              chapterId: chapter.id,
              durationSeconds: actualSec,
            );
            _onChapterDurationUpdated?.call(_bookId!, chapter.id, actualSec);
          }
        }
        _queue.removeAt(0);
        _completedChapters++;
        notifyListeners();
      }

      if (_queue.isEmpty && !_isPaused && !_cancelRequested) {
        _isRunning = false;
        _currentChapterTitle = null;
        notifyListeners();
      }
    } catch (e) {
      _isRunning = false;
      _errorMessage = '$e';
      notifyListeners();
    }
  }

  Future<void> _ensureEngineReady() async {
    final ready = await _scheduler.ensureEngineReady();
    if (!ready) {
      throw StateError('Thiếu dữ liệu giọng đọc offline.');
    }
  }
}
