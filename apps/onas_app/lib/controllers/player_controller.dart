import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/audio_cache_manager.dart';
import '../data/audiobook_repository.dart';
import '../epub/utterance_packer.dart';
import '../models/audiobook_models.dart';
import '../services/audio_player_backend.dart';
import '../services/engine_telemetry_tracker.dart';
import '../services/openai_remote_tts_client.dart';
import '../services/speech_service.dart';
import '../services/synthesis_scheduler.dart';
import 'chapter_playback_coordinator.dart';

/// Sentinel value for [PlayerController.sleepTimerMinutes] meaning
/// "stop playback when the current chapter finishes".
const int kSleepTimerEndOfChapter = -1;

/// Available offline voice presets surfaced in the player & voice manager.
const List<String> kOnasVoicePresets = [
  'Ngọc Huyền (VieNeu v3 Turbo)',
  'Minh Tuấn (Warm Narrator)',
  'Bình An (Storyteller)',
];

/// Available playback speeds (`0.8x` to `2.0x`).
const List<double> kOnasPlaybackSpeeds = [0.8, 1.0, 1.25, 1.5, 1.75, 2.0];

/// Manages active audiobook playback state, lazy chapter loading, sentence sync,
/// speed, seek, voice selection, and sleep timer.
class PlayerController extends ChangeNotifier {
  PlayerController({
    Audiobook? initialBook,
    this._repository,
    SpeechEngineService? speechService,
    AudioCacheManager? cacheManager,
    AudioPlayerBackend? audioPlayer,
    ChapterPlaybackCoordinator? coordinator,
    double initialSpeed = 1.0,
    String? initialVoice,
    AudioPlayerEngine initialAudioEngine = AudioPlayerEngine.soloud,
    Future<void> Function(AudioPlayerEngine)? onAudioEngineChanged,
    Future<String> Function()? assetRootResolver,
    EngineTelemetryTracker? telemetryTracker,
    SynthesisScheduler? synthesisScheduler,
    OpenAiRemoteTtsClient? remoteClient,
    TtsProviderMode Function()? providerModeProvider,
    RemoteTtsConfig Function()? remoteConfigProvider,
    String Function()? localVoiceIdProvider,
    int Function()? sampleRateProvider,
    Future<void> Function(String voiceId)? onRemoteVoiceChanged,
  }) : _cacheManager = cacheManager,
       _audioPlayer = audioPlayer,
       _audioPlayerEngine = initialAudioEngine,
       _onAudioEngineChanged = onAudioEngineChanged,
       _telemetryTracker = telemetryTracker,
       _providerModeProvider = providerModeProvider,
       _remoteConfigProvider = remoteConfigProvider,
       _localVoiceIdProvider = localVoiceIdProvider,
       _onRemoteVoiceChanged = onRemoteVoiceChanged,
       _speed = initialSpeed.clamp(0.8, 2.0),
       _selectedVoice =
           (initialVoice != null && kOnasVoicePresets.contains(initialVoice))
           ? initialVoice
           : kOnasVoicePresets.first {
    if (coordinator != null) {
      _coordinator = coordinator;
    } else if (speechService != null &&
        _repository != null &&
        cacheManager != null) {
      _coordinator = ChapterPlaybackCoordinator(
        speechService: speechService,
        audioPlayer: audioPlayer ?? JustAudioPlayerBackend(),
        repository: _repository,
        cacheManager: cacheManager,
        voiceIdProvider: () => effectiveVoiceId,
        sampleRateProvider: sampleRateProvider,
        assetRootResolver: assetRootResolver,
        telemetryTracker: _telemetryTracker,
        synthesisScheduler: synthesisScheduler,
        remoteClient: remoteClient,
        providerModeProvider: _providerModeProvider,
        remoteConfigProvider: _remoteConfigProvider,
        nextChapterIdProvider: () {
          final book = _activeBook;
          if (book == null || _chapterIndex + 1 >= book.chapters.length) {
            return null;
          }
          return book.chapters[_chapterIndex + 1].id;
        },
        shouldPrefetchNextChapter: () =>
            _sleepTimerMinutes != kSleepTimerEndOfChapter,
        onUtteranceRangeChanged: _handleUtteranceRangeChanged,
        onPositionSecondsChanged: _handlePositionSecondsChanged,
        onChapterFinished: _handleChapterFinished,
        onPlaybackError: _handlePlaybackError,
        onBufferingChanged: _handleBufferingChanged,
        onBufferedSecondsChanged: _handleBufferedSecondsChanged,
        onDurationSecondsChanged: _handleDurationSecondsChanged,
        onPrerenderProgress: _handlePrerenderProgress,
      );
    }
    if (initialBook != null) {
      loadBook(initialBook, autoPlay: false, restoreProgress: true);
    }
  }

