import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:google_fonts/google_fonts.dart';
import 'package:mockito/mockito.dart';
import 'package:onas_app/controllers/player_controller.dart';
import 'package:onas_app/controllers/tts_controller.dart';
import 'package:onas_app/data/audiobook_repository.dart';
import 'package:onas_app/screens/voices_engine_screen.dart';
import 'package:onas_app/services/engine_telemetry_tracker.dart';
import 'package:onas_app/services/router_telemetry_service.dart';
import 'package:onas_app/services/router_telemetry_sink.dart';
import 'package:onas_app/services/speech_service.dart';
import 'package:onas_app/services/tts_asset_manager.dart';
import 'package:onas_app/theme/onas_theme.dart';

import 'tts_controller_test.mocks.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  MockSpeechEngineService buildMockSpeech() {
    final mockSpeech = MockSpeechEngineService();
    when(
      mockSpeech.subscribeStatus(),
    ).thenAnswer((_) => const Stream<EngineStatus>.empty());
    when(
      mockSpeech.subscribeMetrics(),
    ).thenAnswer((_) => const Stream<StreamingMetricsEvent>.empty());
    when(
      mockSpeech.defaultAssetRoot(),
    ).thenAnswer((_) async => r'D:\assets\vieneu');
    when(mockSpeech.setViPocketScales(any)).thenAnswer((_) async {});
    when(mockSpeech.checkAssets(any)).thenAnswer(
      (_) async => const AssetStatus(
        root: r'D:\assets\vieneu',
        allReady: true,
        items: [],
      ),
    );
    when(
      mockSpeech.checkAssetsForEngine(
        assetRoot: anyNamed('assetRoot'),
        engine: anyNamed('engine'),
        voiceId: anyNamed('voiceId'),
      ),
    ).thenAnswer(
      (_) async => const AssetStatus(
        root: r'D:\assets\vieneu',
        allReady: false,
        items: [
          AssetFileStatus(
            id: 'vipocket_model',
            label: 'ViPocket-TTS v1 FP16 ONNX',
            path: r'D:\assets\vieneu\models\vipocket_tts_v1_fp16.onnx',
            ok: false,
            detail: 'File not found',
          ),
        ],
      ),
    );
    when(mockSpeech.getStatus()).thenAnswer(
      (_) async => const EngineStatus(
        phase: EnginePhase.ready,
        assetRoot: r'D:\assets\vieneu',
        threads: 8,
        buildVersion: 'dev',
        activeBackend: 'cpu',
        activeEngine: LocalTtsEngineKind.vieNeuV3Turbo,
        activeVoice: 'ngoc_huyen',
        sampleRate: 48000,
      ),
    );
    when(
      mockSpeech.initEngine(
        assetRoot: anyNamed('assetRoot'),
        threads: anyNamed('threads'),
        backend: anyNamed('backend'),
        engine: anyNamed('engine'),
        voiceId: anyNamed('voiceId'),
      ),
    ).thenAnswer((inv) async {
      final eng = inv.namedArguments[#engine] as LocalTtsEngineKind;
      final v = inv.namedArguments[#voiceId] as String;
      return EngineStatus(
        phase: EnginePhase.ready,
        assetRoot: r'D:\assets\vieneu',
        threads: 8,
        buildVersion: 'dev',
        activeBackend: 'cpu',
        activeEngine: eng,
        activeVoice: v,
        sampleRate: eng == LocalTtsEngineKind.vieNeuV3Turbo ? 48000 : 24000,
      );
    });
    return mockSpeech;
  }

  Future<void> expectAllA11yGuidelines(WidgetTester tester) async {
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  }

  group('ViPocket-TTS v1 VoicesEngineScreen UI', () {
    testWidgets(
      'switches to ViPocketV1, renders download card, scales sliders, and passes a11y',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final tempDir = Directory.systemTemp;

        final mockSpeech = buildMockSpeech();
        final assetMgr = TtsAssetManager(
          mockSpeech,
          supportDirProvider: () async => tempDir,
          externalDirProvider: () async => null,
        );
        final telemetry = EngineTelemetryTracker();
        final ttsCtrl = TtsController(
          mockSpeech,
          assetManager: assetMgr,
          telemetryTracker: telemetry,
        );
        final themeCtrl = ThemeController();
        final playerCtrl = PlayerController(telemetryTracker: telemetry);
        addTearDown(ttsCtrl.dispose);
        addTearDown(playerCtrl.dispose);

        await ttsCtrl.bootstrap();

        await tester.pumpWidget(
          MaterialApp(
            theme: OnasTheme.light(),
            home: Scaffold(
              body: VoicesEngineScreen(
                ttsController: ttsCtrl,
                themeController: themeCtrl,
                playerController: playerCtrl,
                supportsViPocketLocalEngine: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const Key('localEngineSelectorCard')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('localEngineSelectorCard')), findsOneWidget);
        expect(find.byKey(const Key('viPocketNoiseScaleSlider')), findsNothing);

        await tester.tap(find.byKey(const Key('localEngineChip_viPocketV1')));
        await tester.pumpAndSettle();

        expect(ttsCtrl.localEngine, LocalTtsEngineKind.viPocketV1);
        await tester.scrollUntilVisible(
          find.byKey(const Key('viPocketNoiseScaleSlider')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('viPocketNoiseScaleSlider')), findsOneWidget);
        expect(find.byKey(const Key('viPocketLengthScaleSlider')), findsNothing);
        expect(find.byKey(const Key('viPocketNoiseScaleWSlider')), findsOneWidget);
        expect(find.byKey(const Key('resetViPocketScalesButton')), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byKey(const Key('downloadAssetsButton')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('downloadAssetsButton')), findsOneWidget);

        await expectAllA11yGuidelines(tester);

        await ttsCtrl.setViPocketScales(noiseScale: 0.85, lengthScale: 1.25);
        await tester.pumpAndSettle();
        expect(ttsCtrl.viPocketScales.noiseScale, closeTo(0.85, 1e-6));
        expect(ttsCtrl.viPocketScales.lengthScale, closeTo(1.0, 1e-6));

        await tester.scrollUntilVisible(
          find.byKey(const Key('resetViPocketScalesButton')),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('resetViPocketScalesButton')));
        await tester.pumpAndSettle();
        expect(ttsCtrl.viPocketScales.noiseScale, closeTo(0.667, 1e-6));
        expect(ttsCtrl.viPocketScales.lengthScale, closeTo(1.0, 1e-6));

        await tester.scrollUntilVisible(
          find.byKey(const Key('localEngineChip_viPocketV2')),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('localEngineChip_viPocketV2')));
        await tester.pumpAndSettle();
        expect(ttsCtrl.localEngine, LocalTtsEngineKind.viPocketV2);
        expect(find.byKey(const Key('localVoiceChip_ngoc_huyen')), findsOneWidget);
        expect(find.byKey(const Key('localVoiceChip_thien_tam_duc')), findsOneWidget);
        expect(find.byKey(const Key('viPocketLengthScaleSlider')), findsNothing);
        await tester.tap(find.byKey(const Key('localVoiceChip_thien_tam_duc')));
        await tester.pumpAndSettle();
        expect(ttsCtrl.localVoice, 'thien_tam_duc');
        expect(ttsCtrl.viPocketScales.lengthScale, closeTo(0.85, 1e-6));
      },
    );

    test('TtsAssetManifest selects FP16 on mobile and FP32 on desktop', () {
      final mobileEntries = TtsAssetManifest.entriesForEngine(
        LocalTtsEngineKind.viPocketV1,
        isMobile: true,
      );
      expect(mobileEntries.first.relativePath, 'models/vipocket_tts_v1_fp16.onnx');
      expect(mobileEntries.first.expectedBytes, 21201948);
      expect(
        mobileEntries.first.sha256,
        '0fadb8526f456a669d58a2e03a64dbb17b76d5d1e0ee1447bed5ed79d4509989',
      );

      final desktopEntries = TtsAssetManifest.entriesForEngine(
        LocalTtsEngineKind.viPocketV1,
        isMobile: false,
      );
      expect(desktopEntries.first.relativePath, 'models/vipocket_tts_v1_fp32.onnx');
      expect(desktopEntries.first.expectedBytes, 41953251);
      expect(
        desktopEntries.first.sha256,
        '9bb64de48c9d41fbe2fbae5d1b052c0899480930e0497bd5710f362bdb052225',
      );

      final v2MobileEntries = TtsAssetManifest.entriesForEngine(
        LocalTtsEngineKind.viPocketV2,
        isMobile: true,
      );
      expect(v2MobileEntries.first.relativePath, 'models/vipocket_tts_v2_fp16.onnx');
      expect(v2MobileEntries.first.expectedBytes, 46874559);
      expect(
        v2MobileEntries.first.sha256,
        '367446ada23b651668ab21950c0bd290c95b566186cd282f4237f59df930780f',
      );
      expect(v2MobileEntries[1].relativePath, 'g2p/sea_g2p.bin');

      final v2DesktopEntries = TtsAssetManifest.entriesForEngine(
        LocalTtsEngineKind.viPocketV2,
        isMobile: false,
      );
      expect(v2DesktopEntries.first.relativePath, 'models/vipocket_tts_v2_fp32.onnx');
      expect(v2DesktopEntries.first.expectedBytes, 93291378);
      expect(
        v2DesktopEntries.first.sha256,
        '1a4d96d76210640a93ca51ec6e3357afc909201f5225092d75fe92092c397ef3',
      );
      expect(v2DesktopEntries[1].relativePath, 'g2p/sea_g2p.bin');
    });

    test('AudiobookRepository & TtsController allow ViPocketV1/V2 on mobile and block VieNeu', () async {
      expect(
        AudiobookRepository.resolvePlatformLocalEngine('vieNeuV3Turbo', isMobile: true),
        LocalTtsEngineKind.viPocketV1,
      );
      expect(
        AudiobookRepository.resolvePlatformLocalEngine('viPocketV2', isMobile: true),
        LocalTtsEngineKind.viPocketV2,
      );
      expect(
        AudiobookRepository.resolvePlatformLocalEngine('vieNeuV3Turbo', isMobile: false),
        LocalTtsEngineKind.vieNeuV3Turbo,
      );
      expect(
        AudiobookRepository.resolvePlatformLocalEngine('kokoroViWeb', isMobile: false),
        LocalTtsEngineKind.viPocketV1,
      );

      final mockSpeech = buildMockSpeech();
      final ctrl = TtsController(
        mockSpeech,
        isMobilePlatform: true,
        initialLocalEngine: LocalTtsEngineKind.vieNeuV3Turbo,
        initialViPocketScales: const ViPocketScales(
          noiseScale: 0.667,
          lengthScale: 1.5,
          noiseScaleW: 0.45,
        ),
      );
      expect(ctrl.localEngine, LocalTtsEngineKind.viPocketV1);
      expect(ctrl.localVoice, 'vipocket_v1');
      expect(ctrl.viPocketScales.lengthScale, closeTo(1.0, 1e-6));

      await ctrl.setLocalEngine(LocalTtsEngineKind.vieNeuV3Turbo);
      expect(ctrl.localEngine, LocalTtsEngineKind.viPocketV1);

      await ctrl.setLocalEngine(LocalTtsEngineKind.viPocketV2);
      expect(ctrl.localEngine, LocalTtsEngineKind.viPocketV2);
      expect(ctrl.localVoice, 'ngoc_huyen');
      expect(ctrl.viPocketScales.lengthScale, closeTo(1.0, 1e-6));
    });

    testWidgets(
      'VoicesEngineScreen hides VieNeu and compute backend on mobile',
      (tester) async {
        final mockSpeech = buildMockSpeech();
        final ttsCtrl = TtsController(
          mockSpeech,
          isMobilePlatform: true,
          initialLocalEngine: LocalTtsEngineKind.vieNeuV3Turbo,
        );
        final themeCtrl = ThemeController();
        final playerCtrl = PlayerController();

        await tester.pumpWidget(
          MaterialApp(
            theme: OnasTheme.light(),
            home: Scaffold(
              body: VoicesEngineScreen(
                ttsController: ttsCtrl,
                themeController: themeCtrl,
                playerController: playerCtrl,
                isMobilePlatform: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const Key('localEngineSelectorCard')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('localEngineChip_vieNeuV3Turbo')), findsNothing);
        expect(find.byKey(const Key('localEngineChip_viPocketV1')), findsOneWidget);
        expect(find.byKey(const Key('localEngineChip_viPocketV2')), findsOneWidget);
        expect(find.byKey(const Key('previewVoiceSampleBtn')), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byKey(const Key('viPocketNoiseScaleSlider')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('viPocketNoiseScaleSlider')), findsOneWidget);

        // Production default hides debug Telemetry & PocHomeBody.
        expect(find.byKey(const Key('engineTelemetryCard')), findsNothing);
        expect(find.byKey(const Key('assetRootField')), findsNothing);

        // Advanced tile is collapsed by default; expanding on mobile keeps computeBackendToggle hidden.
        await tester.scrollUntilVisible(
          find.byKey(const Key('advancedSettingsTile')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const Key('advancedSettingsTile')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('computeBackendToggle')), findsNothing);
        expect(find.byKey(const Key('synthesisPolicyToggle')), findsOneWidget);

        // 7 taps on appVersionTile unlocks Developer Mode.
        await tester.scrollUntilVisible(
          find.byKey(const Key('appVersionTile')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.byKey(const Key('appVersionTile')));
        await tester.pumpAndSettle();
        for (var i = 0; i < 7; i++) {
          await tester.tap(find.byKey(const Key('appVersionTile')));
        }
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('engineTelemetryCard')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(const Key('engineTelemetryCard')), findsOneWidget);

        await expectAllA11yGuidelines(tester);
      },
    );

    testWidgets(
      'developer tools show router telemetry toggle with live status and error state',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final mockSpeech = buildMockSpeech();
        final stream = StreamController<String>.broadcast();
        addTearDown(stream.close);
        when(
          mockSpeech.subscribeRouterTelemetry(),
        ).thenAnswer((_) => stream.stream);
        when(
          mockSpeech.setRouterTelemetryEnabled(
            enabled: anyNamed('enabled'),
            includePhonemes: anyNamed('includePhonemes'),
          ),
        ).thenAnswer((_) async {});

        final sink = _FakeRouterTelemetrySink(
          const RouterTelemetrySpoolStats(
            directoryPath: '/data/onas/telemetry',
            segmentCount: 2,
            totalBytes: 3072,
          ),
        );
        final persisted = <bool>[];
        final service = RouterTelemetryService(
          speech: mockSpeech,
          sink: sink,
          onEnabledChanged: (enabled) async => persisted.add(enabled),
        );
        addTearDown(() {
          service.dispose();
        });
        await service.restore(enabled: false);

        final ttsCtrl = TtsController(mockSpeech);
        final themeCtrl = ThemeController();
        final playerCtrl = PlayerController();
        addTearDown(() {
          ttsCtrl.dispose();
          playerCtrl.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: OnasTheme.light(),
            home: Scaffold(
              body: VoicesEngineScreen(
                ttsController: ttsCtrl,
                themeController: themeCtrl,
                playerController: playerCtrl,
                routerTelemetryService: service,
                initialDeveloperMode: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('routerTelemetryCard')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('routerTelemetryCard')), findsOneWidget);
        expect(find.text('Đang tắt'), findsOneWidget);
        expect(find.byKey(const Key('routerTelemetryPath')), findsOneWidget);
        expect(find.textContaining('/data/onas/telemetry'), findsOneWidget);
        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(const Key('routerTelemetryToggle')),
              )
              .value,
          isFalse,
        );

        final toggleFinder = find.byKey(const Key('routerTelemetryToggle'));
        final switchFinder = find.descendant(
          of: toggleFinder,
          matching: find.byType(Switch),
        );
        await tester.ensureVisible(switchFinder);
        await tester.pumpAndSettle();
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();
        expect(service.enabled, isTrue);
        expect(persisted, [true]);
        expect(find.textContaining('Đang ghi'), findsOneWidget);
        expect(find.textContaining('2 tệp'), findsOneWidget);
        expect(find.textContaining('3.0 KB'), findsOneWidget);

        sink.stats = const RouterTelemetrySpoolStats(
          directoryPath: '/data/onas/telemetry',
          segmentCount: 2,
          totalBytes: 3072,
          lastError: 'disk full',
        );
        stream.add('{"v":1,"kind":"trace"}');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 10));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('routerTelemetryError')), findsOneWidget);
        expect(find.textContaining('disk full'), findsOneWidget);

        await tester.ensureVisible(switchFinder);
        await tester.pumpAndSettle();
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();
        expect(service.enabled, isFalse);
        expect(persisted, [true, false]);
        expect(find.text('Đang tắt'), findsOneWidget);

        await expectAllA11yGuidelines(tester);
      },
    );

    testWidgets(
      'router telemetry card stays accessible at 375dp and 2.0x text scale',
      (tester) async {
        tester.view.physicalSize = const Size(375, 812);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final mockSpeech = buildMockSpeech();
        when(
          mockSpeech.subscribeRouterTelemetry(),
        ).thenAnswer((_) => const Stream<String>.empty());
        when(
          mockSpeech.setRouterTelemetryEnabled(
            enabled: anyNamed('enabled'),
            includePhonemes: anyNamed('includePhonemes'),
          ),
        ).thenAnswer((_) async {});

        final service = RouterTelemetryService(
          speech: mockSpeech,
          sink: _FakeRouterTelemetrySink(
            const RouterTelemetrySpoolStats(
              directoryPath: '/storage/emulated/0/Android/data/com.onas.onas_app/files/telemetry',
              segmentCount: 1,
              totalBytes: 512,
            ),
          ),
        );
        addTearDown(() {
          service.dispose();
        });
        await service.restore(enabled: false);

        final ttsCtrl = TtsController(mockSpeech);
        final themeCtrl = ThemeController();
        final playerCtrl = PlayerController();
        addTearDown(() {
          ttsCtrl.dispose();
          playerCtrl.dispose();
        });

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
                  routerTelemetryService: service,
                  initialDeveloperMode: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('routerTelemetryCard')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('routerTelemetryCard')), findsOneWidget);
        expect(find.byKey(const Key('routerTelemetryToggle')), findsOneWidget);
        expect(find.byKey(const Key('routerTelemetryStatus')), findsOneWidget);
        expect(find.byKey(const Key('routerTelemetryPath')), findsOneWidget);
        expect(tester.takeException(), isNull);

        final semanticsHandle = tester.ensureSemantics();
        await expectAllA11yGuidelines(tester);
        semanticsHandle.dispose();
      },
    );
  });
}

class _FakeRouterTelemetrySink implements RouterTelemetrySink {
  _FakeRouterTelemetrySink(this.stats);

  RouterTelemetrySpoolStats stats;
  final List<String> lines = [];

  @override
  Future<void> appendLine(String jsonlLine) async {
    lines.add(jsonlLine);
  }

  @override
  Future<RouterTelemetrySpoolStats> readStats() async => stats;

  @override
  Future<void> flush() async {}

  @override
  Future<void> dispose() async {}
}
