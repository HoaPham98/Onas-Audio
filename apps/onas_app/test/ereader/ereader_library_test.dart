import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/controllers/library_controller.dart';
import 'package:onas_app/controllers/player_controller.dart';
import 'package:onas_app/layout/onas_adaptive_layout.dart';
import 'package:onas_app/models/audiobook_models.dart';
import 'package:onas_app/theme/onas_theme.dart';
import 'package:onas_app/widgets/ereader_chrome.dart';

import '../support/sample_library.dart';
import 'ereader_test_harness.dart';

String? _textOf(WidgetTester tester, String key) {
  return tester.widget<Text>(find.byKey(Key(key))).data;
}

double _sheetTopRadius(WidgetTester tester, String sheetKey) {
  final sheet = find.byKey(Key(sheetKey));
  final clipFinder = find
      .ancestor(of: sheet, matching: find.byType(ClipRRect))
      .first;
  final clip = tester.widget<ClipRRect>(clipFinder);
  final geometry = clip.borderRadius;
  final resolved = geometry is BorderRadius
      ? geometry
      : geometry.resolve(Directionality.of(tester.element(sheet)));
  return resolved.topLeft.x;
}

List<Audiobook> _manyBooks(int count) {
  final base = buildSampleLibrary().first;
  return List.generate(
    count,
    (i) => Audiobook(
      id: 'scroll_book_$i',
      title: 'Sách Số ${i + 1}',
      author: 'Tác giả ${i + 1}',
      language: 'vi',
      coverColor: const Color(0xFF3D3D3D),
      chapters: base.chapters,
      progress: 0.1 * (i + 1),
      currentChapterIndex: 0,
    ),
  );
}

Audiobook _manyChapterBook() {
  final chapters = List<Chapter>.generate(
    120,
    (i) => Chapter(
      id: 'detail_ch_${i + 1}',
      title: 'Chương ${i + 1}',
      sentences: [
        Sentence(
          id: 'detail_s_${i + 1}_0',
          text: 'Câu mẫu chương ${i + 1}.',
          durationSeconds: 4,
        ),
      ],
    ),
  );
  return Audiobook(
    id: 'long-detail',
    title: 'Hồ Sơ Pháp Y',
    author: 'Ngu Hoả Hoả',
    language: 'vi',
    coverColor: const Color(0xFF4A4A4A),
    chapters: chapters,
    currentChapterIndex: 10,
    progress: 0.31,
  );
}

