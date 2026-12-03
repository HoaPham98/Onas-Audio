import 'package:flutter/material.dart';

import '../models/audiobook_models.dart';

/// Manages the local audiobook collection, search filtering, and EPUB import hook.
class LibraryController extends ChangeNotifier {
  LibraryController({List<Audiobook>? initialBooks})
    : _books = List<Audiobook>.of(initialBooks ?? buildSampleLibrary());

  final List<Audiobook> _books;
  String _searchQuery = '';

  List<Audiobook> get allBooks => List.unmodifiable(_books);
  String get searchQuery => _searchQuery;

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

  /// Adds an imported book (placeholder until Drift + EPUB Isolate parser lands).
  Audiobook importSampleEpub({
    required String title,
    required String author,
  }) {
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
}