  final AudiobookRepository? _repository;
  final AudioCacheManager? _cacheManager;
  final AudioPlayerBackend? _audioPlayer;
  final Future<void> Function(AudioPlayerEngine)? _onAudioEngineChanged;
  final EngineTelemetryTracker? _telemetryTracker;
  final TtsProviderMode Function()? _providerModeProvider;
  final RemoteTtsConfig Function()? _remoteConfigProvider;
  final String Function()? _localVoiceIdProvider;
  final Future<void> Function(String voiceId)? _onRemoteVoiceChanged;
  ChapterPlaybackCoordinator? _coordinator;

  Audiobook? _activeBook;
  int _chapterIndex = 0;
  int _sentenceIndex = 0;
  int _activeRangeStart = 0;
  int _activeRangeEnd = 0;
  int _positionInChapterSeconds = 0;
  bool _isPlaying = false;
  double _speed;
  String _selectedVoice;
  AudioPlayerEngine _audioPlayerEngine;
  int? _sleepTimerMinutes;
  int? _sleepRemainingSeconds;
  Timer? _sleepTimer;
  String? _playbackError;
  bool _isChapterPinned = false;
  bool _isInitializingEngine = false;
  bool _isBuffering = false;
  int _bufferedSecondsInChapter = 0;
  int? _chapterDurationSecondsOverride;
  int _prerenderDoneCount = 0;
  int _prerenderTotalCount = 0;

  Audiobook? get activeBook => _activeBook;
  int get chapterIndex => _chapterIndex;
  int get sentenceIndex => _sentenceIndex;
  int get activeRangeStart => _activeRangeStart;
  int get activeRangeEnd => _activeRangeEnd;
  int get positionInChapterSeconds => _positionInChapterSeconds;
  bool get isPlaying => _isPlaying;
  double get speed => _speed;
  String get selectedVoice => _selectedVoice;
  AudioPlayerEngine get audioPlayerEngine => _audioPlayerEngine;
  int? get sleepTimerMinutes => _sleepTimerMinutes;
  int? get sleepRemainingSeconds => _sleepRemainingSeconds;
  String? get playbackError => _playbackError;
  bool get isChapterPinned => _isChapterPinned;
  bool get isInitializingEngine => _isInitializingEngine;
  bool get isBuffering => _isBuffering;
  int get bufferedSecondsInChapter => _bufferedSecondsInChapter;
  int get prerenderDoneCount => _prerenderDoneCount;
  int get prerenderTotalCount => _prerenderTotalCount;
  bool get isPrerenderingChapter => _prerenderTotalCount > 0;
  EngineTelemetryTracker? get telemetryTracker => _telemetryTracker;
  bool get isRemoteMode =>
      (_providerModeProvider?.call() ?? TtsProviderMode.local) ==
      TtsProviderMode.remoteOpenAi;
  String get effectiveVoiceId {
    if (isRemoteMode) {
      final cfg = _remoteConfigProvider?.call();
      if (cfg != null) return cfg.namespacedVoiceId;
    }
    return _localVoiceIdProvider?.call() ?? voiceIdForPreset(_selectedVoice);
  }

