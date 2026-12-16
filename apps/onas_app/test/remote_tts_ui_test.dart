import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mockito/mockito.dart';
import 'package:onas_app/controllers/player_controller.dart';
import 'package:onas_app/controllers/tts_controller.dart';
import 'package:onas_app/models/audiobook_models.dart';
import 'package:onas_app/screens/voices_engine_screen.dart';
import 'package:onas_app/services/openai_remote_tts_client.dart';
import 'package:onas_app/services/speech_service.dart';
import 'package:onas_app/theme/onas_theme.dart';
import 'package:onas_app/widgets/player_sheets.dart';

import 'tts_controller_test.mocks.dart';

MockSpeechEngineService _stubSpeechService() {
  final mock = MockSpeechEngineService();
  when(mock.subscribeStatus()).thenAnswer((_) => const Stream.empty());
  when(mock.subscribeMetrics()).thenAnswer((_) => const Stream.empty());
  when(mock.defaultAssetRoot()).thenAnswer((_) async => '/tmp/onas-assets');
  when(mock.checkAssets(any)).thenAnswer(
    (_) async => const AssetStatus(
      root: '/tmp/onas-assets',
      allReady: false,
      items: <AssetFileStatus>[],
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
  return mock;
}

void main() {
  group('Remote OpenAI TTS UI (mobile & desktop)', () {
    testWidgets(
      'mobile 390x844 switches provider, toggles API key visibility, fetches models/voices, and shows 401 error',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        var returnUnauthorized = false;
        final remoteClient = OpenAiRemoteTtsClient(
          clientFactory: () => MockClient((req) async {
            if (returnUnauthorized) {
              return http.Response(
                jsonEncode({'detail': 'Invalid key'}),
                401,
              );
            }
            if (req.url.path == '/v1/models') {
              return http.Response(
                jsonEncode({
                  'data': [
                    {'id': 'vieneu-v3-turbo'},
                    {'id': 'tts-1'},
                  ],
                }),
                200,
              );
            }
            if (req.url.path == '/v1/audio/voices') {
              return http.Response.bytes(
                utf8.encode(
                  jsonEncode({
                    'default': 'ngoc_huyen',
                    'voices': [
                      {
                        'id': 'ngoc_huyen',
                        'name': 'Ngọc Huyền',
                        'label': 'Ngọc Huyền — Nữ · Bắc',
                      },
                      {
                        'id': 'minh_quan_pro',
                        'name': 'Minh Quân Pro',
                        'label': 'Minh Quân Pro — Nam · Bắc',
                      },
                    ],
                  }),
                ),
                200,
                headers: const {'content-type': 'application/json'},
              );
            }
            return http.Response('Not found', 404);
          }),
        );

        final tts = TtsController(
          _stubSpeechService(),
          remoteClient: remoteClient,
        );
        addTearDown(tts.dispose);
        final player = PlayerController(initialBook: buildSampleLibrary().first);
        addTearDown(player.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: OnasTheme.light(),
            home: Scaffold(
              body: VoicesEngineScreen(
                ttsController: tts,
                themeController: ThemeController(),
                playerController: player,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Initially Local mode: offline telemetry + download card visible, remote hidden.
        expect(find.byKey(const Key('engineTelemetryCard')), findsOneWidget);
        expect(find.byKey(const Key('remoteOpenAiConfigCard')), findsNothing);

        // Switch to Online (OpenAI API).
        await tester.tap(find.text('Online (OpenAI API)'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('remoteOpenAiConfigCard')), findsOneWidget);
        expect(find.byKey(const Key('engineTelemetryCard')), findsNothing);
        expect(find.byKey(const Key('downloadAssetsButton')), findsNothing);

        // Enter Base URL and API Key (obscured by default, toggleable).
        await tester.enterText(
          find.byKey(const Key('remoteBaseUrlField')),
          'https://api.example.com',
        );
        await tester.enterText(
          find.byKey(const Key('remoteApiKeyField')),
          'test-api-key',
        );
        await tester.pump();

        final apiKeyFieldBefore = tester.widget<TextField>(
          find.byKey(const Key('remoteApiKeyField')),
        );
        expect(apiKeyFieldBefore.obscureText, isTrue);

        await tester.tap(find.byKey(const Key('toggleApiKeyVisibilityBtn')));
        await tester.pump();
        final apiKeyFieldAfter = tester.widget<TextField>(
          find.byKey(const Key('remoteApiKeyField')),
        );
        expect(apiKeyFieldAfter.obscureText, isFalse);

        // Fetch catalog -> populates models and Vietnamese voice labels.
        await tester.ensureVisible(find.byKey(const Key('fetchRemoteCatalogBtn')));
        await tester.tap(find.byKey(const Key('fetchRemoteCatalogBtn')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('remoteModelDropdown')), findsOneWidget);
        expect(find.byKey(const Key('remoteVoiceDropdown')), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('remoteCatalogStatusText')))
              .data,
          contains('2 model và 2 giọng đọc'),
        );
        expect(tts.remoteConfig.model, 'vieneu-v3-turbo');
        expect(tts.remoteConfig.voice, 'ngoc_huyen');

        // Simulate 401 auth error on next discovery.
        returnUnauthorized = true;
        await tester.tap(find.byKey(const Key('fetchRemoteCatalogBtn')));
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<Text>(find.byKey(const Key('remoteCatalogStatusText')))
              .data,
          contains('401'),
        );

        final semanticsHandle = tester.ensureSemantics();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        semanticsHandle.dispose();
      },
    );

    testWidgets(
      'desktop 1280x800 FullPlayerView voice sheet switches dynamic remote voices and local presets',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        var mode = TtsProviderMode.remoteOpenAi;
        var remoteConfig = const RemoteTtsConfig(
          baseUrl: 'https://api.example.com',
          model: 'vieneu-v3-turbo',
          voice: 'ngoc_huyen',
          cachedVoices: [
            RemoteVoiceOption(
              id: 'ngoc_huyen',
              name: 'Ngọc Huyền',
              label: 'Ngọc Huyền — Nữ · Bắc',
            ),
            RemoteVoiceOption(
              id: 'minh_quan_pro',
              name: 'Minh Quân Pro',
              label: 'Minh Quân Pro — Nam · Bắc',
            ),
          ],
        );

        final player = PlayerController(
          initialBook: buildSampleLibrary().first,
          providerModeProvider: () => mode,
          remoteConfigProvider: () => remoteConfig,
          onRemoteVoiceChanged: (voiceId) async {
            remoteConfig = remoteConfig.copyWith(voice: voiceId);
          },
        );
        addTearDown(player.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: OnasTheme.light(),
            home: FullPlayerView(controller: player),
          ),
        );
        await tester.pumpAndSettle();

        // Open voice picker sheet in Remote mode.
        await tester.tap(find.byKey(const Key('playerVoiceButton')));
        await tester.pumpAndSettle();

        expect(find.text('Giọng đọc (Online API)'), findsOneWidget);
        expect(find.text('Ngọc Huyền — Nữ · Bắc'), findsOneWidget);
        expect(find.text('Minh Quân Pro — Nam · Bắc'), findsOneWidget);

        await tester.tap(find.text('Minh Quân Pro'));
        await tester.pumpAndSettle();

        expect(remoteConfig.voice, 'minh_quan_pro');

        // Switch to Local mode and verify sheet renders offline presets.
        mode = TtsProviderMode.local;
        await tester.tap(find.byKey(const Key('playerVoiceButton')));
        await tester.pumpAndSettle();

        expect(find.text('Giọng đọc (Offline)'), findsOneWidget);
        expect(find.text(kOnasVoicePresets.first), findsOneWidget);
      },
    );
  });
}
