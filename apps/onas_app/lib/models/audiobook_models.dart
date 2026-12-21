import 'package:flutter/material.dart';

/// A single sentence within a [Chapter], used for synced TTS highlight.
@immutable
class Sentence {
  const Sentence({
    required this.id,
    required this.text,
    this.durationSeconds = 6,
    this.paragraphId,
    this.paragraphKind = 'body',
  });

  final String id;
  final String text;
  final int durationSeconds;
  final String? paragraphId;
  final String paragraphKind;
}

/// A chapter belonging to an [Audiobook].
@immutable
class Chapter {
  const Chapter({
    required this.id,
    required this.title,
    required this.sentences,
    this.cachedDurationSeconds,
  });

  final String id;
  final String title;
  final List<Sentence> sentences;
  final int? cachedDurationSeconds;

  int get totalDurationSeconds => sentences.isNotEmpty
      ? sentences.fold(0, (sum, s) => sum + s.durationSeconds)
      : (cachedDurationSeconds ?? 0);

  Chapter copyWith({List<Sentence>? sentences}) {
    return Chapter(
      id: id,
      title: title,
      sentences: sentences ?? this.sentences,
      cachedDurationSeconds: cachedDurationSeconds,
    );
  }
}

/// Local audiobook/EPUB entry displayed in Library and Reader.
@immutable
class Audiobook {
  const Audiobook({
    required this.id,
    required this.title,
    required this.author,
    required this.language,
    required this.coverColor,
    required this.chapters,
    this.coverImagePath,
    this.currentChapterIndex = 0,
    this.currentSentenceIndex = 0,
    this.progress = 0.0,
  });

  final String id;
  final String author;
  final String title;
  final String language;
  final Color coverColor;
  final String? coverImagePath;
  final List<Chapter> chapters;
  final int currentChapterIndex;
  final int currentSentenceIndex;
  final double progress;

  int get totalDurationSeconds =>
      chapters.fold(0, (sum, c) => sum + c.totalDurationSeconds);

  Audiobook copyWith({
    List<Chapter>? chapters,
    int? currentChapterIndex,
    int? currentSentenceIndex,
    double? progress,
  }) {
    return Audiobook(
      id: id,
      title: title,
      author: author,
      language: language,
      coverColor: coverColor,
      coverImagePath: coverImagePath,
      chapters: chapters ?? this.chapters,
      currentChapterIndex: currentChapterIndex ?? this.currentChapterIndex,
      currentSentenceIndex: currentSentenceIndex ?? this.currentSentenceIndex,
      progress: progress ?? this.progress,
    );
  }
}