  List<({String id, String title, String? subtitle})> get availableVoices {
    if (isRemoteMode) {
      final cfg = _remoteConfigProvider?.call();
      final cached = cfg?.cachedVoices ?? const <RemoteVoiceOption>[];
      if (cached.isNotEmpty) {
        return [
          for (final v in cached)
            (
              id: v.id,
              title: v.shortName,
              subtitle: (v.label != null && v.label != v.shortName)
                  ? v.label
                  : null,
            ),
        ];
      }
      final current = cfg?.voice.trim() ?? '';
      if (current.isNotEmpty) {
        return [(id: current, title: current, subtitle: null)];
      }
      return const [];
    }
    return [for (final p in kOnasVoicePresets) (id: p, title: p, subtitle: null)];
  }

  String get activeVoiceSelectionId {
    if (isRemoteMode) {
      return _remoteConfigProvider?.call().effectiveVoice ?? '';
    }
    return _selectedVoice;
  }

  String get activeVoiceShortLabel {
    if (isRemoteMode) {
      final cfg = _remoteConfigProvider?.call();
      final activeId = cfg?.voice.trim() ?? '';
      final match = cfg?.cachedVoices.where((v) => v.id == activeId).firstOrNull;
      if (match != null) return match.shortName;
      return activeId.isNotEmpty ? activeId : 'Giọng API';
    }
    return _selectedVoice.split('(').first.trim();
  }

  bool get shouldShowSlowDeviceBanner =>
      !isRemoteMode &&
      (_telemetryTracker?.shouldPrerenderChapter ?? false) &&
      _telemetryTracker?.policy == PlaybackSynthesisPolicy.auto;
  bool get hasPreviousChapter => _chapterIndex > 0;
  bool get hasNextChapter =>
      _activeBook != null && _chapterIndex + 1 < _activeBook!.chapters.length;

  static String voiceIdForPreset(String preset) {
    if (preset.startsWith('Ngọc Huyền')) return 'ngoc_huyen';
    if (preset.startsWith('Minh Tuấn')) return 'minh_tuan';
    if (preset.startsWith('Bình An')) return 'binh_an';
    return 'ngoc_huyen';
  }

  Chapter? get activeChapter {
    final book = _activeBook;
    if (book == null || book.chapters.isEmpty) return null;
    return book.chapters[_chapterIndex.clamp(0, book.chapters.length - 1)];
  }

  Sentence? get activeSentence {
    final chapter = activeChapter;
    if (chapter == null || chapter.sentences.isEmpty) return null;
    return chapter.sentences[_sentenceIndex.clamp(
      0,
      chapter.sentences.length - 1,
    )];
  }

  int get chapterDurationSeconds =>
      _chapterDurationSecondsOverride ??
      (activeChapter?.totalDurationSeconds ?? 0);

  /// Opens [book] from the Library, preserving live chapter/sentence state
  /// and resuming if paused when [book] is already loaded as the active book.
  void openOrResumeBook(Audiobook book) {
    if (_activeBook?.id == book.id) {
      if (!_isPlaying) {
        _isPlaying = true;
        _playbackError = null;
        notifyListeners();
        if ((activeChapter?.sentences.isEmpty ?? true) &&
            _repository != null) {
          unawaited(_ensureActiveChapterLoaded(startIfPlaying: true));
        } else {
          unawaited(_resumeOrStartPlayback());
        }
      }
      return;
    }
    loadBook(book, autoPlay: true, restoreProgress: true);
  }

  void loadBook(
    Audiobook book, {
    bool autoPlay = true,
    bool restoreProgress = true,
  }) {
    _activeBook = book;
    if (restoreProgress && book.chapters.isNotEmpty) {
      _chapterIndex = book.currentChapterIndex.clamp(
        0,
        book.chapters.length - 1,
      );
      _sentenceIndex = book.currentSentenceIndex < 0
          ? 0
          : book.currentSentenceIndex;
    } else {
      _chapterIndex = 0;
      _sentenceIndex = 0;
    }
    _positionInChapterSeconds = 0;
    _bufferedSecondsInChapter = 0;
    _chapterDurationSecondsOverride = null;
    _activeRangeStart = _sentenceIndex;
    _activeRangeEnd = _sentenceIndex;
    _playbackError = null;
    _isPlaying = autoPlay;
    notifyListeners();

    if (_repository != null) {
      unawaited(_repository.saveActiveBookId(book.id));
    }
    unawaited(_ensureActiveChapterLoaded(startIfPlaying: autoPlay));
  }

