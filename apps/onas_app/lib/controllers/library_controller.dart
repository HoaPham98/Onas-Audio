import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/audiobook_repository.dart';
import '../epub/epub_isolate_parser.dart';
import '../epub/utterance_packer.dart';
import '../models/audiobook_models.dart';

/// Manages the local audiobook collection, search filtering, EPUB import, and deletion.
class LibraryController extends ChangeNotifier {
  LibraryController({
    List<Audiobook>? initialBooks,
    AudiobookRepository? repository,
  }) : _repository = repository,
       _books = List<Audiobook>.of(
         initialBooks ?? (repository == null ? buildSampleLibrary() : const []),
       ) {
    if (_repository != null) {
      _sub = _repository.watchBooks().listen((rows) {
        _books
          ..clear()
          ..addAll(rows);
        notifyListeners();
      });
    }
  }

  final AudiobookRepository? _repository;
  StreamSubscription<List<Audiobook>>? _sub;
  final List<Audiobook> _books;
  String _searchQuery = '';
  bool _isImporting = false;
  String? _importError;

  List<Audiobook> get allBooks => List.unmodifiable(_books);
  String get searchQuery => _searchQuery;
  bool get isImporting => _isImporting;
  String? get importError => _importError;

  List<Audiobook> get filteredBooks {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return allBooks;
    return _books
        .where(
          (b) =>
              b.title.toLowerCase().contains(q) ||
              b.author.toLowerCase().contains(q),
        )
        .toList(growable: false);
  }

  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    notifyListeners();
  }

  void clearImportError() {
    if (_importError == null) return;
    _importError = null;
    notifyListeners();
  }

  /// Parses [filePath] in a background [Isolate] and persists it into Drift.
  Future<Audiobook?> importEpubFile(
    String filePath, {
    UtterancePackingConfig packingConfig = const UtterancePackingConfig(),
  }) async {
    _isImporting = true;
    _importError = null;
    notifyListeners();

    try {
      final parsed = await EpubIsolateParser.parseFile(
        filePath,
        packingConfig: packingConfig,
      );

      String? coverImagePath;
      if (parsed.coverBytes != null && parsed.coverBytes!.isNotEmpty) {
        final supportDir = await getApplicationSupportDirectory();
        final coversDir = Directory(p.join(supportDir.path, 'covers'));
        await coversDir.create(recursive: true);
        final ext = (parsed.coverExtension?.isNotEmpty ?? false)
            ? parsed.coverExtension!
            : '.png';
        final outFile = File(
          p.join(
            coversDir.path,
            'cover_${DateTime.now().microsecondsSinceEpoch}$ext',
          ),
        );
        await outFile.writeAsBytes(parsed.coverBytes!, flush: true);
        coverImagePath = outFile.path;
      }

      if (_repository != null) {
        final saved = await _repository.importParsedEpub(
          parsed,
          sourcePath: filePath,
          coverImagePath: coverImagePath,
          packingConfig: packingConfig,
        );
        return saved;
      }

      final fallback = Audiobook(
        id: 'imported-${_books.length + 1}',
        title: parsed.title,
        author: parsed.author,
        language: parsed.language,
        coverColor: const Color(0xFF7C2D12),
        coverImagePath: coverImagePath,
        chapters: parsed.chapters
            .map(
              (c) => Chapter(
                id: 'imp-ch-${c.orderIndex}',
                title: c.title,
                sentences: c.sentences
                    .map(
                      (s) => Sentence(
                        id: 'imp-s-${c.orderIndex}-${s.orderIndex}',
                        text: s.displayText,
                        durationSeconds: s.durationSeconds,
                      ),
                    )
                    .toList(growable: false),
              ),
            )
            .toList(growable: false),
      );
      _books.insert(0, fallback);
      return fallback;
    } on EpubParseException catch (e) {
      _importError = e.message;
      return null;
    } catch (e) {
      _importError = 'Không thể nhập tệp EPUB: $e';
      return null;
    } finally {
      _isImporting = false;
      notifyListeners();
    }
  }

  /// Deletes [bookId] from Drift (or in-memory list when unbound).
  Future<void> deleteBook(String bookId) async {
    if (_repository != null) {
      await _repository.deleteBook(bookId);
      return;
    }
    _books.removeWhere((b) => b.id == bookId);
    notifyListeners();
  }

  /// Adds an in-memory sample book (used by unit tests and offline fallback).
  Audiobook importSampleEpub({required String title, required String author}) {
    final book = Audiobook(
      id: 'imported-${_books.length + 1}',
      title: title,
      author: author,
      language: 'VI',
      coverColor: const Color(0xFF7C2D12),
      progress: 0.0,
      chapters: [
        Chapter(
          id: 'imp-ch-1',
          title: 'Chương 1: $title',
          sentences: [
            Sentence(
              id: 'imp-s-1',
              text: 'Đã nhập sách "$title" của tác giả $author.',
              durationSeconds: 6,
            ),
          ],
        ),
      ],
    );
    _books.insert(0, book);
    notifyListeners();
    return book;
  }

  void updateChapterDuration({
    required String bookId,
    required String chapterId,
    required int durationSeconds,
  }) {
    if (durationSeconds <= 0) return;
    final bookIdx = _books.indexWhere((b) => b.id == bookId);
    if (bookIdx < 0) return;
    final book = _books[bookIdx];
    var changed = false;
    final updatedChapters = book.chapters
        .map((ch) {
          if (ch.id != chapterId) return ch;
          changed = true;
          return Chapter(
            id: ch.id,
            title: ch.title,
            sentences: const [],
            cachedDurationSeconds: durationSeconds,
          );
        })
        .toList(growable: false);
    if (!changed) return;
    _books[bookIdx] = book.copyWith(chapters: updatedChapters);
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
