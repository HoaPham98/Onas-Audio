import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'onas_database.g.dart';

/// Persisted audiobook catalog entries.
class Books extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get author => text()();
  TextColumn get language => text().withDefault(const Constant('VI'))();
  IntColumn get coverColor => integer()();
  TextColumn get coverImagePath => text().nullable()();
  TextColumn get sourcePath => text().nullable()();
  IntColumn get currentChapterIndex =>
      integer().withDefault(const Constant(0))();
  IntColumn get currentSentenceIndex =>
      integer().withDefault(const Constant(0))();
  RealColumn get progress => real().withDefault(const Constant(0.0))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

/// Ordered chapters belonging to a [Books] row.
class Chapters extends Table {
  TextColumn get id => text()();
  TextColumn get bookId =>
      text().references(Books, #id, onDelete: KeyAction.cascade)();
  IntColumn get orderIndex => integer()();
  TextColumn get title => text()();
  IntColumn get totalDurationSeconds =>
      integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Ordered structural blocks (`heading`, `body`, `sceneBreak`) inside a chapter.
class Paragraphs extends Table {
  TextColumn get id => text()();
  TextColumn get chapterId =>
      text().references(Chapters, #id, onDelete: KeyAction.cascade)();
  IntColumn get orderIndex => integer()();
  TextColumn get kind => text()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Individual display sentences inside a chapter/paragraph for synced highlight.
class Sentences extends Table {
  TextColumn get id => text()();
  TextColumn get chapterId =>
      text().references(Chapters, #id, onDelete: KeyAction.cascade)();
  TextColumn get paragraphId =>
      text().references(Paragraphs, #id, onDelete: KeyAction.cascade)();
  IntColumn get orderIndex => integer()();
  TextColumn get displayText => text()();
  IntColumn get durationSeconds => integer().withDefault(const Constant(6))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Pre-packed TTS speech units or timed pause segments keyed by config signature.
class TtsUtterances extends Table {
  TextColumn get id => text()();
  TextColumn get chapterId =>
      text().references(Chapters, #id, onDelete: KeyAction.cascade)();
  TextColumn get configSignature => text()();
  IntColumn get orderIndex => integer()();
  IntColumn get firstSentenceOrder => integer()();
  IntColumn get lastSentenceOrder => integer()();
  TextColumn get speechText => text()();
  IntColumn get pauseMs => integer().withDefault(const Constant(0))();
  BoolColumn get isSpeakable => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};
}

/// User bookmarks on specific chapter/sentence locations.
class Bookmarks extends Table {
  TextColumn get id => text()();
  TextColumn get bookId =>
      text().references(Books, #id, onDelete: KeyAction.cascade)();
  TextColumn get chapterId =>
      text().references(Chapters, #id, onDelete: KeyAction.cascade)();
  IntColumn get sentenceOrder => integer()();
  TextColumn get note => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

/// Key-value persistence for theme, playback, and utterance packing config.
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Per-utterance WAV cache metadata for instant replay and LRU eviction.
class UtteranceAudioCache extends Table {
  TextColumn get id => text()();
  TextColumn get bookId =>
      text().references(Books, #id, onDelete: KeyAction.cascade)();
  TextColumn get chapterId =>
      text().references(Chapters, #id, onDelete: KeyAction.cascade)();
  TextColumn get utteranceId => text()();
  TextColumn get voiceId => text()();
  TextColumn get packingSignature => text()();
  TextColumn get filePath => text()();
  IntColumn get durationMs => integer()();
  IntColumn get sizeBytes => integer()();
  BoolColumn get pinned => boolean().withDefault(const Constant(false))();
  DateTimeColumn get lastAccessedAt =>
      dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

/// Assembled per-chapter WAV archive for gapless replay and CarPlay/Android Auto readiness.
class ChapterAudioArchives extends Table {
  TextColumn get id => text()();
  TextColumn get bookId =>
      text().references(Books, #id, onDelete: KeyAction.cascade)();
  TextColumn get chapterId =>
      text().references(Chapters, #id, onDelete: KeyAction.cascade)();
  TextColumn get voiceId => text()();
  TextColumn get packingSignature => text()();
  TextColumn get filePath => text()();
  IntColumn get durationMs => integer()();
  IntColumn get sizeBytes => integer()();
  TextColumn get segmentOffsetsJson => text()();
  BoolColumn get pinned => boolean().withDefault(const Constant(false))();
  DateTimeColumn get lastAccessedAt =>
      dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    Books,
    Chapters,
    Paragraphs,
    Sentences,
    TtsUtterances,
    Bookmarks,
    AppSettings,
    UtteranceAudioCache,
    ChapterAudioArchives,
  ],
)
class OnasDatabase extends _$OnasDatabase {
  OnasDatabase(super.e);

  /// Opens the persistent on-device SQLite database file in app support dir.
  static Future<OnasDatabase> openDefault() async {
    final supportDir = await getApplicationSupportDirectory();
    final dbFile = File(p.join(supportDir.path, 'onas_library.sqlite'));
    return OnasDatabase(NativeDatabase.createInBackground(dbFile));
  }

  /// Opens an in-memory database for fast unit and widget tests.
  factory OnasDatabase.inMemory() => OnasDatabase(NativeDatabase.memory());

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(utteranceAudioCache);
        await m.createTable(chapterAudioArchives);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