  Future<void> _ensureActiveChapterLoaded({bool startIfPlaying = false}) async {
    final book = _activeBook;
    final repo = _repository;
    if (book == null || repo == null || book.chapters.isEmpty) return;

    final chIdx = _chapterIndex.clamp(0, book.chapters.length - 1);
    final chapter = book.chapters[chIdx];
    if (chapter.sentences.isNotEmpty) {
      _sentenceIndex = _sentenceIndex.clamp(0, chapter.sentences.length - 1);
      _activeRangeStart = _sentenceIndex;
      _activeRangeEnd = _sentenceIndex;
      _positionInChapterSeconds = _offsetForSentence(chapter, _sentenceIndex);
      notifyListeners();
      unawaited(_refreshChapterPinState());
      if (startIfPlaying && _isPlaying) {
        unawaited(_startCoordinatorPlayback());
      }
      return;
    }

    final loadedSentences = await repo.loadChapterSentences(chapter.id);
    if (_activeBook?.id != book.id || _chapterIndex != chIdx) return;

    final updatedChapters = List<Chapter>.of(book.chapters);
    updatedChapters[chIdx] = chapter.copyWith(sentences: loadedSentences);
    _activeBook = book.copyWith(chapters: updatedChapters);
    if (loadedSentences.isNotEmpty) {
      _sentenceIndex = _sentenceIndex.clamp(0, loadedSentences.length - 1);
      _activeRangeStart = _sentenceIndex;
      _activeRangeEnd = _sentenceIndex;
      _positionInChapterSeconds = _offsetForSentence(
        updatedChapters[chIdx],
        _sentenceIndex,
      );
    } else {
      _sentenceIndex = 0;
      _activeRangeStart = 0;
      _activeRangeEnd = 0;
      _positionInChapterSeconds = 0;
    }
    notifyListeners();
    unawaited(_refreshChapterPinState());
    if (startIfPlaying && _isPlaying) {
      unawaited(_startCoordinatorPlayback());
    }
  }

  void togglePlayPause() {
    if (_activeBook == null) return;
    _isPlaying = !_isPlaying;
    _playbackError = null;
    notifyListeners();
    if (_isPlaying) {
      unawaited(_resumeOrStartPlayback());
    } else {
      unawaited(_coordinator?.pause());
    }
  }

  void selectChapter(int index) {
    final book = _activeBook;
    if (book == null || index < 0 || index >= book.chapters.length) return;
    _chapterIndex = index;
    _sentenceIndex = 0;
    _activeRangeStart = 0;
    _activeRangeEnd = 0;
    _positionInChapterSeconds = 0;
    _bufferedSecondsInChapter = 0;
    _chapterDurationSecondsOverride = null;
    _playbackError = null;
    notifyListeners();
    _persistProgress();
    unawaited(_coordinator?.stop());
    unawaited(_ensureActiveChapterLoaded(startIfPlaying: _isPlaying));
  }

  void previousChapter() {
    if (!hasPreviousChapter) return;
    selectChapter(_chapterIndex - 1);
  }

  void nextChapter() {
    if (!hasNextChapter) return;
    selectChapter(_chapterIndex + 1);
  }

  void retryPlayback() {
    if (_activeBook == null) return;
    _playbackError = null;
    _isPlaying = true;
    notifyListeners();
    unawaited(_startCoordinatorPlayback());
  }

  void selectSentence(int index) {
    final chapter = activeChapter;
    if (chapter == null || index < 0 || index >= chapter.sentences.length) {
      return;
    }
    _sentenceIndex = index;
    _activeRangeStart = index;
    _activeRangeEnd = index;
    _positionInChapterSeconds = _offsetForSentence(chapter, index);
    _playbackError = null;
    notifyListeners();
    _persistProgress();
    if (_isPlaying) {
      unawaited(_startCoordinatorPlayback());
    }
  }

