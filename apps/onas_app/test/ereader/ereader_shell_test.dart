import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:google_fonts/google_fonts.dart';
import 'package:mockito/mockito.dart';
import 'package:onas_app/controllers/library_controller.dart';
import 'package:onas_app/controllers/player_controller.dart';
import 'package:onas_app/controllers/tts_controller.dart';
import 'package:onas_app/main.dart';
import 'package:onas_app/models/audiobook_models.dart';
import 'package:onas_app/services/speech_service.dart';
import 'package:onas_app/theme/onas_theme.dart';
import 'package:onas_app/widgets/ereader_chrome.dart';
import 'package:onas_app/widgets/player_sheets.dart';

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
  required Size size,
  List<DisplayFeature> displayFeatures = const [],
  Audiobook? initialBook,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.view.displayFeatures = displayFeatures;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.view.resetDisplayFeatures();
  });

  final themeController = ThemeController(
    initialMode: ThemeMode.light,
  );
  addTearDown(themeController.dispose);

  final playerController = PlayerController(
    initialBook: initialBook ?? buildSampleLibrary().first,
  );
  addTearDown(playerController.dispose);

  await tester.pumpWidget(
    OnasApp(
      controller: _createStubTtsController(),
      libraryController: LibraryController(),
      playerController: playerController,
      themeController: themeController,
    ),
  );
  await tester.pumpAndSettle();
  return themeController;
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
        Navigator.of(
          tester.element(find.textContaining('Tốc độ phát')),
        ).pop();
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
        expect(find.text('Tốc độ: 1×'), findsOneWidget);

        await tester.tap(find.byKey(const Key('ereaderFooterSpeedBtn')));
        await tester.pumpAndSettle();

        expect(find.textContaining('Tốc độ phát'), findsOneWidget);
        await tester.tap(find.text('1.5x'));
        await tester.pumpAndSettle();

        Navigator.of(
          tester.element(find.textContaining('Tốc độ phát')),
        ).pop();
        await tester.pumpAndSettle();

        expect(find.text('Tốc độ: 1.5×'), findsOneWidget);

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
}
