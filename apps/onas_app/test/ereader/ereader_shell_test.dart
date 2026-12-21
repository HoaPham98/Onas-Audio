import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:google_fonts/google_fonts.dart';
import 'package:mockito/mockito.dart';
import 'package:onas_app/controllers/library_controller.dart';
import 'package:onas_app/controllers/player_controller.dart';
import 'package:onas_app/controllers/tts_controller.dart';
import 'package:onas_app/layout/onas_adaptive_layout.dart';
import 'package:onas_app/main.dart';
import 'package:onas_app/models/audiobook_models.dart';
import 'package:onas_app/services/speech_service.dart';
import 'package:onas_app/theme/onas_theme.dart';
import 'package:onas_app/widgets/ereader_chrome.dart';
import 'package:onas_app/widgets/player_sheets.dart';

import '../support/sample_library.dart';
import '../tts_controller_test.mocks.dart';

TtsController _createStubTtsController() {
  final mock = MockSpeechEngineService();
  when(mock.subscribeStatus())
      .thenAnswer((_) => const Stream<EngineStatus>.empty());
  when(mock.subscribeMetrics())
      .thenAnswer((_) => const Stream<StreamingMetricsEvent>.empty());
  when(mock.defaultAssetRoot()).thenAnswer((_) async => '/tmp/onas-assets');
  when(mock.checkAssets(any)).thenAnswer(
    (_) async =>
        const AssetStatus(root: '/tmp/onas-assets', allReady: true, items: []),
  );
  when(mock.getStatus()).thenAnswer(
    (_) async => const EngineStatus(
      phase: EnginePhase.uninitialized,
      threads: 4,
      buildVersion: '0.5.0',
      activeEngine: LocalTtsEngineKind.vieNeuV3Turbo,
      activeVoice: 'ngoc_huyen',
      sampleRate: 48000,
    ),
  );
  return TtsController(mock);
}

Future<ThemeController> _pumpEreaderAtSize(
  WidgetTester tester, {
  Key? appKey,
  required Size size,
  List<DisplayFeature> displayFeatures = const [],
  Audiobook? initialBook,
  PlayerController? playerController,
  LibraryController? libraryController,
  double? textScale,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.view.displayFeatures = displayFeatures;
  if (textScale != null) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
  }
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.view.resetDisplayFeatures();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });

  final themeController = ThemeController(initialMode: ThemeMode.light);
  addTearDown(themeController.dispose);

  final player =
      playerController ??
      PlayerController(initialBook: initialBook ?? buildSampleLibrary().first);
  if (playerController == null) {
    addTearDown(player.dispose);
  }

  await tester.pumpWidget(
    OnasApp(
      key: appKey,
      controller: _createStubTtsController(),
      libraryController:
          libraryController ??
          LibraryController(initialBooks: buildSampleLibrary()),
      playerController: player,
      themeController: themeController,
    ),
  );
  await tester.pumpAndSettle();
  return themeController;
}

Audiobook _longScrollBook() {
  List<Sentence> buildSentences(String prefix) {
    return List.generate(
      30,
      (i) => Sentence(
        id: '${prefix}_s$i',
        text:
            'Đây là câu số ${i + 1} thuộc chương với nội dung đủ dài để tạo chiều cao cuộn thoải mái trên màn hình nhỏ.',
        paragraphId: '${prefix}_p${i ~/ 3}',
        paragraphKind: i == 0 ? 'heading' : 'body',
        durationSeconds: 4,
      ),
    );
  }

  return Audiobook(
    id: 'scroll-book',
    title: 'Sách Cuộn Dài',
    author: 'Tác Giả Mẫu',
    language: 'vi',
    coverColor: const Color(0xFF3D3D3D),
    chapters: [
      Chapter(
        id: 'scroll_c1',
        title: 'Chương Một: Khởi Đầu',
        sentences: buildSentences('c1'),
      ),
      Chapter(
        id: 'scroll_c2',
        title: 'Chương Hai: Tiếp Nối',
        sentences: buildSentences('c2'),
      ),
    ],
  );
}

