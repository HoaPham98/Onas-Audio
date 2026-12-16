import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:mockito/mockito.dart';
import 'package:onas_app/controllers/player_controller.dart';
import 'package:onas_app/controllers/tts_controller.dart';
import 'package:onas_app/screens/voices_engine_screen.dart';
import 'package:onas_app/services/engine_telemetry_tracker.dart';
import 'package:onas_app/services/speech_service.dart';
import 'package:onas_app/services/tts_asset_manager.dart';
import 'package:onas_app/theme/onas_theme.dart';

import 'tts_controller_test.mocks.dart';

void main() {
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
        expect(find.byKey(const Key('viPocketNoiseScaleSlider')), findsOneWidget);
        expect(find.byKey(const Key('viPocketLengthScaleSlider')), findsOneWidget);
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

        await ttsCtrl.setViPocketScales(lengthScale: 1.25);
        await tester.pumpAndSettle();
        expect(ttsCtrl.viPocketScales.lengthScale, closeTo(1.25, 1e-6));

        await tester.scrollUntilVisible(
          find.byKey(const Key('resetViPocketScalesButton')),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('resetViPocketScalesButton')));
        await tester.pumpAndSettle();
        expect(ttsCtrl.viPocketScales.lengthScale, closeTo(1.0, 1e-6));
      },
    );
  });
}
