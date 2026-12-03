import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/audiobook_repository.dart';
import '../models/audiobook_models.dart';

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
    double initialSpeed = 1.0,
    String? initialVoice,
  }) : _speed = initialSpeed.clamp(0.8, 2.0),
       _selectedVoice =
           (initialVoice != null && kOnasVoicePresets.contains(initialVoice))
           ? initialVoice
           : kOnasVoicePresets.first {
    if (initialBook != null) {
      loadBook(initialBook, autoPlay: false, restoreProgress: true);
    }
  }

  final AudiobookRepository? _repository;
  Audiobook? _activeBook;
  int _chapterIndex = 0;
  int _sentenceIndex = 0;
  int _positionInChapterSeconds = 0;
  bool _isPlaying = false;
  double _speed;
  String _selectedVoice;
  int? _sleepTimerMinutes;

  Audiobook? get activeBook => _activeBook;
  int get chapterIndex => _chapterIndex;
  int get sentenceIndex => _sentenceIndex;
  int get positionInChapterSeconds => _positionInChapterSeconds;
  bool get isPlaying => _isPlaying;
  double get speed => _speed;
  String get selectedVoice => _selectedVoice;
  int? get sleepTimerMinutes => _sleepTimerMinutes;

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

  int get chapterDurationSeconds => activeChapter?.totalDurationSeconds ?? 0;

  void loadBook(
    Audiobook book, {
    bool autoPlay = true,
    bool restoreProgress = false,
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
    _isPlaying = autoPlay;
    notifyListeners();

    if (_repository != null) {
      unawaited(_repository.saveActiveBookId(book.id));
    }
    unawaited(_ensureActiveChapterLoaded());
  }

  Future<void> _ensureActiveChapterLoaded() async {
    final book = _activeBook;
    final repo = _repository;
    if (book == null || repo == null || book.chapters.isEmpty) return;

    final chIdx = _chapterIndex.clamp(0, book.chapters.length - 1);
    final chapter = book.chapters[chIdx];
    if (chapter.sentences.isNotEmpty) {
      _sentenceIndex = _sentenceIndex.clamp(0, chapter.sentences.length - 1);
      _positionInChapterSeconds = _offsetForSentence(chapter, _sentenceIndex);
      notifyListeners();
      return;
    }

    final loadedSentences = await repo.loadChapterSentences(chapter.id);
    if (_activeBook?.id != book.id || _chapterIndex != chIdx) return;

    final updatedChapters = List<Chapter>.of(book.chapters);
    updatedChapters[chIdx] = chapter.copyWith(sentences: loadedSentences);
    _activeBook = book.copyWith(chapters: updatedChapters);
    if (loadedSentences.isNotEmpty) {
      _sentenceIndex = _sentenceIndex.clamp(0, loadedSentences.length - 1);
      _positionInChapterSeconds = _offsetForSentence(
        updatedChapters[chIdx],
        _sentenceIndex,
      );
    } else {
      _sentenceIndex = 0;
      _positionInChapterSeconds = 0;
    }
    notifyListeners();
  }

  void togglePlayPause() {
    if (_activeBook == null) return;
    _isPlaying = !_isPlaying;
    notifyListeners();
  }

  void selectChapter(int index) {
    final book = _activeBook;
    if (book == null || index < 0 || index >= book.chapters.length) return;
    _chapterIndex = index;
    _sentenceIndex = 0;
    _positionInChapterSeconds = 0;
    notifyListeners();
    _persistProgress();
    unawaited(_ensureActiveChapterLoaded());
  }

  void selectSentence(int index) {
    final chapter = activeChapter;
    if (chapter == null || index < 0 || index >= chapter.sentences.length) {
      return;
    }
    _sentenceIndex = index;
    _positionInChapterSeconds = _offsetForSentence(chapter, index);
    notifyListeners();
    _persistProgress();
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

    final maxSec = chapter.totalDurationSeconds;
    final target = (_positionInChapterSeconds + deltaSeconds).clamp(0, maxSec);
    _positionInChapterSeconds = target;
    _sentenceIndex = _sentenceIndexForOffset(chapter, target);
    notifyListeners();
    _persistProgress();
  }

  void setSpeed(double value) {
    final clamped = value.clamp(0.8, 2.0);
    if (_speed == clamped) return;
    _speed = clamped;
    notifyListeners();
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
  }

  void setSleepTimer(int? minutes) {
    if (_sleepTimerMinutes == minutes) return;
    _sleepTimerMinutes = minutes;
    notifyListeners();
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