Audiobook _duplicateHeadingBook() {
  const chapterTitle = 'Chương 14: Búp bê nhỏ mẫu trên bồn tắm';
  final sentences = <Sentence>[
    const Sentence(
      id: 'dup_s0',
      text: chapterTitle,
      paragraphId: 'dup_p0',
      paragraphKind: 'heading',
      durationSeconds: 2,
    ),
    for (var i = 1; i <= 16; i++)
      Sentence(
        id: 'dup_s$i',
        text:
            'Phùng Viễn Lượng kể lại quá trình giết người của mình nhẹ nhàng như đang hồi tưởng một chuyện cũ bình thường, đoạn thứ $i.',
        paragraphId: 'dup_p1',
        paragraphKind: 'body',
        durationSeconds: 4,
      ),
  ];
  return Audiobook(
    id: 'duplicate-title-book',
    title: 'Giải Phẫu Sư: Pháp Y Tân Khái Niệm — Tập 7: Bí ẩn thi thể cổ',
    author: 'Vũ Trần',
    language: 'vi',
    coverColor: const Color(0xFF3D3D3D),
    chapters: [
      Chapter(id: 'dup_c1', title: chapterTitle, sentences: sentences),
    ],
  );
}

ScrollController _readerScrollController(WidgetTester tester) {
  final list = find.byKey(const PageStorageKey<String>('reader_sentence_list'));
  final scrollView = tester.widget<CustomScrollView>(
    find.descendant(of: list, matching: find.byType(CustomScrollView)).first,
  );
  return scrollView.controller!;
}

double _readerFrameRadius(WidgetTester tester) {
  final frame = find.byKey(const Key('ereaderReaderSheetFrame'));
  final clip = tester.widget<ClipRRect>(frame);
  final geometry = clip.borderRadius;
  final resolved = geometry is BorderRadius
      ? geometry
      : geometry.resolve(Directionality.of(tester.element(frame)));
  return resolved.topLeft.x;
}

