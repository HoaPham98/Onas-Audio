import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:mockito/mockito.dart';
import 'package:onas_app/controllers/library_controller.dart';
import 'package:onas_app/controllers/player_controller.dart';
import 'package:onas_app/controllers/tts_controller.dart';
import 'package:onas_app/main.dart';
import 'package:onas_app/models/audiobook_models.dart';
import 'package:onas_app/screens/voices_engine_screen.dart';
import 'package:onas_app/services/audio_player_backend.dart';
import 'package:onas_app/services/device_compute_specs.dart';
import 'package:onas_app/services/engine_telemetry_tracker.dart';
import 'package:onas_app/services/speech_service.dart';
import 'package:onas_app/theme/onas_theme.dart';
import 'package:onas_app/widgets/player_sheets.dart';

import 'tts_controller_test.mocks.dart';

TtsController _createStubTtsController() {
  final mock = MockSpeechEngineService();
  when(
    mock.subscribeStatus(),
  ).thenAnswer((_) => const Stream<EngineStatus>.empty());
  when(
    mock.subscribeMetrics(),
  ).thenAnswer((_) => const Stream<StreamingMetricsEvent>.empty());
  when(mock.defaultAssetRoot()).thenAnswer((_) async => '/tmp/onas-assets');
  when(mock.checkAssets(any)).thenAnswer(
    (_) async => const AssetStatus(
      root: '/tmp/onas-assets',
      allReady: true,
      items: [],
    ),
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

Future<void> _pumpAppAtSize(
  WidgetTester tester, {
  required Size size,
  List<DisplayFeature> displayFeatures = const [],
  ThemeController? themeController,
  PlayerController? playerController,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.view.displayFeatures = displayFeatures;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.view.resetDisplayFeatures();
  });

  await tester.pumpWidget(
    OnasApp(
      controller: _createStubTtsController(),
      libraryController: LibraryController(),
      playerController:
          playerController ??
          PlayerController(initialBook: buildSampleLibrary().first),
      themeController: themeController ?? ThemeController(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Onas Responsive Shell & Screens', () {
    testWidgets('Compact 375x812 uses bottom NavigationBar and filters library', (
      tester,
    ) async {
      await _pumpAppAtSize(tester, size: const Size(375, 812));

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.byType(MiniPlayerBar), findsOneWidget);
      expect(find.byKey(const PageStorageKey<String>('library_list')), findsOneWidget);
      expect(find.byKey(const PageStorageKey<String>('library_grid')), findsNothing);

      await tester.enterText(find.byType(TextField), 'Số Đỏ');
      await tester.pumpAndSettle();
      expect(find.text('Vũ Trọng Phụng'), findsOneWidget);
      expect(find.text('Clean Architecture'), findsNothing);
    });

    testWidgets('Medium 768x1024 uses NavigationRail', (tester) async {
      await _pumpAppAtSize(tester, size: const Size(768, 1024));

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byKey(const PageStorageKey<String>('library_grid')), findsOneWidget);
      expect(find.byKey(const PageStorageKey<String>('library_list')), findsNothing);
    });

    testWidgets('Expanded 1440x900 shows two-pane Reader TOC + sentences', (
      tester,
    ) async {
      await _pumpAppAtSize(tester, size: const Size(1440, 900));

      expect(find.byType(NavigationRail), findsOneWidget);
      await tester.tap(find.text('Đọc & Nghe'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Mục lục'), findsOneWidget);
      expect(
        find.textContaining('Tôi sống độc lập từ thuở bé'),
        findsWidgets,
      );
    });

    testWidgets('Short landscape 812x375 FullPlayer reflows without overflow', (
      tester,
    ) async {
      await _pumpAppAtSize(tester, size: const Size(812, 375));

      await tester.tap(find.textContaining('Dế Mèn Phiêu Lưu Ký').last);
      await tester.pumpAndSettle();

      expect(find.byType(FullPlayerView), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Foldable flat vertical hinge splits Reader around hinge gap', (
      tester,
    ) async {
      const verticalHinge = DisplayFeature(
        bounds: Rect.fromLTWH(410, 0, 20, 900),
        type: DisplayFeatureType.hinge,
        state: DisplayFeatureState.postureFlat,
      );
      await _pumpAppAtSize(
        tester,
        size: const Size(840, 900),
        displayFeatures: const [verticalHinge],
      );

      await tester.tap(find.text('Đọc & Nghe'));
      await tester.pumpAndSettle();

      final tocRect = tester.getRect(find.textContaining('Mục lục').first);
      expect(tocRect.right, lessThanOrEqualTo(410));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Foldable half-opened horizontal hinge splits FullPlayerView', (
      tester,
    ) async {
      const tabletopHinge = DisplayFeature(
        bounds: Rect.fromLTWH(0, 440, 840, 20),
        type: DisplayFeatureType.fold,
        state: DisplayFeatureState.postureHalfOpened,
      );
      await _pumpAppAtSize(
        tester,
        size: const Size(840, 900),
        displayFeatures: const [tabletopHinge],
      );

      await tester.tap(find.textContaining('Dế Mèn Phiêu Lưu Ký').last);
      await tester.pumpAndSettle();

      expect(find.byType(FullPlayerView), findsOneWidget);
      final sliderRect = tester.getRect(find.byType(Slider));
      expect(sliderRect.top, greaterThanOrEqualTo(460));
      expect(tester.takeException(), isNull);
    });

    testWidgets('VoicesEngineScreen switches ThemeMode and Light presets', (
      tester,
    ) async {
      final themeCtrl = ThemeController(initialMode: ThemeMode.dark);
      final playerCtrl = PlayerController(
        initialBook: buildSampleLibrary().first,
      );
      await _pumpAppAtSize(
        tester,
        size: const Size(1280, 860),
        themeController: themeCtrl,
        playerController: playerCtrl,
      );

      await tester.tap(find.byKey(const Key('sidebarSettingsButton')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sáng'));
      await tester.pumpAndSettle();
      expect(themeCtrl.themeMode, ThemeMode.light);
      expect(themeCtrl.lightPreset, OnasLightPreset.ivoryOnSand);

      await tester.tap(find.text('Paperwhite Stone'));
      await tester.pumpAndSettle();
      expect(themeCtrl.lightPreset, OnasLightPreset.tonalStone);

      final listScrollable = find.descendant(
        of: find.byKey(const PageStorageKey<String>('voices_engine_list')),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('advancedSettingsTile')),
        200,
        scrollable: listScrollable,
      );
      await tester.tap(find.byKey(const Key('advancedSettingsTile')));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text(AudioPlayerEngine.justAudio.label),
        200,
        scrollable: listScrollable,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(AudioPlayerEngine.soloud.label));
      await tester.pumpAndSettle();
      expect(playerCtrl.audioPlayerEngine, AudioPlayerEngine.soloud);

      await tester.tap(find.text(AudioPlayerEngine.justAudio.label));
      await tester.pumpAndSettle();
      expect(playerCtrl.audioPlayerEngine, AudioPlayerEngine.justAudio);
    });

    testWidgets(
      'FullPlayerView includes 5-button transport and Action Dock bottom sheets',
      (tester) async {
        await _pumpAppAtSize(tester, size: const Size(400, 820));

        expect(find.byTooltip('Tua lùi 15 giây'), findsOneWidget);

        await tester.tap(find.textContaining('Dế Mèn Phiêu Lưu Ký').last);
        await tester.pumpAndSettle();

        expect(find.byType(FullPlayerView), findsOneWidget);
        expect(find.byTooltip('Chương trước'), findsOneWidget);
        expect(find.byTooltip('Chương sau'), findsOneWidget);
        expect(find.byIcon(Icons.push_pin_outlined), findsOneWidget);
        expect(find.byIcon(Icons.record_voice_over_rounded), findsNothing);

        // Verify 5 circular transport buttons share the same vertical centerline.
        final prevCenterY = tester.getCenter(find.byTooltip('Chương trước')).dy;
        final rewindCenterY = tester
            .getCenter(find.byTooltip('Tua lùi 15 giây'))
            .dy;
        final playCenterY = tester
            .getCenter(
              find.descendant(
                of: find.byType(FullPlayerView),
                matching: find.byIcon(Icons.play_arrow_rounded),
              ),
            )
            .dy;
        final forwardCenterY = tester
            .getCenter(find.byTooltip('Tua tới 15 giây'))
            .dy;
        final nextCenterY = tester.getCenter(find.byTooltip('Chương sau')).dy;
        expect((prevCenterY - playCenterY).abs(), lessThanOrEqualTo(1.0));
        expect((rewindCenterY - playCenterY).abs(), lessThanOrEqualTo(1.0));
        expect((forwardCenterY - playCenterY).abs(), lessThanOrEqualTo(1.0));
        expect((nextCenterY - playCenterY).abs(), lessThanOrEqualTo(1.0));

        await tester.tap(find.text('Hẹn giờ'));
        await tester.pumpAndSettle();
        expect(find.text('Hết chương hiện tại'), findsOneWidget);
      },
    );

    testWidgets(
      'ReaderScreen pauses auto-scroll on manual drag and resumes on button tap',
      (tester) async {
        final longBook = Audiobook(
          id: 'long_b1',
          title: 'Long Book',
          author: 'Author',
          language: 'VI',
          coverColor: const Color(0xFF334455),
          chapters: [
            Chapter(
              id: 'c1',
              title: 'Chương 1',
              sentences: [
                for (var i = 0; i < 20; i++)
                  Sentence(
                    id: 's$i',
                    text: 'Đây là câu số ${i + 1} đủ dài để danh sách có thể cuộn được.',
                    durationSeconds: 4,
                  ),
              ],
            ),
          ],
        );
        await _pumpAppAtSize(
          tester,
          size: const Size(400, 600),
          playerController: PlayerController(initialBook: longBook),
        );

        await tester.tap(find.text('Đọc & Nghe'));
        await tester.pumpAndSettle();

        expect(find.text('Quay lại câu đang phát'), findsNothing);

        await tester.drag(
          find.byKey(const PageStorageKey<String>('reader_sentence_list')),
          const Offset(0, -180),
        );
        await tester.pumpAndSettle();

        expect(find.text('Quay lại câu đang phát'), findsOneWidget);

        await tester.tap(find.text('Quay lại câu đang phát'));
        await tester.pumpAndSettle();
        expect(find.text('Quay lại câu đang phát'), findsNothing);
      },
    );

    testWidgets(
      'Hybrid Editorial Reader groups paragraphs, switches modes via Aa, and auto-scrolls on chapter switch',
      (tester) async {
        final ch1Sentences = List.generate(
          25,
          (i) => Sentence(
            id: 'c1_s$i',
            text: 'Chương một câu số $i với nội dung khá dài để thử nghiệm cuộn trang.',
            paragraphId: 'c1_p${i ~/ 3}',
            paragraphKind: i == 0 ? 'heading' : 'body',
          ),
        );
        final ch2Sentences = List.generate(
          25,
          (i) => Sentence(
            id: 'c2_s$i',
            text: 'Chương hai câu số $i tiếp nối mạch truyện mượt mà.',
            paragraphId: 'c2_p${i ~/ 3}',
            paragraphKind: 'body',
          ),
        );
        final book = Audiobook(
          id: 'editorial_book',
          title: 'Sách Editorial',
          author: 'Tác giả A',
          language: 'vi',
          coverColor: const Color(0xFFB45309),
          chapters: [
            Chapter(id: 'c1', title: 'Chương 1', sentences: ch1Sentences),
            Chapter(id: 'c2', title: 'Chương 2', sentences: ch2Sentences),
          ],
        );

        final ctrl = PlayerController(initialBook: book);
        final themeCtrl = ThemeController();
        await _pumpAppAtSize(
          tester,
          size: const Size(430, 720),
          playerController: ctrl,
          themeController: themeCtrl,
        );

        await tester.tap(find.text('Đọc & Nghe'));
        await tester.pumpAndSettle();

        // Book Page mode renders grouped paragraph prose (3 sentences joined).
        expect(
          find.textContaining('Chương một câu số 1', findRichText: true),
          findsOneWidget,
        );

        // Open Aa appearance sheet and switch to Focus mode + increase font size.
        await tester.tap(find.byKey(const Key('readerAppearanceButton')));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Tập trung'));
        await tester.pumpAndSettle();
        expect(themeCtrl.readerViewMode, ReaderViewMode.focus);

        await tester.tap(find.byKey(const Key('readerFontIncreaseBtn')));
        await tester.pumpAndSettle();
        expect(themeCtrl.readerFontSize, 19.0);

        // Dismiss sheet.
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();

        // Switch back to Book Page and test cross-chapter auto-scroll.
        themeCtrl.setReaderViewMode(ReaderViewMode.bookPage);
        await tester.pumpAndSettle();

        // Scroll down in Chapter 1, then switch to Chapter 2 and jump to sentence 18.
        await tester.drag(
          find.byKey(const PageStorageKey<String>('reader_sentence_list')),
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();

        ctrl.selectChapter(1);
        await tester.pumpAndSettle();
        ctrl.selectSentence(18);
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Chương hai câu số 18', findRichText: true),
          findsOneWidget,
        );

        ctrl.dispose();
        themeCtrl.dispose();
      },
    );

    testWidgets(
      'VoicesEngineScreen displays Engine & Cài đặt telemetry card and policy toggle',
      (WidgetTester tester) async {
        final telemetry = EngineTelemetryTracker(
          initialActiveBackend: 'vulkan',
          initialTotalSynthMs: 1200,
          initialTotalAudioMs: 2000,
          initialSampleCount: 2,
          initialLastTtfaMs: 310,
        );
        final mockSpeech = MockSpeechEngineService();
        when(
          mockSpeech.subscribeStatus(),
        ).thenAnswer((_) => const Stream<EngineStatus>.empty());
        when(
          mockSpeech.subscribeMetrics(),
        ).thenAnswer((_) => const Stream<StreamingMetricsEvent>.empty());
        final ttsCtrl = TtsController(
          mockSpeech,
          telemetryTracker: telemetry,
        );
        final themeCtrl = ThemeController();
        final playerCtrl = PlayerController(
          telemetryTracker: telemetry,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: OnasTheme.light(),
            home: Scaffold(
              body: VoicesEngineScreen(
                ttsController: ttsCtrl,
                themeController: themeCtrl,
                playerController: playerCtrl,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Engine & Cài đặt'), findsOneWidget);
        // Expand Hiệu năng & Nâng cao for synthesisPolicyToggle.
        await tester.scrollUntilVisible(
          find.byKey(const Key('advancedSettingsTile')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.byKey(const Key('advancedSettingsTile')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('advancedSettingsTile')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('synthesisPolicyToggle')),
          findsOneWidget,
        );

        // Production default hides telemetry; 7 taps on appVersionTile unlocks it.
        expect(
          find.byKey(const ValueKey<String>('engineTelemetryCard')),
          findsNothing,
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('appVersionTile')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        for (var i = 0; i < 7; i++) {
          await tester.tap(find.byKey(const Key('appVersionTile')));
        }
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('engineTelemetryCard')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('engineTelemetryCard')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('computeBackendBadge')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('avgRtfMetricTile')),
          findsOneWidget,
        );

        playerCtrl.dispose();
        ttsCtrl.dispose();
        themeCtrl.dispose();
        telemetry.dispose();
      },
    );

    testWidgets(
      'VoicesEngineScreen distinguishes explicit CPU vs GPU fallback and switches compute backend at 375dp 2.0x text scale',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(375, 812);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final telemetry = EngineTelemetryTracker(
          initialTotalSynthMs: 800,
          initialTotalAudioMs: 1000,
          initialSampleCount: 1,
        );
        final mockSpeech = MockSpeechEngineService();
        when(
          mockSpeech.subscribeStatus(),
        ).thenAnswer((_) => const Stream<EngineStatus>.empty());
        when(
          mockSpeech.subscribeMetrics(),
        ).thenAnswer((_) => const Stream<StreamingMetricsEvent>.empty());
        when(mockSpeech.defaultAssetRoot()).thenAnswer((_) async => '/assets');
        when(mockSpeech.checkAssets(any)).thenAnswer(
          (_) async => const AssetStatus(
            root: '/assets',
            allReady: true,
            items: [],
          ),
        );
        var nextStatus = const EngineStatus(
          phase: EnginePhase.ready,
          assetRoot: '/assets',
          threads: 8,
          buildVersion: 'dev',
          activeBackend: 'cpu',
          backendFallbackReason: null,
          activeEngine: LocalTtsEngineKind.vieNeuV3Turbo,
          activeVoice: 'ngoc_huyen',
          sampleRate: 48000,
        );
        when(mockSpeech.getStatus()).thenAnswer((_) async => nextStatus);
        when(
          mockSpeech.initEngine(
            assetRoot: anyNamed('assetRoot'),
            threads: anyNamed('threads'),
            backend: anyNamed('backend'),
          ),
        ).thenAnswer((inv) async {
          final b = inv.namedArguments[#backend] as ComputeBackendPreference;
          if (b == ComputeBackendPreference.gpu) {
            nextStatus = const EngineStatus(
              phase: EnginePhase.ready,
              assetRoot: '/assets',
              threads: 8,
              buildVersion: 'dev',
              activeBackend: 'cpu',
              backendFallbackReason: 'vkCreateInstance failed',
              activeEngine: LocalTtsEngineKind.vieNeuV3Turbo,
              activeVoice: 'ngoc_huyen',
              sampleRate: 48000,
            );
          }
          return nextStatus;
        });

        const specs = DeviceComputeSpecs(
          logicalCores: 16,
          isApplePlatform: false,
        );
        final ttsCtrl = TtsController(
          mockSpeech,
          telemetryTracker: telemetry,
          deviceSpecs: specs,
        );
        final themeCtrl = ThemeController();
        final playerCtrl = PlayerController(telemetryTracker: telemetry);
        addTearDown(() {
          playerCtrl.dispose();
          ttsCtrl.dispose();
          themeCtrl.dispose();
          telemetry.dispose();
        });

        await ttsCtrl.bootstrap();
        await ttsCtrl.initializeEngine('/assets');

        await tester.pumpWidget(
          MaterialApp(
            theme: OnasTheme.light(),
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
              child: Scaffold(
                body: VoicesEngineScreen(
                  ttsController: ttsCtrl,
                  themeController: themeCtrl,
                  playerController: playerCtrl,
                  initialDeveloperMode: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const Key('advancedSettingsTile')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.byKey(const Key('advancedSettingsTile')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('advancedSettingsTile')));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const Key('computeBackendToggle')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('computeBackendToggle')), findsOneWidget);
        expect(find.byKey(const Key('cpuThreadsSlider')), findsOneWidget);
        expect(find.text('8 / 16 luồng (Khuyến nghị: 8)'), findsOneWidget);
        expect(find.byKey(const Key('gpuFallbackWarningText')), findsNothing);

        // Tap Vulkan (GPU) segment -> hot-reinit triggers fallback warning + resets telemetry
        final toggleFinder = find.byKey(const Key('computeBackendToggle'));
        final vulkanFinder = find.descendant(
          of: toggleFinder,
          matching: find.text('Vulkan (GPU)'),
        );
        await tester.ensureVisible(vulkanFinder);
        await tester.pumpAndSettle();
        await tester.tap(vulkanFinder);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('gpuFallbackWarningText')), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('CPU (Fallback)'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('CPU (Fallback)'), findsOneWidget);
        expect(telemetry.sampleCount, 0);
        expect(tester.takeException(), isNull);

        final semanticsHandle = tester.ensureSemantics();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        semanticsHandle.dispose();
      },
    );

    test(
      'PlayerController.loadBook restores progress by default and openOrResumeBook preserves active book',
      () {
        final bookA = Audiobook(
          id: 'book-a',
          title: 'Sách A',
          author: 'Tác giả A',
          language: 'vi',
          coverColor: const Color(0xFF334155),
          progress: 0.75,
          currentChapterIndex: 1,
          currentSentenceIndex: 2,
          chapters: const [
            Chapter(
              id: 'ch-1',
              title: 'Chương 1',
              sentences: [
                Sentence(id: 's1', text: 'Câu 1', durationSeconds: 2),
              ],
            ),
            Chapter(
              id: 'ch-2',
              title: 'Chương 2',
              sentences: [
                Sentence(id: 's2', text: 'Câu 2.0', durationSeconds: 2),
                Sentence(id: 's3', text: 'Câu 2.1', durationSeconds: 2),
                Sentence(id: 's4', text: 'Câu 2.2', durationSeconds: 2),
              ],
            ),
          ],
        );
        final bookB = Audiobook(
          id: 'book-b',
          title: 'Sách B',
          author: 'Tác giả B',
          language: 'vi',
          coverColor: const Color(0xFF475569),
          progress: 0.5,
          currentChapterIndex: 1,
          currentSentenceIndex: 1,
          chapters: const [
            Chapter(
              id: 'b-ch-1',
              title: 'B Chương 1',
              sentences: [
                Sentence(id: 'bs1', text: 'B Câu 1', durationSeconds: 2),
              ],
            ),
            Chapter(
              id: 'b-ch-2',
              title: 'B Chương 2',
              sentences: [
                Sentence(id: 'bs2', text: 'B Câu 2.0', durationSeconds: 2),
                Sentence(id: 'bs3', text: 'B Câu 2.1', durationSeconds: 2),
              ],
            ),
          ],
        );

        final ctrl = PlayerController(initialBook: bookA);
        addTearDown(ctrl.dispose);

        expect(ctrl.chapterIndex, 1);
        expect(ctrl.sentenceIndex, 2);
        expect(ctrl.isPlaying, isFalse);

        // Switching to Book B restores Book B's persisted progress by default.
        ctrl.openOrResumeBook(bookB);
        expect(ctrl.activeBook?.id, 'book-b');
        expect(ctrl.chapterIndex, 1);
        expect(ctrl.sentenceIndex, 1);
        expect(ctrl.isPlaying, isTrue);

        // Pause Book B and advance locally; tapping Book B again even with a
        // stale snapshot preserves live position and resumes playback.
        ctrl.selectSentence(0);
        ctrl.togglePlayPause();
        expect(ctrl.isPlaying, isFalse);
        expect(ctrl.sentenceIndex, 0);

        ctrl.openOrResumeBook(bookB);
        expect(ctrl.chapterIndex, 1);
        expect(ctrl.sentenceIndex, 0);
        expect(ctrl.isPlaying, isTrue);
      },
    );

    testWidgets(
      'tapping book with saved progress in Library opens Reader at persisted chapter and resumes when active',
      (tester) async {
        final bookA = Audiobook(
          id: 'book-a',
          title: 'Truyện Kiều',
          author: 'Nguyễn Du',
          language: 'vi',
          coverColor: const Color(0xFF1E293B),
          progress: 0.65,
          currentChapterIndex: 1,
          currentSentenceIndex: 1,
          chapters: const [
            Chapter(
              id: 'a-ch-1',
              title: 'Chương 1',
              sentences: [
                Sentence(id: 'as1', text: 'Mở đầu chương một.', durationSeconds: 2),
              ],
            ),
            Chapter(
              id: 'a-ch-2',
              title: 'Chương 50',
              sentences: [
                Sentence(id: 'as2', text: 'Câu đầu chương năm mươi.', durationSeconds: 2),
                Sentence(id: 'as3', text: 'Câu đang nghe ở chương năm mươi.', durationSeconds: 2),
              ],
            ),
          ],
        );

        final libCtrl = LibraryController(initialBooks: [bookA]);
        final playerCtrl = PlayerController(initialBook: bookA);
        final themeCtrl = ThemeController();
        addTearDown(() {
          libCtrl.dispose();
          playerCtrl.dispose();
          themeCtrl.dispose();
        });

        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          OnasApp(
            controller: _createStubTtsController(),
            libraryController: libCtrl,
            playerController: playerCtrl,
            themeController: themeCtrl,
          ),
        );
        await tester.pumpAndSettle();

        // Tap book card in Library -> opens Reader at Chapter 50, sentence 1, playing.
        await tester.tap(find.text('Truyện Kiều').first);
        await tester.pumpAndSettle();

        expect(playerCtrl.chapterIndex, 1);
        expect(playerCtrl.sentenceIndex, 1);
        expect(playerCtrl.isPlaying, isTrue);
        expect(
          find.textContaining('Câu đang nghe ở chương năm mươi.', findRichText: true),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'desktop sidebar toggles collapse/expand and places Settings + version at bottom',
      (tester) async {
        await _pumpAppAtSize(tester, size: const Size(1280, 860));

        NavigationRail rail() =>
            tester.widget<NavigationRail>(find.byType(NavigationRail));

        expect(rail().extended, isTrue);
        expect(find.byKey(const Key('sidebarToggleBtn')), findsOneWidget);
        expect(find.byKey(const Key('sidebarSettingsButton')), findsOneWidget);
        expect(find.byKey(const Key('sidebarVersionText')), findsOneWidget);
        expect(find.text('v0.4.0'), findsOneWidget);
        expect(find.text('Cài đặt'), findsOneWidget);

        // Collapse sidebar.
        await tester.tap(find.byKey(const Key('sidebarToggleBtn')));
        await tester.pumpAndSettle();
        expect(rail().extended, isFalse);
        expect(find.byKey(const Key('sidebarSettingsButton')), findsOneWidget);
        expect(find.byKey(const Key('sidebarVersionText')), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Open Settings (VoicesEngineScreen) from collapsed bottom icon.
        await tester.tap(find.byKey(const Key('sidebarSettingsButton')));
        await tester.pumpAndSettle();
        expect(find.text('Engine & Cài đặt'), findsOneWidget);

        // Expand sidebar back.
        await tester.tap(find.byKey(const Key('sidebarToggleBtn')));
        await tester.pumpAndSettle();
        expect(rail().extended, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
