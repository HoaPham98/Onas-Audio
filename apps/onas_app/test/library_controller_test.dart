import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/controllers/library_controller.dart';
import 'package:onas_app/data/audiobook_repository.dart';
import 'package:onas_app/data/onas_database.dart';

import 'support/sample_library.dart';

void main() {
  group('LibraryController', () {
    test('starts with an empty library when no books are supplied', () {
      final ctrl = LibraryController();
      expect(ctrl.allBooks, isEmpty);
    });

    test('starts empty when bound to an empty repository', () async {
      final db = OnasDatabase.inMemory();
      addTearDown(db.close);
      final repo = AudiobookRepository(db);
      final ctrl = LibraryController(repository: repo);
      addTearDown(ctrl.dispose);
      await pumpEventQueue();
      expect(ctrl.allBooks, isEmpty);
    });

    test('filters books by title or author case-insensitively', () {
      final ctrl = LibraryController(initialBooks: buildSampleLibrary());
      expect(ctrl.allBooks.length, greaterThanOrEqualTo(4));
      expect(ctrl.filteredBooks.length, ctrl.allBooks.length);

      ctrl.setSearchQuery('tô hoài');
      expect(ctrl.filteredBooks.map((b) => b.id), ['de-men']);

      ctrl.setSearchQuery('Clean');
      expect(ctrl.filteredBooks.map((b) => b.id), ['clean-arch']);

      ctrl.setSearchQuery('');
      expect(ctrl.filteredBooks.length, ctrl.allBooks.length);
    });

    test('importSampleEpub prepends new book and notifies listeners', () {
      final ctrl = LibraryController();
      expect(ctrl.allBooks, isEmpty);
      var notifications = 0;
      ctrl.addListener(() => notifications++);

      final imported = ctrl.importSampleEpub(
        title: 'Lão Hạc',
        author: 'Nam Cao',
      );
      expect(ctrl.allBooks.first.id, imported.id);
      expect(ctrl.allBooks.first.title, 'Lão Hạc');
      expect(notifications, 1);
    });
  });
}