void _expectEreaderChromeOnly() {
  expect(find.byType(NavigationBar), findsNothing);
  expect(find.byType(NavigationRail), findsNothing);
  expect(find.byType(EreaderTopChrome), findsOneWidget);
  expect(find.byType(EreaderHairline), findsNWidgets(2));
  expect(find.text('Onas.reader'), findsOneWidget);
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('E.reader adaptive shell chrome', () {
    testWidgets('Compact 375x812 swaps bottom nav for 2-hairline top chrome', (
      tester,
    ) async {
      final theme = await _pumpEreaderAtSize(
        tester,
        size: const Size(375, 812),
      );

      _expectEreaderChromeOnly();
      expect(find.byType(MiniPlayerBar), findsOneWidget);
      expect(
        find.byKey(const Key('ereaderLibraryChromeLabel')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('ereaderNavReader')));
      await tester.pumpAndSettle();
      _expectEreaderChromeOnly();
      expect(
        find.byKey(const Key('ereaderReaderChapterBadge')),
        findsOneWidget,
      );
      expect(find.text('Chương 1 / 2'), findsOneWidget);
      // Reader embeds its own audio controls; mini-player is hidden there.
      expect(find.byType(MiniPlayerBar), findsNothing);

      await tester.tap(find.byKey(const Key('ereaderChromeBackBtn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ereaderLibraryChromeLabel')),
        findsOneWidget,
      );
      expect(find.byType(MiniPlayerBar), findsOneWidget);

      await tester.tap(find.byKey(const Key('ereaderNavSettings')));
      await tester.pumpAndSettle();
      _expectEreaderChromeOnly();
      expect(
        find.byKey(const Key('ereaderSettingsChromeLabel')),
        findsOneWidget,
      );
      expect(find.text('Engine & Cài đặt'), findsWidgets);
      expect(theme.themeMode, ThemeMode.light);

      await tester.tap(find.byKey(const Key('ereaderChromeBackBtn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ereaderLibraryChromeLabel')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Medium 812x375 landscape uses top chrome without overflow', (
      tester,
    ) async {
      await _pumpEreaderAtSize(tester, size: const Size(812, 375));

      _expectEreaderChromeOnly();
      final chromeRect = tester.getRect(find.byType(EreaderTopChrome));
      expect(chromeRect.width, lessThanOrEqualTo(812));
      expect(chromeRect.height, greaterThanOrEqualTo(96));

      await tester.tap(find.byKey(const Key('ereaderNavReader')));
      await tester.pumpAndSettle();
      _expectEreaderChromeOnly();
      expect(
        find.byKey(const Key('ereaderReaderChapterBadge')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const Key('ereaderNavSettings')));
      await tester.pumpAndSettle();
      _expectEreaderChromeOnly();
      expect(
        find.byKey(const Key('ereaderSettingsChromeLabel')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Expanded 1280x800 replaces navigation rail with top chrome', (
      tester,
    ) async {
      await _pumpEreaderAtSize(tester, size: const Size(1280, 800));

      _expectEreaderChromeOnly();
      expect(find.byType(MiniPlayerBar), findsOneWidget);
      final chromeRect = tester.getRect(find.byType(EreaderTopChrome));
      expect(chromeRect.width, lessThanOrEqualTo(1280));

      await tester.tap(find.byKey(const Key('ereaderNavSettings')));
      await tester.pumpAndSettle();
      _expectEreaderChromeOnly();
      expect(
        find.byKey(const Key('ereaderSettingsChromeLabel')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('ereaderNavReader')));
      await tester.pumpAndSettle();
      _expectEreaderChromeOnly();
      expect(
        find.byKey(const Key('ereaderReaderChapterBadge')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Foldable vertical hinge keeps chrome controls off the hinge gap',
      (tester) async {
        const verticalHinge = DisplayFeature(
          bounds: Rect.fromLTWH(410, 0, 20, 900),
          type: DisplayFeatureType.hinge,
          state: DisplayFeatureState.postureFlat,
        );
        await _pumpEreaderAtSize(
          tester,
          size: const Size(840, 900),
          displayFeatures: const [verticalHinge],
        );

        _expectEreaderChromeOnly();
        await tester.tap(find.byKey(const Key('ereaderNavReader')));
        await tester.pumpAndSettle();
        _expectEreaderChromeOnly();

        final brandRect = tester.getRect(find.text('Onas.reader'));
        final backRect = tester.getRect(
          find.byKey(const Key('ereaderChromeBackBtn')),
        );
        final badgeRect = tester.getRect(
          find.byKey(const Key('ereaderReaderChapterBadge')),
        );
        final libraryNavRect = tester.getRect(
          find.byKey(const Key('ereaderNavLibrary')),
        );
        final settingsNavRect = tester.getRect(
          find.byKey(const Key('ereaderNavSettings')),
        );
        // Left pane controls stay left of the hinge gap.
        expect(brandRect.right, lessThanOrEqualTo(410));
        expect(backRect.right, lessThanOrEqualTo(410));
        expect(badgeRect.right, lessThanOrEqualTo(410));
        // Right pane navigation controls stay right of the hinge gap.
        expect(libraryNavRect.left, greaterThanOrEqualTo(430));
        expect(settingsNavRect.left, greaterThanOrEqualTo(430));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Foldable tabletop half-opened hinge keeps chrome above hinge',
      (tester) async {
        const tabletopHinge = DisplayFeature(
          bounds: Rect.fromLTWH(0, 440, 840, 20),
          type: DisplayFeatureType.fold,
          state: DisplayFeatureState.postureHalfOpened,
        );
        await _pumpEreaderAtSize(
          tester,
          size: const Size(840, 900),
          displayFeatures: const [tabletopHinge],
        );

        _expectEreaderChromeOnly();
        await tester.tap(find.byKey(const Key('ereaderNavReader')));
        await tester.pumpAndSettle();
        _expectEreaderChromeOnly();

        final chromeRect = tester.getRect(find.byType(EreaderTopChrome));
        expect(chromeRect.bottom, lessThanOrEqualTo(440));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Expanded 1280x800 pins EreaderAudioDock in viewport with 30-chapter TOC',
      (tester) async {
        final chapters = List<Chapter>.generate(
          30,
          (i) => Chapter(
            id: 'ch_${i + 1}',
            title: 'Chương ${i + 1}',
            sentences: [
              Sentence(
                id: 's_${i + 1}_0',
                text: 'Nội dung mẫu chương ${i + 1}.',
                durationSeconds: 4,
              ),
            ],
          ),
        );
        final longBook = Audiobook(
          id: 'long_book',
          title: 'Sách 30 Chương',
          author: 'Tác giả',
          language: 'vi',
          coverColor: const Color(0xFF4A4A4A),
          chapters: chapters,
        );

        await _pumpEreaderAtSize(
          tester,
          size: const Size(1280, 800),
          initialBook: longBook,
        );

        await tester.tap(find.byKey(const Key('ereaderNavReader')));
        await tester.pumpAndSettle();

        final dockFinder = find.byKey(const Key('ereaderAudioDock'));
        expect(dockFinder, findsOneWidget);
        expect(find.byKey(const Key('playerVoiceButton')), findsNothing);
        expect(find.byKey(const Key('ereaderDockSpeedBtn')), findsOneWidget);
        expect(find.byKey(const Key('ereaderDockSleepBtn')), findsOneWidget);
        expect(find.byKey(const Key('ereaderDockPinBtn')), findsOneWidget);
        final dockRect = tester.getRect(dockFinder);
        expect(dockRect.top, greaterThanOrEqualTo(0));
        expect(dockRect.bottom, lessThanOrEqualTo(800));

        await tester.tap(find.byKey(const Key('ereaderDockSpeedBtn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('1.25x'));
        await tester.pumpAndSettle();
        Navigator.of(tester.element(find.textContaining('Tốc độ phát'))).pop();
        await tester.pumpAndSettle();
        expect(find.text('1.25×'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Compact 375x812 hides voice label and allows changing speed from footer',
      (tester) async {
        await _pumpEreaderAtSize(tester, size: const Size(375, 812));

        await tester.tap(find.byKey(const Key('ereaderNavReader')));
        await tester.pumpAndSettle();

        expect(find.textContaining('Giọng:'), findsNothing);
        expect(find.byKey(const Key('playerVoiceButton')), findsNothing);
        expect(find.byKey(const Key('ereaderFooterSpeedBtn')), findsOneWidget);
        expect(find.text('1×'), findsOneWidget);

        await tester.tap(find.byKey(const Key('ereaderFooterSpeedBtn')));
        await tester.pumpAndSettle();

        expect(find.textContaining('Tốc độ phát'), findsOneWidget);
        await tester.tap(find.text('1.5x'));
        await tester.pumpAndSettle();

        Navigator.of(tester.element(find.textContaining('Tốc độ phát'))).pop();
        await tester.pumpAndSettle();

        expect(find.text('1.5×'), findsOneWidget);

        expect(find.byKey(const Key('ereaderFooterSleepBtn')), findsOneWidget);
        await tester.tap(find.byKey(const Key('ereaderFooterSleepBtn')));
        await tester.pumpAndSettle();
        expect(find.text('Hẹn giờ tắt'), findsOneWidget);
        await tester.tap(find.text('15 phút'));
        await tester.pumpAndSettle();
        expect(find.text('15:00'), findsOneWidget);
        await tester.tap(find.byKey(const Key('ereaderFooterSleepBtn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Không hẹn'));
        await tester.pumpAndSettle();
        expect(find.text('Hẹn giờ'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group(
    'E.reader Reader compact scroll-away, auto-scroll sync, and postures',
    () {
      testWidgets(
        'Compact 375x812 scrolls away cream header, pins toolbar, deduplicates titles, and keeps single-row footer',
        (tester) async {
          final book = _longScrollBook();
          await _pumpEreaderAtSize(
            tester,
            size: const Size(375, 812),
            initialBook: book,
          );
          await tester.tap(find.byKey(const Key('ereaderNavReader')));
          await tester.pumpAndSettle();

          final chromeRect = tester.getRect(find.byType(EreaderTopChrome));
          expect(find.text('Chương 1 / 2'), findsOneWidget);
          expect(
            find.byKey(const Key('ereaderScrollAwayHeader')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('ereaderReaderCreamHeader')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byKey(const Key('ereaderReaderCreamHeader')),
              matching: find.text('Sách Cuộn Dài'),
            ),
            findsOneWidget,
          );
          // Chapter title lives only in the editorial header, not duplicated
          // in the compact cream header.
          expect(
            find.descendant(
              of: find.byKey(const Key('ereaderReaderCreamHeader')),
              matching: find.textContaining('Chương Một: Khởi Đầu'),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: find.byKey(const Key('ereaderReaderCreamHeader')),
              matching: find.text('Tác Giả Mẫu'),
            ),
            findsOneWidget,
          );
          // Deduplicated: editorial header no longer repeats book title / chapter eyebrow.
          final listFinder = find.byKey(
            const PageStorageKey<String>('reader_sentence_list'),
          );
          final editorialHeader = find.byKey(
            const Key('ereaderEditorialHeader'),
          );
          expect(editorialHeader, findsOneWidget);
          expect(
            find.descendant(
              of: editorialHeader,
              matching: find.textContaining('CHƯƠNG 1 •'),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: editorialHeader,
              matching: find.textContaining('Sách Cuộn Dài'),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: listFinder,
              matching: find.textContaining('Chương Một: Khởi Đầu'),
            ),
            findsWidgets,
          );

          expect(
            find.byKey(const Key('ereaderInlineAudioBar')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('ereaderCompactAudioFooter')),
            findsOneWidget,
          );
          final footerSize = tester.getSize(
            find.byKey(const Key('ereaderCompactAudioFooter')),
          );
          expect(footerSize.height, lessThanOrEqualTo(72));
          final speedRect = tester.getRect(
            find.byKey(const Key('ereaderFooterSpeedBtn')),
          );
          final sleepRect = tester.getRect(
            find.byKey(const Key('ereaderFooterSleepBtn')),
          );
          expect(
            (speedRect.center.dy - sleepRect.center.dy).abs(),
            lessThan(2),
          );
          expect(sleepRect.left, greaterThanOrEqualTo(speedRect.right + 7));

          final headerRect = tester.getRect(
            find.byKey(const Key('ereaderReaderCreamHeader')),
          );
          final headerHeight = headerRect.height;
          final toolbarBtn = find.byKey(const Key('ereaderAudioToggleBtn'));
          final toolbarRectBefore = tester.getRect(toolbarBtn);
          expect(headerRect.top, closeTo(chromeRect.bottom, 1.0));
          expect(toolbarRectBefore.top, greaterThan(headerRect.bottom - 1.0));
          expect(_readerFrameRadius(tester), 28.0);

          final frameRectBefore = tester.getRect(
            find.byKey(const Key('ereaderReaderSheetFrame')),
          );
          final toolbarSurface = find.byKey(
            const Key('ereaderCompactToolbarSurface'),
          );
          expect(toolbarSurface, findsOneWidget);
          final toolbarSurfaceBefore = tester.getRect(toolbarSurface);
          expect(frameRectBefore.left, 16.0);
          expect(frameRectBefore.right, 375.0 - 16.0);
          expect(toolbarSurfaceBefore.left, closeTo(frameRectBefore.left, 0.5));
          expect(
            toolbarSurfaceBefore.right,
            closeTo(frameRectBefore.right, 0.5),
          );
          expect(toolbarSurfaceBefore.top, closeTo(frameRectBefore.top, 1.0));
          expect(
            find.descendant(
              of: toolbarSurface,
              matching: find.byKey(const Key('ereaderReaderBadgeParallax')),
            ),
            findsOneWidget,
          );
          final editorialTitleRect = tester.getRect(
            find.descendant(
              of: editorialHeader,
              matching: find.text('Chương Một: Khởi Đầu'),
            ),
          );
          expect(
            editorialTitleRect.left,
            closeTo(frameRectBefore.left + 20, 1.0),
          );

          final scrollController = _readerScrollController(tester);
          scrollController.jumpTo(headerHeight * 0.5);
          await tester.pump();
          // Prototype delayed scrub: radius stays 28 through the first 75%.
          expect(_readerFrameRadius(tester), closeTo(28.0, 0.7));
          final badgeTop = tester
              .widget<Positioned>(
                find.byKey(const Key('ereaderReaderBadgeParallax')),
              )
              .top!;
          expect(badgeTop, greaterThan(-12));
          expect(
            badgeTop,
            lessThanOrEqualTo(-12 + headerHeight * 0.12 * 0.5 + 0.5),
          );

          scrollController.jumpTo(headerHeight * 0.875);
          await tester.pumpAndSettle();
          expect(_readerFrameRadius(tester), closeTo(14.0, 0.7));

          scrollController.jumpTo(headerHeight + 100);
          await tester.pumpAndSettle();
          final headerAfter = find.byKey(const Key('ereaderReaderCreamHeader'));
          if (headerAfter.evaluate().isNotEmpty) {
            expect(
              tester.getRect(headerAfter).bottom,
              lessThanOrEqualTo(chromeRect.bottom + 0.5),
            );
          } else {
            expect(headerAfter, findsNothing);
          }
          expect(_readerFrameRadius(tester), 0.0);
          final frameRectAfter = tester.getRect(
            find.byKey(const Key('ereaderReaderSheetFrame')),
          );
          final toolbarSurfaceAfter = tester.getRect(toolbarSurface);
          expect(frameRectAfter.left, 16.0);
          expect(frameRectAfter.right, 375.0 - 16.0);
          expect(toolbarSurfaceAfter.left, closeTo(frameRectAfter.left, 0.5));
          expect(toolbarSurfaceAfter.right, closeTo(frameRectAfter.right, 0.5));
          expect(toolbarSurfaceAfter.top, closeTo(chromeRect.bottom, 1.0));
          final toolbarRectAfter = tester.getRect(toolbarBtn);
          expect(toolbarRectAfter.top, greaterThanOrEqualTo(chromeRect.bottom));
          expect(toolbarRectAfter.top, lessThan(toolbarRectBefore.top));
          expect(toolbarRectAfter.top, closeTo(chromeRect.bottom + 8, 2.0));
          final toolbarTokens = OnasComponentTokens.of(
            tester.element(toolbarBtn),
          );
          final toolbarAncestorColors = tester
              .widgetList<ColoredBox>(
                find.ancestor(
                  of: toolbarBtn,
                  matching: find.byType(ColoredBox),
                ),
              )
              .map((box) => box.color);
          expect(toolbarAncestorColors, contains(toolbarTokens.readerSheetBg));
          expect(
            find.byKey(const Key('ereaderContrastToggleBtn')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('readerAppearanceButton')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('ereaderInlineAudioBar')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('ereaderCompactAudioFooter')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'EPUB-style heading duplicating chapter title renders once in book and focus modes',
        (tester) async {
          const chapterTitle = 'Chương 14: Búp bê nhỏ mẫu trên bồn tắm';
          final book = _duplicateHeadingBook();
          final controller = PlayerController(initialBook: book);
          addTearDown(controller.dispose);
          final theme = await _pumpEreaderAtSize(
            tester,
            size: const Size(375, 812),
            playerController: controller,
          );
          await tester.tap(find.byKey(const Key('ereaderNavReader')));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('ereaderEditorialHeader')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byKey(const Key('ereaderEditorialHeader')),
              matching: find.text(chapterTitle),
            ),
            findsOneWidget,
          );
          expect(find.text(chapterTitle), findsOneWidget);
          expect(
            find.textContaining('Phùng Viễn Lượng kể lại', findRichText: true),
            findsOneWidget,
          );

          // Selecting the deduplicated title sentence still auto-scrolls
          // safely without missing-key or layout exceptions.
          controller.selectSentence(0);
          await tester.pumpAndSettle();
          controller.selectSentence(5);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Focus mode suppresses the same duplicate heading sentence while
          // keeping body sentences intact.
          theme.setReaderViewMode(ReaderViewMode.focus);
          await tester.pumpAndSettle();
          controller.selectSentence(0);
          await tester.pumpAndSettle();
          expect(find.text(chapterTitle), findsOneWidget);
          expect(
            find.textContaining('Phùng Viễn Lượng kể lại', findRichText: true),
            findsWidgets,
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'Compact 375x812 disables badge parallax and snaps auto-scroll under reduced motion',
        (tester) async {
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
          final controller = PlayerController(initialBook: _longScrollBook());
          addTearDown(controller.dispose);
          await _pumpEreaderAtSize(
            tester,
            size: const Size(375, 812),
            playerController: controller,
          );
          await tester.tap(find.byKey(const Key('ereaderNavReader')));
          await tester.pumpAndSettle();

          final headerRect = tester.getRect(
            find.byKey(const Key('ereaderReaderCreamHeader')),
          );
          final scrollController = _readerScrollController(tester);
          scrollController.jumpTo(headerRect.height * 0.5);
          await tester.pump();
          final badgeTop = tester
              .widget<Positioned>(
                find.byKey(const Key('ereaderReaderBadgeParallax')),
              )
              .top!;
          expect(badgeTop, -12.0);
          expect(_readerFrameRadius(tester), closeTo(28.0, 0.7));

          controller.selectSentence(12);
          await tester.pump();
          await tester.pump();
          await tester.pump();
          expect(scrollController.offset, greaterThan(0));
          expect(
            find.byKey(const Key('ereaderAudioToggleBtn')),
            findsOneWidget,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'Compact 300x700 and 375x812 avoid overflow at 2.0x text scale',
        (tester) async {
          for (final size in const [Size(300, 700), Size(375, 812)]) {
            final libraryController = LibraryController(
              initialBooks: buildSampleLibrary(),
            );
            addTearDown(libraryController.dispose);
            await _pumpEreaderAtSize(
              tester,
              appKey: ValueKey(size),
              size: size,
              libraryController: libraryController,
              textScale: 2.0,
            );
            expect(tester.takeException(), isNull);
            final libraryList = find.byKey(
              const PageStorageKey<String>('ereader_library_book_list'),
            );
            await tester.scrollUntilVisible(
              find.byKey(const Key('ereaderBookRow_de-men')),
              300,
              scrollable: find
                  .descendant(
                    of: libraryList,
                    matching: find.byWidgetPredicate(
                      (widget) =>
                          widget is Scrollable &&
                          widget.axisDirection == AxisDirection.down,
                    ),
                  )
                  .first,
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            final firstBook = find.byKey(const Key('ereaderBookRow_de-men'));
            expect(firstBook, findsOneWidget);
            await tester.tap(firstBook);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            await tester.tap(find.byKey(const Key('ereaderNavReader')));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(
              find.byKey(const Key('ereaderAudioToggleBtn')),
              findsOneWidget,
            );
            expect(
              find.byKey(const Key('ereaderCompactAudioFooter')),
              findsOneWidget,
            );
          }
        },
      );

      testWidgets(
        'Compact 375x812 mid-chapter auto-scroll advances without jumping back to offset 0',
        (tester) async {
          final controller = PlayerController(initialBook: _longScrollBook());
          addTearDown(controller.dispose);
          await _pumpEreaderAtSize(
            tester,
            size: const Size(375, 812),
            playerController: controller,
          );
          await tester.tap(find.byKey(const Key('ereaderNavReader')));
          await tester.pumpAndSettle();

          final scrollController = _readerScrollController(tester);
          expect(scrollController.offset, 0);

          controller.selectSentence(9);
          await tester.pumpAndSettle();
          final firstOffset = scrollController.offset;
          expect(firstOffset, greaterThan(0));

          controller.selectSentence(12);
          await tester.pumpAndSettle();
          final secondOffset = scrollController.offset;
          expect(secondOffset, greaterThanOrEqualTo(firstOffset));
          expect(secondOffset, greaterThan(0));
          expect(
            secondOffset,
            lessThan(scrollController.position.maxScrollExtent + 0.5),
          );

          final activeText = find.textContaining(
            'câu số 13',
            findRichText: true,
          );
          expect(activeText, findsWidgets);
          final chromeBottom = tester
              .getRect(find.byType(EreaderTopChrome))
              .bottom;
          final footerTop = tester
              .getRect(find.byKey(const Key('ereaderCompactAudioFooter')))
              .top;
          final activeRect = tester.getRect(activeText.first);
          expect(activeRect.top, greaterThanOrEqualTo(chromeBottom));
          expect(activeRect.top, lessThan(footerTop));
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'Short landscape 812x375 renders prose card left with inline audio and quick TOC right',
        (tester) async {
          await _pumpEreaderAtSize(tester, size: const Size(812, 375));
          await tester.tap(find.byKey(const Key('ereaderNavReader')));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('ereaderReaderCreamHeader')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('ereaderCompactAudioFooter')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('ereaderInlineAudioBar')),
            findsOneWidget,
          );
          expect(find.textContaining('Mục lục'), findsOneWidget);
          expect(
            find.textContaining('Tôi sống độc lập', findRichText: true),
            findsWidgets,
          );

          final toggleRect = tester.getRect(
            find.byKey(const Key('ereaderAudioToggleBtn')),
          );
          final audioRect = tester.getRect(
            find.byKey(const Key('ereaderInlineAudioBar')),
          );
          final proseRect = tester.getRect(
            find.textContaining('Tôi sống độc lập', findRichText: true).first,
          );
          final tocRect = tester.getRect(find.textContaining('Mục lục').first);
          expect(audioRect.left, greaterThan(toggleRect.right));
          expect(audioRect.right, lessThanOrEqualTo(796));
          expect(proseRect.right, lessThanOrEqualTo(audioRect.left));
          expect(tocRect.left, greaterThan(toggleRect.right));
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'Medium 768x1024 Reader uses two-pane layout with AudioDock right of prose',
        (tester) async {
          await _pumpEreaderAtSize(tester, size: const Size(768, 1024));
          await tester.tap(find.byKey(const Key('ereaderNavReader')));
          await tester.pumpAndSettle();

          expect(find.byType(OnasTwoPane), findsOneWidget);
          expect(find.byKey(const Key('ereaderAudioDock')), findsOneWidget);
          expect(
            find.byKey(const Key('ereaderCompactAudioFooter')),
            findsNothing,
          );
          expect(find.byKey(const Key('ereaderInlineAudioBar')), findsNothing);
          expect(
            find.byKey(const Key('ereaderReaderCreamHeader')),
            findsNothing,
          );
          final dockRect = tester.getRect(
            find.byKey(const Key('ereaderAudioDock')),
          );
          final toggleRect = tester.getRect(
            find.byKey(const Key('ereaderAudioToggleBtn')),
          );
          expect(dockRect.right, lessThanOrEqualTo(768));
          expect(dockRect.bottom, lessThanOrEqualTo(1024));
          expect(toggleRect.right, lessThan(dockRect.left));
          expect(find.textContaining('Mục lục'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'Medium 600x960 Reader two-pane AudioDock fits without overflow',
        (tester) async {
          await _pumpEreaderAtSize(tester, size: const Size(600, 960));
          await tester.tap(find.byKey(const Key('ereaderNavReader')));
          await tester.pumpAndSettle();

          expect(find.byType(OnasTwoPane), findsOneWidget);
          expect(find.byKey(const Key('ereaderAudioDock')), findsOneWidget);
          final dockRect = tester.getRect(
            find.byKey(const Key('ereaderAudioDock')),
          );
          expect(dockRect.right, lessThanOrEqualTo(600));
          expect(tester.takeException(), isNull);
        },
      );
    },
  );
}
