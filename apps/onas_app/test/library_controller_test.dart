import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/controllers/library_controller.dart';

void main() {
  group('LibraryController', () {
    test('filters books by title or author case-insensitively', () {
      final ctrl = LibraryController();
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