  void nextSentence() {
    final chapter = activeChapter;
    final book = _activeBook;
    if (chapter == null || book == null) return;

    if (_sentenceIndex + 1 < chapter.sentences.length) {
      selectSentence(_sentenceIndex + 1);
    } else if (_chapterIndex + 1 < book.chapters.length) {
      selectChapter(_chapterIndex + 1);
    } else {
      _isPlaying = false;
      notifyListeners();
    }
  }

  void seekBySeconds(int deltaSeconds) {
    final chapter = activeChapter;
    if (chapter == null || chapter.sentences.isEmpty) return;

    final coordinator = _coordinator;
    if (coordinator != null && coordinator.activeUtterances.isNotEmpty) {
      unawaited(
        coordinator.seekRelativeMs(
          deltaMs: deltaSeconds * 1000,
          resumePlayback: _isPlaying,
        ),
      );
      return;
    }

    final maxSec = chapter.totalDurationSeconds;
    _seekFallbackToSeconds(
      chapter,
      (_positionInChapterSeconds + deltaSeconds).clamp(0, maxSec),
    );
  }

  /// Seeks to an absolute millisecond offset in the active chapter (used by
  /// OS lock screen / notification / SMTC timeline scrubbers).
  void seekToChapterPositionMs(int positionMs) {
    final chapter = activeChapter;
    if (chapter == null || chapter.sentences.isEmpty) return;

    final coordinator = _coordinator;
    if (coordinator != null && coordinator.activeUtterances.isNotEmpty) {
      unawaited(
        coordinator.seekToChapterMs(
          targetMs: positionMs,
          resumePlayback: _isPlaying,
        ),
      );
      return;
    }

    final maxSec = chapter.totalDurationSeconds;
    _seekFallbackToSeconds(chapter, (positionMs ~/ 1000).clamp(0, maxSec));
  }

  void _seekFallbackToSeconds(Chapter chapter, int target) {
    _positionInChapterSeconds = target;
    _sentenceIndex = _sentenceIndexForOffset(chapter, target);
    _activeRangeStart = _sentenceIndex;
    _activeRangeEnd = _sentenceIndex;
    notifyListeners();
    _persistProgress();
    if (_isPlaying) {
      unawaited(_startCoordinatorPlayback());
    }
  }

  void setSpeed(double value) {
    final clamped = value.clamp(0.8, 2.0);
    if (_speed == clamped) return;
    _speed = clamped;
    notifyListeners();
    unawaited(_coordinator?.setSpeed(clamped));
    if (_repository != null) {
      unawaited(_repository.savePlaybackSpeed(clamped));
    }
  }

  void setVoice(String voice) {
    if (_selectedVoice == voice) return;
    _selectedVoice = voice;
    notifyListeners();
    if (_repository != null) {
      unawaited(_repository.saveSelectedVoice(voice));
    }
    unawaited(_refreshChapterPinState());
    if (_isPlaying) {
      unawaited(_startCoordinatorPlayback());
    }
  }

  Future<void> selectVoiceOption(String voiceIdOrPreset) async {
    if (!isRemoteMode) {
      setVoice(voiceIdOrPreset);
      return;
    }
    final current = _remoteConfigProvider?.call().voice.trim() ?? '';
    if (current == voiceIdOrPreset.trim()) return;
    await _onRemoteVoiceChanged?.call(voiceIdOrPreset.trim());
    notifyListeners();
    await _refreshChapterPinState();
    if (_isPlaying) {
      await _startCoordinatorPlayback();
    }
  }

  Future<void> onProviderOrRemoteConfigChanged() async {
    final wasPlaying = _isPlaying;
    _isPlaying = false;
    _isInitializingEngine = false;
    _isBuffering = false;
    _playbackError = null;
    notifyListeners();
    if (wasPlaying || (_coordinator?.isRunning ?? false)) {
      try {
        await _coordinator?.stop();
      } catch (_) {}
    }
    await _refreshChapterPinState();
  }