void main() {
  setUpAll(configureOfflineFonts);

  group('E.reader Library compact layered selection', () {
    testWidgets(
      'renders cream hero + charcoal sheet, stepper 01/02/03, search, and import',
      (tester) async {
        final player = PlayerController(
          initialBook: buildSampleLibrary().first,
        );
        await pumpEreaderApp(
          tester,
          size: const Size(375, 812),
          playerController: player,
        );

        expect(
          find.byKey(const Key('ereaderLibraryListSheet')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('ereaderLibraryContextPane')),
          findsNothing,
        );
        expect(find.byType(OnasTwoPane), findsNothing);
        expect(find.byType(EreaderHerringboneBadge), findsOneWidget);
        expect(find.byType(EreaderOrb), findsWidgets);

        expect(_textOf(tester, 'ereaderBookIndexActive'), '01');
        expect(_textOf(tester, 'ereaderBookIndexGhost0'), '02');
        expect(_textOf(tester, 'ereaderBookIndexGhost1'), '03');
        expect(find.text('Thư Viện Sách Nói'), findsOneWidget);
        expect(find.text('Của Riêng Bạn'), findsOneWidget);

        expect(
          find.byKey(const Key('ereaderLibrarySearchField')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('ereaderLibraryImportBtn')),
          findsOneWidget,
        );
        expect(find.text('Nhập EPUB'), findsOneWidget);

        // Charcoal sheet uses the E.reader component token background.
        final sheetBox = tester.widget<ColoredBox>(
          find
              .ancestor(
                of: find.byKey(const Key('ereaderLibraryListSheet')),
                matching: find.byType(ColoredBox),
              )
              .first,
        );
        expect(sheetBox.color, OnasPrimitives.charcoal700);
        expect(tester.takeException(), isNull);

        // Stepper advances/cycles the index and ghost previews.
        await tester.tap(find.byKey(const Key('ereaderNextBookBtn')));
        await tester.pumpAndSettle();
        expect(_textOf(tester, 'ereaderBookIndexActive'), '02');
        expect(_textOf(tester, 'ereaderBookIndexGhost0'), '03');
        expect(_textOf(tester, 'ereaderBookIndexGhost1'), '04');

        await tester.tap(find.byKey(const Key('ereaderNextBookBtn')));
        await tester.pumpAndSettle();
        expect(_textOf(tester, 'ereaderBookIndexActive'), '03');
        expect(_textOf(tester, 'ereaderBookIndexGhost0'), '04');
        expect(_textOf(tester, 'ereaderBookIndexGhost1'), '01');

        await tester.tap(find.byKey(const Key('ereaderPrevBookBtn')));
        await tester.pumpAndSettle();
        expect(_textOf(tester, 'ereaderBookIndexActive'), '02');
        expect(tester.takeException(), isNull);

        // Arrow affordance directly opens the selected row's book in Reader.
        await tester.tap(find.byKey(const Key('ereaderBookOpen_so-do')));
        await tester.pumpAndSettle();
        expect(player.activeBook?.id, 'so-do');
        expect(
          find.byKey(const Key('ereaderReaderChapterBadge')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('search filters rows, auto-selects result, and clears cleanly', (
      tester,
    ) async {
      await pumpEreaderApp(tester, size: const Size(375, 812));

      // Move selection away from the default first book.
      await tester.tap(find.byKey(const Key('ereaderNextBookBtn')));
      await tester.pumpAndSettle();
      expect(_textOf(tester, 'ereaderBookIndexActive'), '02');

      final searchField = find.byKey(const Key('ereaderLibrarySearchField'));
      await tester.enterText(searchField, 'Clean Architecture');
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('ereaderBookRow_clean-arch')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('ereaderBookRow_de-men')), findsNothing);
      expect(find.byKey(const Key('ereaderBookRow_so-do')), findsNothing);
      // All-books index for Clean Architecture is 03; selection follows filter.
      expect(_textOf(tester, 'ereaderBookIndexActive'), '03');
      expect(
        find.byKey(const Key('ereaderLibraryClearSearchBtn')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('ereaderLibraryClearSearchBtn')));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        isEmpty,
      );
      expect(find.byKey(const Key('ereaderBookRow_de-men')), findsOneWidget);
      expect(find.byKey(const Key('ereaderBookRow_so-do')), findsOneWidget);
      expect(
        find.byKey(const Key('ereaderBookRow_clean-arch')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('ereaderBookRow_truyen-kieu')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('ereaderLibraryClearSearchBtn')),
        findsNothing,
      );
      expect(_textOf(tester, 'ereaderBookIndexActive'), '03');

      await tester.enterText(searchField, 'không ai viết cuốn này');
      await tester.pumpAndSettle();
      expect(find.text('Không tìm thấy sách phù hợp.'), findsOneWidget);
      expect(find.byKey(const Key('ereaderBookRow_clean-arch')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('selecting a book opens compact detail with TOC and back', (
      tester,
    ) async {
      await pumpEreaderApp(tester, size: const Size(375, 812));

      await tester.tap(find.byKey(const Key('ereaderBookRow_so-do')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ereaderDetailTitle')), findsOneWidget);
      expect(_textOf(tester, 'ereaderDetailTitle'), 'Số Đỏ');
      expect(find.byKey(const Key('ereaderDetailHeroTitle')), findsNothing);
      expect(find.byKey(const Key('ereaderLibrarySearchField')), findsNothing);
      expect(find.byKey(const Key('ereaderTocRow_sd-1')), findsOneWidget);
      expect(_textOf(tester, 'ereaderTocStatus_sd-1'), 'Chưa tạo');
      expect(
        find.byKey(const Key('ereaderLibraryBackToListBtn')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('ereaderDeleteBookBtn')), findsOneWidget);
      expect(find.byKey(const Key('ereaderOpenBookBtn')), findsOneWidget);
      expect(find.text('MỤC LỤC CHƯƠNG'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const Key('ereaderLibraryBackToListBtn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ereaderLibrarySearchField')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('ereaderBookRow_so-do')), findsOneWidget);
      expect(_textOf(tester, 'ereaderBookIndexActive'), '02');
    });

    testWidgets(
      'pins primary CTA visible without scrolling on a 250-chapter book',
      (tester) async {
        final chapters = List<Chapter>.generate(
          250,
          (i) => Chapter(
            id: 'ch_${i + 1}',
            title: 'Chương ${i + 1}',
            sentences: [
              Sentence(
                id: 's_${i + 1}_0',
                text: 'Câu mẫu chương ${i + 1}.',
                durationSeconds: 4,
              ),
            ],
          ),
        );
        final longBook = Audiobook(
          id: 'long-250',
          title: 'Hồ Sơ Pháp Y',
          author: 'Ngư Hoả Hoả',
          language: 'vi',
          coverColor: const Color(0xFF4A4A4A),
          chapters: chapters,
          currentChapterIndex: 10,
          progress: 0.31,
        );
        final controller = LibraryController(initialBooks: [longBook]);

        await pumpEreaderApp(
          tester,
          size: const Size(375, 812),
          libraryController: controller,
        );

        await tester.tap(find.byKey(const Key('ereaderBookRow_long-250')));
        await tester.pumpAndSettle();

        final ctaFinder = find.byKey(const Key('ereaderOpenBookBtn'));
        expect(ctaFinder, findsOneWidget);
        expect(find.text('Đọc & Nghe tiếp'), findsOneWidget);
        final ctaRect = tester.getRect(ctaFinder);
        expect(ctaRect.top, greaterThanOrEqualTo(0));
        expect(ctaRect.bottom, lessThanOrEqualTo(812));
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('E.reader Library TOC status, callbacks, and delete confirmation', () {
    testWidgets('shows cached pre-render status and routes TOC/CTA/delete', (
      tester,
    ) async {
      final controller = LibraryController(initialBooks: buildSampleLibrary());
      addTearDown(controller.dispose);
      final openedBooks = <String>[];
      final openedChapters = <(String, int)>[];

      await pumpLibraryStandalone(
        tester,
        controller: controller,
        size: const Size(375, 700),
        onOpenBook: (book) => openedBooks.add(book.id),
        onOpenChapter: (book, index) => openedChapters.add((book.id, index)),
        chapterCachedResolver: (chapterId) => chapterId == 'sd-1',
      );

      await tester.tap(find.byKey(const Key('ereaderBookRow_so-do')));
      await tester.pumpAndSettle();

      expect(find.text('Số Đỏ'), findsWidgets);
      expect(_textOf(tester, 'ereaderTocStatus_sd-1'), 'Đã tạo audio');
      expect(find.byIcon(Icons.offline_pin_rounded), findsOneWidget);

      final tocRow = find.byKey(const Key('ereaderTocRow_sd-1'));
      await tester.ensureVisible(tocRow);
      await tester.pumpAndSettle();
      expect(tester.getSize(tocRow).height, greaterThanOrEqualTo(48));
      await tester.tap(tocRow);
      await tester.pumpAndSettle();
      expect(openedChapters, [('so-do', 0)]);

      final openButton = find.byKey(const Key('ereaderOpenBookBtn'));
      await tester.ensureVisible(openButton);
      await tester.pumpAndSettle();
      expect(tester.getSize(openButton).height, greaterThanOrEqualTo(48));
      await tester.tap(openButton);
      await tester.pumpAndSettle();
      expect(openedBooks, ['so-do']);

      final deleteButton = find.byKey(const Key('ereaderDeleteBookBtn'));
      await tester.ensureVisible(deleteButton);
      await tester.pumpAndSettle();
      await tester.tap(deleteButton);
      await tester.pumpAndSettle();
      expect(find.text('Xóa sách khỏi thư viện?'), findsOneWidget);
      expect(find.textContaining('"Số Đỏ"'), findsOneWidget);

      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(controller.allBooks.length, 4);
      expect(find.byKey(const Key('ereaderDetailTitle')), findsOneWidget);

      await tester.tap(deleteButton);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Xóa'));
      await tester.pumpAndSettle();
      expect(controller.allBooks.length, 3);
      expect(controller.allBooks.any((book) => book.id == 'so-do'), isFalse);
      // Returns to the book list with the next available book selected.
      expect(find.byKey(const Key('ereaderBookRow_so-do')), findsNothing);
      expect(find.byKey(const Key('ereaderBookRow_de-men')), findsOneWidget);
      expect(_textOf(tester, 'ereaderBookIndexActive'), '01');
      expect(tester.takeException(), isNull);
    });

    testWidgets('font presets drive display numerals and labels', (
      tester,
    ) async {
      for (final family in ReaderFontFamily.values) {
        final controller = LibraryController(
          initialBooks: buildSampleLibrary(),
        );
        addTearDown(controller.dispose);
        await pumpLibraryStandalone(
          tester,
          controller: controller,
          size: const Size(375, 700),
          fontFamily: family,
        );

        final expectedDisplay = OnasFontResolver.preferredFamily(
          family,
          ReaderTextRole.display,
        );
        final active = tester.widget<Text>(
          find.byKey(const Key('ereaderBookIndexActive')),
        );
        final heroTitle = tester.widget<Text>(find.text('Của Riêng Bạn'));
        expect(active.style?.fontFamily, expectedDisplay);
        expect(heroTitle.style?.fontFamily, expectedDisplay);
        expect(
          active.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('E.reader Library expanded and foldable hinge layouts', () {
    testWidgets('Expanded 1280x800 separates cream context and charcoal list', (
      tester,
    ) async {
      final player = PlayerController(initialBook: buildSampleLibrary().first);
      await pumpEreaderApp(
        tester,
        size: const Size(1280, 800),
        playerController: player,
      );

      expect(find.byType(OnasTwoPane), findsOneWidget);
      expect(
        find.byKey(const Key('ereaderLibraryContextPane')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('ereaderLibraryListSheet')), findsOneWidget);
      expect(find.byType(EreaderOrb), findsOneWidget);
      expect(find.byType(EreaderHerringboneBadge), findsOneWidget);

      expect(_textOf(tester, 'ereaderContextTitle'), 'Dế Mèn Phiêu Lưu Ký');
      expect(_textOf(tester, 'ereaderBookIndexActive'), '01');
      expect(find.byKey(const Key('ereaderTocRow_dm-1')), findsOneWidget);
      expect(find.byKey(const Key('ereaderTocRow_dm-2')), findsOneWidget);
      expect(_textOf(tester, 'ereaderTocStatus_dm-1'), 'Chưa tạo');
      expect(_textOf(tester, 'ereaderTocStatus_dm-2'), 'Chưa tạo');
      expect(find.byKey(const Key('ereaderDeleteBookBtn')), findsOneWidget);
      expect(find.byKey(const Key('ereaderOpenBookBtn')), findsOneWidget);
      expect(
        find.byKey(const Key('ereaderLibrarySearchField')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('ereaderLibraryImportBtn')), findsOneWidget);

      final contextRect = tester.getRect(
        find.byKey(const Key('ereaderLibraryContextPane')),
      );
      final sheetRect = tester.getRect(
        find.byKey(const Key('ereaderLibraryListSheet')),
      );
      expect(contextRect.left, lessThan(sheetRect.left));
      expect(contextRect.height, greaterThan(500));
      expect(tester.takeException(), isNull);

      // Stepping updates the contextual book index, title, and TOC.
      await tester.tap(find.byKey(const Key('ereaderNextBookBtn')));
      await tester.pumpAndSettle();
      expect(_textOf(tester, 'ereaderBookIndexActive'), '02');
      expect(_textOf(tester, 'ereaderContextTitle'), 'Số Đỏ');
      expect(find.byKey(const Key('ereaderTocRow_sd-1')), findsOneWidget);
      expect(find.byKey(const Key('ereaderTocRow_dm-1')), findsNothing);

      // Selecting a row in the charcoal list updates the cream context without
      // navigating away from Library.
      await tester.tap(find.byKey(const Key('ereaderBookRow_clean-arch')));
      await tester.pumpAndSettle();
      expect(_textOf(tester, 'ereaderBookIndexActive'), '03');
      expect(_textOf(tester, 'ereaderContextTitle'), 'Clean Architecture');
      expect(
        find.byKey(const Key('ereaderLibraryChromeLabel')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('ereaderReaderChapterBadge')), findsNothing);
      expect(player.activeBook?.id, 'de-men');

      // CTA opens the contextual selection in Reader.
      await tester.ensureVisible(find.byKey(const Key('ereaderOpenBookBtn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ereaderOpenBookBtn')));
      await tester.pumpAndSettle();
      expect(player.activeBook?.id, 'clean-arch');
      expect(
        find.byKey(const Key('ereaderReaderChapterBadge')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Expanded 1280x800 pins primary CTA visible without scrolling on a 250-chapter book',
      (tester) async {
        final chapters = List<Chapter>.generate(
          250,
          (i) => Chapter(
            id: 'd_ch_${i + 1}',
            title: 'Chương ${i + 1}',
            sentences: [
              Sentence(
                id: 'd_s_${i + 1}_0',
                text: 'Câu mẫu chương ${i + 1}.',
                durationSeconds: 4,
              ),
            ],
          ),
        );
        final longBook = Audiobook(
          id: 'desktop-250',
          title: 'Hồ Sơ Pháp Y',
          author: 'Ngư Hoả Hoả',
          language: 'vi',
          coverColor: const Color(0xFF4A4A4A),
          chapters: chapters,
          currentChapterIndex: 10,
          progress: 0.31,
        );
        final controller = LibraryController(initialBooks: [longBook]);

        await pumpEreaderApp(
          tester,
          size: const Size(1280, 800),
          libraryController: controller,
        );

        final ctaFinder = find.byKey(const Key('ereaderOpenBookBtn'));
        expect(ctaFinder, findsOneWidget);
        expect(find.text('Đọc & Nghe tiếp'), findsOneWidget);
        final ctaRect = tester.getRect(ctaFinder);
        expect(ctaRect.top, greaterThanOrEqualTo(0));
        expect(ctaRect.bottom, lessThanOrEqualTo(800));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Foldable flat vertical hinge keeps cream pane and charcoal sheet apart',
      (tester) async {
        const verticalHinge = DisplayFeature(
          bounds: Rect.fromLTWH(410, 0, 20, 900),
          type: DisplayFeatureType.hinge,
          state: DisplayFeatureState.postureFlat,
        );
        await pumpEreaderApp(
          tester,
          size: const Size(840, 900),
          displayFeatures: const [verticalHinge],
        );

        expect(find.byType(OnasTwoPane), findsOneWidget);
        final paneRect = tester.getRect(
          find.byKey(const Key('ereaderLibraryContextPane')),
        );
        final sheetRect = tester.getRect(
          find.byKey(const Key('ereaderLibraryListSheet')),
        );
        expect(paneRect.right, lessThanOrEqualTo(410));
        expect(sheetRect.left, greaterThanOrEqualTo(430));
        expect(sheetRect.right, lessThanOrEqualTo(840));

        // Controls and TOC text stay within their respective panes.
        final nextRect = tester.getRect(
          find.byKey(const Key('ereaderNextBookBtn')),
        );
        final tocRect = tester.getRect(
          find.byKey(const Key('ereaderTocRow_dm-1')),
        );
        final searchRect = tester.getRect(
          find.byKey(const Key('ereaderLibrarySearchField')),
        );
        expect(nextRect.right, lessThanOrEqualTo(410));
        expect(tocRect.right, lessThanOrEqualTo(410));
        expect(searchRect.left, greaterThanOrEqualTo(430));
        expect(searchRect.right, lessThanOrEqualTo(824));
        expect(find.byKey(const Key('ereaderTocRow_dm-2')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group(
    'E.reader Library scroll-away, narrow width, and responsive postures',
    () {
      testWidgets(
        'Compact 375x812 uses one scroll view with Variant A hero collapse, radius scrub, and <=12% orb parallax',
        (tester) async {
          final controller = LibraryController(initialBooks: _manyBooks(10));
          await pumpEreaderApp(
            tester,
            size: const Size(375, 812),
            libraryController: controller,
          );

          expect(
            find.byKey(const Key('ereaderScrollAwayHero')),
            findsOneWidget,
          );
          final scrollFinder = find.byKey(
            const PageStorageKey<String>('ereader_library_book_list'),
          );
          expect(scrollFinder, findsOneWidget);
          final scrollController = tester
              .widget<CustomScrollView>(scrollFinder)
              .controller!;
          final heroRect = tester.getRect(
            find.byKey(const Key('ereaderScrollAwayHero')),
          );
          final sheetRect = tester.getRect(
            find.byKey(const Key('ereaderLibraryListSheet')),
          );
          expect(heroRect.height, greaterThan(100));
          expect(sheetRect.top, closeTo(heroRect.bottom, 0.5));
          expect(_sheetTopRadius(tester, 'ereaderLibraryListSheet'), 28.0);
          expect(
            tester
                .widget<Transform>(
                  find.byKey(const Key('ereaderHeroOrbParallax')),
                )
                .transform
                .getTranslation()
                .y,
            0.0,
          );

          // Through the first 75% of the 140dp collapse extent (<= 105dp),
          // the prototype keeps the 28dp radius intact while orb parallax
          // stays within 12% of its 120dp diameter.
          scrollController.jumpTo(70);
          await tester.pump();
          expect(_sheetTopRadius(tester, 'ereaderLibraryListSheet'), 28.0);
          final orbDy = tester
              .widget<Transform>(
                find.byKey(const Key('ereaderHeroOrbParallax')),
              )
              .transform
              .getTranslation()
              .y;
          expect(orbDy, greaterThan(0));
          expect(orbDy, lessThanOrEqualTo(120 * 0.12 * 0.5 + 0.5));

          // Delayed radius scrub starts at 75% (105dp) and hits 14 at 87.5%.
          scrollController.jumpTo(105);
          await tester.pump();
          expect(_sheetTopRadius(tester, 'ereaderLibraryListSheet'), 28.0);
          scrollController.jumpTo(122.5);
          await tester.pumpAndSettle();
          expect(
            _sheetTopRadius(tester, 'ereaderLibraryListSheet'),
            closeTo(14.0, 0.2),
          );

          // At full collapse (140dp) the sheet docks flush with radius 0.
          scrollController.jumpTo(140);
          await tester.pumpAndSettle();
          expect(_sheetTopRadius(tester, 'ereaderLibraryListSheet'), 0.0);

          // Further scrolling removes the hero completely from the viewport.
          scrollController.jumpTo(scrollController.position.maxScrollExtent);
          await tester.pumpAndSettle();
          expect(
            scrollController.offset,
            greaterThanOrEqualTo(heroRect.height),
          );
          final heroAfter = find.byKey(const Key('ereaderScrollAwayHero'));
          if (heroAfter.evaluate().isNotEmpty) {
            final chromeBottom = tester
                .getRect(find.byType(EreaderTopChrome))
                .bottom;
            expect(
              tester.getRect(heroAfter).bottom,
              lessThanOrEqualTo(chromeBottom),
            );
          }
          expect(find.byType(EreaderHerringboneBadge), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'Compact 375x812 skips orb parallax when disableAnimations is enabled',
        (tester) async {
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
          final controller = LibraryController(initialBooks: _manyBooks(10));
          await pumpEreaderApp(
            tester,
            size: const Size(375, 812),
            libraryController: controller,
          );

          expect(find.byKey(const Key('ereaderHeroOrbParallax')), findsNothing);
          final scrollController = tester
              .widget<CustomScrollView>(
                find.byKey(
                  const PageStorageKey<String>('ereader_library_book_list'),
                ),
              )
              .controller!;
          scrollController.jumpTo(70);
          await tester.pump();
          expect(find.byKey(const Key('ereaderHeroOrbParallax')), findsNothing);
          expect(_sheetTopRadius(tester, 'ereaderLibraryListSheet'), 28.0);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'Compact 375x812 detail scrolls away hero while keeping primary CTA pinned',
        (tester) async {
          final controller = LibraryController(
            initialBooks: [_manyChapterBook()],
          );
          await pumpEreaderApp(
            tester,
            size: const Size(375, 812),
            libraryController: controller,
          );
          await tester.tap(find.byKey(const Key('ereaderBookRow_long-detail')));
          await tester.pumpAndSettle();

          final cta = find.byKey(const Key('ereaderOpenBookBtn'));
          expect(cta, findsOneWidget);
          final ctaBefore = tester.getRect(cta);
          expect(ctaBefore.bottom, lessThanOrEqualTo(812));
          final heroBefore = tester.getRect(
            find.byKey(const Key('ereaderScrollAwayHero')),
          );
          expect(heroBefore.height, greaterThan(0));
          final scrollFinder = find.byKey(
            const PageStorageKey<String>('ereader_library_detail_scroll'),
          );
          expect(scrollFinder, findsOneWidget);
          final scrollController = tester
              .widget<CustomScrollView>(scrollFinder)
              .controller!;

          scrollController.jumpTo(260);
          await tester.pumpAndSettle();
          final ctaAfter = tester.getRect(cta);
          expect(ctaAfter.top, closeTo(ctaBefore.top, 0.5));
          expect(ctaAfter.bottom, lessThanOrEqualTo(812));
          expect(scrollController.offset, greaterThan(0));
          final hero = find.byKey(const Key('ereaderScrollAwayHero'));
          if (hero.evaluate().isNotEmpty) {
            expect(tester.getRect(hero).bottom, lessThan(heroBefore.bottom));
          }

          // Returning to the list restores the hero to the top of the scroll view.
          scrollController.jumpTo(0);
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const Key('ereaderLibraryBackToListBtn')),
          );
          await tester.pumpAndSettle();
          final listScroll = tester
              .widget<CustomScrollView>(
                find.byKey(
                  const PageStorageKey<String>('ereader_library_book_list'),
                ),
              )
              .controller!;
          expect(listScroll.offset, 0);
          expect(
            find.byKey(const Key('ereaderScrollAwayHero')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('Narrow 300dp compact hides ghost numerals cleanly', (
        tester,
      ) async {
        await pumpEreaderApp(tester, size: const Size(300, 700));

        expect(find.byKey(const Key('ereaderBookIndexActive')), findsOneWidget);
        expect(_textOf(tester, 'ereaderBookIndexActive'), '01');
        expect(find.byKey(const Key('ereaderBookIndexGhost0')), findsNothing);
        expect(find.byKey(const Key('ereaderBookIndexGhost1')), findsNothing);
        expect(find.byKey(const Key('ereaderBookRow_de-men')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
        'Short landscape 812x375 places cream context beside charcoal list sheet without hero collapse',
        (tester) async {
          await pumpEreaderApp(tester, size: const Size(812, 375));

          expect(find.byKey(const Key('ereaderScrollAwayHero')), findsNothing);
          expect(find.byType(OnasTwoPane), findsNothing);
          expect(
            find.byKey(const Key('ereaderLibrarySearchField')),
            findsOneWidget,
          );
          final leftRect = tester.getRect(
            find.byKey(const Key('ereaderLibraryContextPane')),
          );
          final sheetRect = tester.getRect(
            find.byKey(const Key('ereaderLibraryListSheet')),
          );
          final chromeBottom = tester
              .getRect(find.byType(EreaderTopChrome))
              .bottom;
          expect(leftRect.right, lessThanOrEqualTo(sheetRect.left + 0.5));
          expect(sheetRect.right, lessThanOrEqualTo(796));
          expect(sheetRect.top, greaterThanOrEqualTo(chromeBottom + 11));
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'Medium 768x1024 uses two-pane Library with independent cream context and charcoal sheet',
        (tester) async {
          await pumpEreaderApp(tester, size: const Size(768, 1024));

          expect(find.byType(OnasTwoPane), findsOneWidget);
          expect(find.byKey(const Key('ereaderScrollAwayHero')), findsNothing);
          final leftRect = tester.getRect(
            find.byKey(const Key('ereaderLibraryContextPane')),
          );
          final sheetRect = tester.getRect(
            find.byKey(const Key('ereaderLibraryListSheet')),
          );
          expect(leftRect.right, lessThanOrEqualTo(sheetRect.left));
          expect(sheetRect.right, lessThanOrEqualTo(752));
          expect(
            find.byKey(const Key('ereaderLibrarySearchField')),
            findsOneWidget,
          );
          expect(find.byKey(const Key('ereaderBookRow_so-do')), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'empty library shows import guidance, reader placeholder, and hides mini-player',
        (tester) async {
          await pumpEreaderApp(
            tester,
            size: const Size(1280, 800),
            libraryController: LibraryController(),
            playerController: PlayerController(),
          );

          expect(
            find.text(
              'Chưa có sách. Hãy nhập tệp EPUB đầu tiên để bắt đầu đọc và nghe offline.',
            ),
            findsOneWidget,
          );
          expect(find.text('Không tìm thấy sách phù hợp.'), findsOneWidget);
          expect(find.byKey(const Key('ereaderMiniPlayerBar')), findsNothing);

          await tester.tap(find.byKey(const Key('ereaderNavReader')));
          await tester.pumpAndSettle();
          expect(
            find.text('Chọn một cuốn sách từ Thư viện để đọc.'),
            findsOneWidget,
          );
          expect(find.byKey(const Key('ereaderMiniPlayerBar')), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    },
  );
}