  Future<void> setAudioPlayerEngine(AudioPlayerEngine engine) async {
    if (_audioPlayerEngine == engine) return;
    _audioPlayerEngine = engine;
    _isPlaying = false;
    notifyListeners();
    await _repository?.saveAudioPlayerEngine(engine);
    try {
      await _coordinator?.stop();
    } catch (e) {
      debugPrint('[OnasAudioEngine] coordinator stop failed: $e');
    }
    final player = _audioPlayer;
    if (player is SwitchableAudioPlayerBackend) {
      try {
        await player.switchEngine(engine);
      } catch (e) {
        debugPrint('[OnasAudioEngine] switchEngine failed: $e');
      }
    }
    try {
      await _onAudioEngineChanged?.call(engine);
    } catch (e) {
      debugPrint('[OnasAudioEngine] listener sync failed: $e');
    }
  }

  void setSleepTimer(int? minutes) {
    _sleepTimer?.cancel();
    _sleepTimer = null;

    if (minutes == null) {
      _sleepTimerMinutes = null;
      _sleepRemainingSeconds = null;
      notifyListeners();
      return;
    }

    if (minutes == kSleepTimerEndOfChapter) {
      _sleepTimerMinutes = kSleepTimerEndOfChapter;
      _sleepRemainingSeconds = null;
      notifyListeners();
      return;
    }

    final clampedMinutes = minutes.clamp(1, 240);
    _sleepTimerMinutes = clampedMinutes;
    _sleepRemainingSeconds = clampedMinutes * 60;
    notifyListeners();

    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final rem = _sleepRemainingSeconds;
      if (rem == null) {
        timer.cancel();
        return;
      }
      if (rem <= 1) {
        timer.cancel();
        _sleepTimer = null;
        _sleepTimerMinutes = null;
        _sleepRemainingSeconds = null;
        _isPlaying = false;
        notifyListeners();
        unawaited(_coordinator?.stop());
      } else {
        _sleepRemainingSeconds = rem - 1;
        notifyListeners();
      }
    });
  }

  Future<void> toggleChapterPinned() async {
    final cache = _cacheManager;
    final chapter = activeChapter;
    final repo = _repository;
    if (cache == null || chapter == null || repo == null) return;
    final utterances = await repo.loadOrRepackUtterances(chapter.id);
    if (utterances.isEmpty) return;
    final nextPinned = !_isChapterPinned;
    await cache.setChapterPinned(
      chapterId: chapter.id,
      voiceId: effectiveVoiceId,
      packingSignature: const UtterancePackingConfig().signature,
      pinned: nextPinned,
    );
    _isChapterPinned = nextPinned;
    notifyListeners();
  }

  Future<void> _refreshChapterPinState() async {
    final cache = _cacheManager;
    final chapter = activeChapter;
    final repo = _repository;
    if (cache == null || chapter == null || repo == null) return;
    final utterances = await repo.loadOrRepackUtterances(chapter.id);
    if (utterances.isEmpty) return;
    final pinned = await cache.isChapterPinned(
      chapterId: chapter.id,
      voiceId: effectiveVoiceId,
      packingSignature: const UtterancePackingConfig().signature,
    );
    if (_isChapterPinned != pinned) {
      _isChapterPinned = pinned;
      notifyListeners();
    }
  }

  Future<void> _resumeOrStartPlayback() async {
    final coordinator = _coordinator;
    if (coordinator == null) return;
    final resumed = await coordinator.resume();
    if (!resumed) {
      await _startCoordinatorPlayback();
    }
  }

  Future<void> _startCoordinatorPlayback() async {
    final coordinator = _coordinator;
    final book = _activeBook;
    final chapter = activeChapter;
    if (coordinator == null || book == null || chapter == null) return;
    await coordinator.startChapterPlayback(
      bookId: book.id,
      chapterId: chapter.id,
      startSentenceOrder: _sentenceIndex,
      speed: _speed,
    );
  }

  void _handleUtteranceRangeChanged(int firstOrder, int lastOrder) {
    final chapter = activeChapter;
    if (chapter == null) return;
    final maxIdx = chapter.sentences.isEmpty ? 0 : chapter.sentences.length - 1;
    _activeRangeStart = firstOrder.clamp(0, maxIdx);
    _activeRangeEnd = lastOrder.clamp(_activeRangeStart, maxIdx);
    _sentenceIndex = _activeRangeStart;
    if (_coordinator == null) {
      _positionInChapterSeconds = _offsetForSentence(chapter, _sentenceIndex);
    }
    notifyListeners();
    _persistProgress();
  }

  void _handlePositionSecondsChanged(int seconds) {
    final safe = seconds < 0 ? 0 : seconds;
    if (_positionInChapterSeconds == safe) return;
    _positionInChapterSeconds = safe;
    notifyListeners();
  }

  Future<void> _handleChapterFinished() async {
    final book = _activeBook;
    if (book == null) return;

    if (_sleepTimerMinutes == kSleepTimerEndOfChapter) {
      _sleepTimerMinutes = null;
      _sleepRemainingSeconds = null;
      _isPlaying = false;
      notifyListeners();
      return;
    }

    if (_chapterIndex + 1 < book.chapters.length) {
      selectChapter(_chapterIndex + 1);
    } else {
      _isPlaying = false;
      notifyListeners();
    }
  }

  void _handlePlaybackError(String message) {
    _playbackError = message;
    _isPlaying = false;
    _isInitializingEngine = false;
    _isBuffering = false;
    notifyListeners();
  }

  void _handleBufferingChanged(bool isInitializing, bool isBuffering) {
    if (_isInitializingEngine == isInitializing && _isBuffering == isBuffering) {
      return;
    }
    _isInitializingEngine = isInitializing;
    _isBuffering = isBuffering;
    notifyListeners();
  }

  void _handleBufferedSecondsChanged(int bufferedSeconds) {
    if (_bufferedSecondsInChapter == bufferedSeconds) return;
    _bufferedSecondsInChapter = bufferedSeconds;
    notifyListeners();
  }

  void _handleDurationSecondsChanged(int durationSeconds) {
    final safe = durationSeconds < 0 ? 0 : durationSeconds;
    if (_chapterDurationSecondsOverride == safe) return;
    _chapterDurationSecondsOverride = safe;
    notifyListeners();
  }

  void _handlePrerenderProgress(int done, int total) {
    if (_prerenderDoneCount == done && _prerenderTotalCount == total) return;
    _prerenderDoneCount = done;
    _prerenderTotalCount = total;
    notifyListeners();
  }

  @override
  void dispose() {
    _sleepTimer?.cancel();
    unawaited(_coordinator?.dispose());
    super.dispose();
  }

  void _persistProgress() {
    final book = _activeBook;
    final repo = _repository;
    if (book == null || repo == null || book.chapters.isEmpty) return;

    final chCount = book.chapters.length;
    final ch = activeChapter;
    final sentFrac = (ch != null && ch.sentences.isNotEmpty)
        ? (_sentenceIndex + 1) / ch.sentences.length
        : 0.0;
    final progress = ((_chapterIndex + sentFrac) / chCount).clamp(0.0, 1.0);

    unawaited(
      repo.saveReadingProgress(
        bookId: book.id,
        chapterIndex: _chapterIndex,
        sentenceIndex: _sentenceIndex,
        progress: progress,
      ),
    );
  }

  int _offsetForSentence(Chapter chapter, int sentenceIdx) {
    var acc = 0;
    for (var i = 0; i < sentenceIdx && i < chapter.sentences.length; i++) {
      acc += chapter.sentences[i].durationSeconds;
    }
    return acc;
  }

  int _sentenceIndexForOffset(Chapter chapter, int seconds) {
    var acc = 0;
    for (var i = 0; i < chapter.sentences.length; i++) {
      acc += chapter.sentences[i].durationSeconds;
      if (seconds < acc) return i;
    }
    return chapter.sentences.length - 1;
  }

  /// Formats seconds as `MM:SS` for tabular display.
  static String formatDuration(int totalSeconds) {
    final safe = totalSeconds < 0 ? 0 : totalSeconds;
    final mins = (safe ~/ 60).toString().padLeft(2, '0');
    final secs = (safe % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }
}
