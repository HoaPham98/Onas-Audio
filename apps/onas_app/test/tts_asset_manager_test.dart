import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:onas_app/controllers/player_controller.dart';
import 'package:onas_app/controllers/tts_controller.dart';
import 'package:onas_app/screens/voices_engine_screen.dart';
import 'package:onas_app/services/speech_service.dart';
import 'package:onas_app/services/tts_asset_manager.dart';
import 'package:onas_app/theme/onas_theme.dart';
import 'package:path/path.dart' as p;
import 'package:win_http/win_http.dart';

void main() {
  group('TtsAssetManager', () {
    late Directory tempRoot;
    late Directory supportDir;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('onas_asset_mgr_test_');
      supportDir = Directory(p.join(tempRoot.path, 'support'));
      await supportDir.create(recursive: true);
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('resolveAssetRoot falls back to supportDir/vieneu when dev root missing', () async {
      final speech = _FakeSpeechEngineService(
        devRoot: p.join(tempRoot.path, 'missing_dev_assets'),
      );
      final manager = TtsAssetManager(
        speech,
        supportDirProvider: () async => supportDir,
      );

      final resolved = await manager.resolveAssetRoot();
      expect(resolved, p.join(supportDir.path, 'vieneu'));
    });

    test('resolveAssetRoot preserves dev repo root when assets are ready', () async {
      final devRoot = Directory(p.join(tempRoot.path, 'dev_assets'));
      await devRoot.create(recursive: true);
      final speech = _FakeSpeechEngineService(
        devRoot: devRoot.path,
        alwaysReadyRoots: {devRoot.path},
      );
      final manager = TtsAssetManager(
        speech,
        supportDirProvider: () async => supportDir,
      );

      final resolved = await manager.resolveAssetRoot();
      expect(resolved, devRoot.path);
      expect(manager.isReady, isTrue);
    });

    test('downloads missing files, verifies SHA-256, and renames .part atomically', () async {
      final payloadA = utf8.encode('model-gguf-bytes');
      final payloadB = utf8.encode('g2p-bin-bytes');
      final entries = [
        TtsAssetDescriptor(
          id: 'model',
          label: 'Model',
          relativePath: 'models/model.gguf',
          defaultUrl: 'https://example.test/vieneu/models/model.gguf',
          expectedBytes: payloadA.length,
          sha256: sha256.convert(payloadA).toString(),
        ),
        TtsAssetDescriptor(
          id: 'g2p',
          label: 'G2P',
          relativePath: 'g2p/sea_g2p.bin',
          defaultUrl: 'https://example.test/vieneu/g2p/sea_g2p.bin',
          expectedBytes: payloadB.length,
          sha256: sha256.convert(payloadB).toString(),
        ),
      ];

      final speech = _FakeSpeechEngineService(
        devRoot: p.join(tempRoot.path, 'missing'),
        entriesToCheck: entries,
      );
      final client = MockClient.streaming((request, bodyStream) async {
        final bytes = request.url.path.endsWith('model.gguf')
            ? payloadA
            : payloadB;
        return http.StreamedResponse(Stream.value(bytes), 200);
      });

      final manager = TtsAssetManager(
        speech,
        supportDirProvider: () async => supportDir,
        clientFactory: () => client,
        entries: entries,
        baseUrl: 'https://example.test/vieneu',
      );

      final ok = await manager.downloadMissingAssets();
      expect(ok, isTrue);
      expect(manager.phase, TtsAssetDownloadPhase.ready);
      expect(manager.isReady, isTrue);
      expect(manager.progress, 1.0);
      expect(
        File(p.join(supportDir.path, 'vieneu', 'models', 'model.gguf'))
            .readAsBytesSync(),
        payloadA,
      );
      expect(
        File(p.join(supportDir.path, 'vieneu', 'models', 'model.gguf.part'))
            .existsSync(),
        isFalse,
      );
    });

    test('resumes partial .part file using HTTP Range header', () async {
      final fullBytes = utf8.encode('0123456789abcdef');
      final entries = [
        TtsAssetDescriptor(
          id: 'model',
          label: 'Model',
          relativePath: 'models/model.gguf',
          defaultUrl: 'https://example.test/vieneu/models/model.gguf',
          expectedBytes: fullBytes.length,
          sha256: sha256.convert(fullBytes).toString(),
        ),
      ];

      final partFile = File(
        p.join(supportDir.path, 'vieneu', 'models', 'model.gguf.part'),
      );
      await partFile.parent.create(recursive: true);
      await partFile.writeAsBytes(fullBytes.sublist(0, 6));

      String? capturedRange;
      final client = MockClient.streaming((request, _) async {
        capturedRange = request.headers['Range'];
        return http.StreamedResponse(
          Stream.value(fullBytes.sublist(6)),
          206,
        );
      });

      final manager = TtsAssetManager(
        _FakeSpeechEngineService(
          devRoot: p.join(tempRoot.path, 'missing'),
          entriesToCheck: entries,
        ),
        supportDirProvider: () async => supportDir,
        clientFactory: () => client,
        entries: entries,
        baseUrl: 'https://example.test/vieneu',
      );

      final ok = await manager.downloadMissingAssets();
      expect(ok, isTrue);
      expect(capturedRange, 'bytes=6-');
      expect(
        File(p.join(supportDir.path, 'vieneu', 'models', 'model.gguf'))
            .readAsBytesSync(),
        fullBytes,
      );
    });

    test('rejects SHA-256 mismatch and deletes corrupt .part file', () async {
      final actualBytes = utf8.encode('corrupted-data');
      final expectedBytes = utf8.encode('expected-data');
      final entries = [
        TtsAssetDescriptor(
          id: 'model',
          label: 'Model',
          relativePath: 'models/model.gguf',
          defaultUrl: 'https://example.test/vieneu/models/model.gguf',
          expectedBytes: expectedBytes.length,
          sha256: sha256.convert(expectedBytes).toString(),
        ),
      ];

      final client = MockClient.streaming((request, _) async {
        return http.StreamedResponse(Stream.value(actualBytes), 200);
      });

      final manager = TtsAssetManager(
        _FakeSpeechEngineService(
          devRoot: p.join(tempRoot.path, 'missing'),
          entriesToCheck: entries,
        ),
        supportDirProvider: () async => supportDir,
        clientFactory: () => client,
        entries: entries,
        baseUrl: 'https://example.test/vieneu',
      );

      final ok = await manager.downloadMissingAssets();
      expect(ok, isFalse);
      expect(manager.phase, TtsAssetDownloadPhase.error);
      expect(manager.errorMessage, contains('SHA-256 mismatch'));
      expect(
        File(p.join(supportDir.path, 'vieneu', 'models', 'model.gguf'))
            .existsSync(),
        isFalse,
      );
      expect(
        File(p.join(supportDir.path, 'vieneu', 'models', 'model.gguf.part'))
            .existsSync(),
        isFalse,
      );
    });

    test('cancelDownload stops mid-stream cleanly', () async {
      final entries = [
        const TtsAssetDescriptor(
          id: 'model',
          label: 'Model',
          relativePath: 'models/model.gguf',
          defaultUrl: 'https://example.test/vieneu/models/model.gguf',
          expectedBytes: 100,
          sha256: '',
        ),
      ];
      final streamCtrl = StreamController<List<int>>();
      final streamStarted = Completer<void>();
      final client = MockClient.streaming((request, _) async {
        if (!streamStarted.isCompleted) {
          streamStarted.complete();
        }
        return http.StreamedResponse(streamCtrl.stream, 200);
      });

      final manager = TtsAssetManager(
        _FakeSpeechEngineService(
          devRoot: p.join(tempRoot.path, 'missing'),
          entriesToCheck: entries,
        ),
        supportDirProvider: () async => supportDir,
        clientFactory: () => client,
        entries: entries,
        baseUrl: 'https://example.test/vieneu',
        verifySha256: false,
      );

      final future = manager.downloadMissingAssets();
      await streamStarted.future;
      streamCtrl.add(utf8.encode('chunk1'));
      await Future<void>.delayed(Duration.zero);
      manager.cancelDownload();
      streamCtrl.add(utf8.encode('chunk2'));
      await streamCtrl.close();

      final ok = await future;
      expect(ok, isFalse);
      expect(manager.phase, TtsAssetDownloadPhase.cancelled);
      expect(
        File(p.join(supportDir.path, 'vieneu', 'models', 'model.gguf'))
            .existsSync(),
        isFalse,
      );
    });

    test('extracts ref_codes.txt and speaker.emb.txt from voices_v3_turbo.json', () async {
      final jsonBody = jsonEncode({
        'presets': {
          'Ngọc Huyền': {
            'speaker_emb': [0.125, -0.5],
            'codes': [
              [1, 2, 3],
              [4, 5, 6],
            ],
          },
        },
      });
      const expectedRef = '1 2 3\n4 5 6\n';
      const expectedEmb = '0.12500000,-0.50000000\n';

      final entries = [
        TtsAssetDescriptor(
          id: 'ref_codes',
          label: 'ref_codes',
          relativePath: 'voices/ngoc_huyen/ref_codes.txt',
          defaultUrl: TtsAssetManifest.pr234VoicesJsonUrl,
          expectedBytes: expectedRef.length,
          sha256: sha256.convert(utf8.encode(expectedRef)).toString(),
        ),
        TtsAssetDescriptor(
          id: 'speaker_emb',
          label: 'speaker_emb',
          relativePath: 'voices/ngoc_huyen/speaker.emb.txt',
          defaultUrl: TtsAssetManifest.pr234VoicesJsonUrl,
          expectedBytes: expectedEmb.length,
          sha256: sha256.convert(utf8.encode(expectedEmb)).toString(),
        ),
      ];

      var fetches = 0;
      final client = MockClient((request) async {
        fetches++;
        return http.Response.bytes(
          utf8.encode(jsonBody),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final manager = TtsAssetManager(
        _FakeSpeechEngineService(
          devRoot: p.join(tempRoot.path, 'missing'),
          entriesToCheck: entries,
        ),
        supportDirProvider: () async => supportDir,
        clientFactory: () => client,
        entries: entries,
      );

      final ok = await manager.downloadMissingAssets();
      expect(ok, isTrue);
      expect(fetches, 1);
      expect(
        File(p.join(supportDir.path, 'vieneu', 'voices', 'ngoc_huyen', 'ref_codes.txt'))
            .readAsStringSync(),
        expectedRef,
      );
      expect(
        File(p.join(supportDir.path, 'vieneu', 'voices', 'ngoc_huyen', 'speaker.emb.txt'))
            .readAsStringSync(),
        expectedEmb,
      );
    });

    testWidgets('VoicesEngineScreen displays download card and triggers download', (
      tester,
    ) async {
      final speech = _FakeSpeechEngineService(
        devRoot: p.join(tempRoot.path, 'missing'),
        entriesToCheck: const [],
      );
      final assetManager = TtsAssetManager(
        speech,
        supportDirProvider: () async => supportDir,
      );
      final ttsController = TtsController(speech, assetManager: assetManager);
      final themeController = ThemeController();
      final playerController = PlayerController();

      await tester.pumpWidget(
        MaterialApp(
          theme: OnasTheme.light(),
          home: Scaffold(
            body: VoicesEngineScreen(
              ttsController: ttsController,
              themeController: themeController,
              playerController: playerController,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.scrollUntilVisible(
        find.byKey(const Key('assetDownloadStatusText')),
        200,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.byKey(const Key('assetDownloadStatusText')), findsOneWidget);
      expect(find.byKey(const Key('downloadAssetsButton')), findsOneWidget);
      expect(find.byKey(const Key('assetBaseUrlField')), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const Key('toggleMirrorUrlBtn')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byKey(const Key('toggleMirrorUrlBtn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('toggleMirrorUrlBtn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assetBaseUrlField')), findsOneWidget);

      playerController.dispose();
      ttsController.dispose();
      themeController.dispose();
    });

    test('sends User-Agent and retries mid-stream ClientException with Range resume', () async {
      final fullBytes = utf8.encode('abcdefghij0123456789');
      final entries = [
        TtsAssetDescriptor(
          id: 'g2p',
          label: 'SEA-G2P',
          relativePath: 'g2p/sea_g2p.bin',
          defaultUrl: TtsAssetManifest.g2pDictUrl,
          expectedBytes: fullBytes.length,
          sha256: sha256.convert(fullBytes).toString(),
        ),
      ];

      var attempt = 0;
      final seenUserAgents = <String?>[];
      final seenRanges = <String?>[];

      final client = MockClient.streaming((request, _) async {
        attempt++;
        seenUserAgents.add(request.headers['User-Agent']);
        seenRanges.add(request.headers['Range']);
        if (attempt == 1) {
          final controller = StreamController<List<int>>();
          controller.add(fullBytes.sublist(0, 7));
          controller.addError(http.ClientException('Connection reset'));
          unawaited(controller.close());
          return http.StreamedResponse(controller.stream, 200);
        }
        return http.StreamedResponse(Stream.value(fullBytes.sublist(7)), 206);
      });

      final manager = TtsAssetManager(
        _FakeSpeechEngineService(
          devRoot: p.join(tempRoot.path, 'missing'),
          entriesToCheck: entries,
        ),
        supportDirProvider: () async => supportDir,
        clientFactory: () => client,
        entries: entries,
        retryBaseDelay: Duration.zero,
      );

      final ok = await manager.downloadMissingAssets();
      expect(ok, isTrue);
      expect(attempt, 2);
      expect(seenUserAgents, [
        TtsAssetManager.userAgent,
        TtsAssetManager.userAgent,
      ]);
      expect(seenRanges, [null, 'bytes=7-']);
      expect(
        File(p.join(supportDir.path, 'vieneu', 'g2p', 'sea_g2p.bin'))
            .readAsBytesSync(),
        fullBytes,
      );
    });

    test('retries transient FileSystemException during atomic rename and throttles chunk progress', () async {
      final fullBytes = utf8.encode('chunk-1-chunk-2-chunk-3');
      final entries = [
        TtsAssetDescriptor(
          id: 'g2p',
          label: 'SEA-G2P',
          relativePath: 'g2p/sea_g2p.bin',
          defaultUrl: TtsAssetManifest.g2pDictUrl,
          expectedBytes: fullBytes.length,
          sha256: sha256.convert(fullBytes).toString(),
        ),
      ];

      final client = MockClient.streaming((request, _) async {
        return http.StreamedResponse(
          Stream<List<int>>.fromIterable([
            fullBytes.sublist(0, 7),
            fullBytes.sublist(7, 15),
            fullBytes.sublist(15),
          ]),
          200,
        );
      });

      var renameCalls = 0;
      var notifications = 0;
      final manager = TtsAssetManager(
        _FakeSpeechEngineService(
          devRoot: p.join(tempRoot.path, 'missing'),
          entriesToCheck: entries,
        ),
        supportDirProvider: () async => supportDir,
        clientFactory: () => client,
        entries: entries,
        renameRetryDelay: Duration.zero,
        progressNotifyInterval: const Duration(hours: 1),
        renameFileOverride: (partFile, targetPath) async {
          renameCalls++;
          if (renameCalls < 3) {
            throw FileSystemException('Sharing violation', targetPath);
          }
          await partFile.rename(targetPath);
        },
      );
      manager.addListener(() => notifications++);

      final ok = await manager.downloadMissingAssets();
      expect(ok, isTrue);
      expect(renameCalls, 3);
      expect(manager.progress, 1.0);
      expect(notifications, lessThan(12));
    });

    test('createDefaultHttpClient selects WinHttpClient on Windows and http.Client otherwise', () {
      final nonWin = TtsAssetManager.createDefaultHttpClient(
        isWindowsOverride: false,
      );
      expect(nonWin, isNot(isA<WinHttpClient>()));
      nonWin.close();

      if (Platform.isWindows) {
        final win = TtsAssetManager.createDefaultHttpClient(
          isWindowsOverride: true,
        );
        expect(win, isA<WinHttpClient>());
        win.close();
      }
    });

    test('deleteDownloadedAssets removes only desktop ViPocket v1 model and keeps shared assets', () async {
      final root = Directory(p.join(tempRoot.path, 'delete_v1_desktop'));
      final files = <String>[
        'models/vipocket_tts_v1_fp32.onnx',
        'models/vipocket_tts_v2_fp32.onnx',
        'g2p/sea_g2p.bin',
        'voices/ngoc_huyen/ref_codes.txt',
      ];
      for (final rel in files) {
        final file = File(p.joinAll([root.path, ...rel.split('/')]));
        await file.parent.create(recursive: true);
        await file.writeAsBytes([1, 2, 3]);
      }

      final manager = TtsAssetManager(
        _FakeSpeechEngineService(devRoot: p.join(tempRoot.path, 'missing')),
        supportDirProvider: () async => supportDir,
      );

      await manager.deleteDownloadedAssets(
        engine: LocalTtsEngineKind.viPocketV1,
        targetRoot: root.path,
        isMobile: false,
      );

      expect(
        File(
          p.join(root.path, 'models', 'vipocket_tts_v1_fp32.onnx'),
        ).existsSync(),
        isFalse,
      );
      expect(
        File(
          p.join(root.path, 'models', 'vipocket_tts_v2_fp32.onnx'),
        ).existsSync(),
        isTrue,
      );
      expect(File(p.join(root.path, 'g2p', 'sea_g2p.bin')).existsSync(), isTrue);
      expect(
        File(
          p.join(root.path, 'voices', 'ngoc_huyen', 'ref_codes.txt'),
        ).existsSync(),
        isTrue,
      );
    });

    test('deleteDownloadedAssets removes only platform ViPocket v2 model and keeps v1/g2p/voices', () async {
      for (final isMobile in [false, true]) {
        final root = Directory(
          p.join(
            tempRoot.path,
            isMobile ? 'delete_v2_mobile' : 'delete_v2_desktop',
          ),
        );
        final files = <String>[
          'models/vipocket_tts_v1_fp16.onnx',
          'models/vipocket_tts_v1_fp32.onnx',
          'models/vipocket_tts_v2_fp16.onnx',
          'models/vipocket_tts_v2_fp32.onnx',
          'g2p/sea_g2p.bin',
          'voices/ngoc_huyen/ref_codes.txt',
        ];
        for (final rel in files) {
          final file = File(p.joinAll([root.path, ...rel.split('/')]));
          await file.parent.create(recursive: true);
          await file.writeAsBytes([1, 2, 3]);
        }

        final manager = TtsAssetManager(
          _FakeSpeechEngineService(devRoot: p.join(tempRoot.path, 'missing')),
          supportDirProvider: () async => supportDir,
        );

        await manager.deleteDownloadedAssets(
          engine: LocalTtsEngineKind.viPocketV2,
          targetRoot: root.path,
          isMobile: isMobile,
        );

        final deleted = isMobile
            ? 'vipocket_tts_v2_fp16.onnx'
            : 'vipocket_tts_v2_fp32.onnx';
        for (final rel in files) {
          final file = File(p.joinAll([root.path, ...rel.split('/')]));
          expect(
            file.existsSync(),
            rel.endsWith(deleted) ? isFalse : isTrue,
            reason: '$rel with deleted=$deleted (isMobile=$isMobile)',
          );
        }
      }
    });

    test('downloadMissingAssets verifies ViPocketV2 with ngoc_huyen voiceId', () async {
      final root = Directory(p.join(tempRoot.path, 'download_v2'));
      await root.create(recursive: true);
      final payload = utf8.encode('v2-model');
      final entries = [
        TtsAssetDescriptor(
          id: 'vipocket_v2_model',
          label: 'ViPocket-TTS v2 FP32 ONNX',
          relativePath: 'models/vipocket_tts_v2_fp32.onnx',
          defaultUrl: 'https://example.test/models/vipocket_tts_v2_fp32.onnx',
          expectedBytes: payload.length,
          sha256: sha256.convert(payload).toString(),
        ),
      ];
      final client = MockClient.streaming((request, _) async {
        return http.StreamedResponse(Stream.value(payload), 200);
      });
      final speech = _FakeSpeechEngineService(
        devRoot: p.join(tempRoot.path, 'missing'),
        entriesToCheck: entries,
      );
      final manager = TtsAssetManager(
        speech,
        supportDirProvider: () async => supportDir,
        clientFactory: () => client,
        entries: entries,
        baseUrl: 'https://example.test',
      );

      final ok = await manager.downloadMissingAssets(
        engine: LocalTtsEngineKind.viPocketV2,
        targetRoot: root.path,
      );
      expect(ok, isTrue);
      expect(
        speech.engineChecks,
        contains(
          (engine: LocalTtsEngineKind.viPocketV2, voiceId: 'ngoc_huyen'),
        ),
      );
      expect(speech.engineChecks.last.voiceId, 'ngoc_huyen');
    });
  });
}

class _FakeSpeechEngineService extends Fake implements SpeechEngineService {
  _FakeSpeechEngineService({
    required this.devRoot,
    this.alwaysReadyRoots = const {},
    this.entriesToCheck = const [],
  });

  final String devRoot;
  final Set<String> alwaysReadyRoots;
  final List<TtsAssetDescriptor> entriesToCheck;
  final List<({LocalTtsEngineKind engine, String voiceId})> engineChecks = [];

  @override
  Future<String> defaultAssetRoot() async => devRoot;

  @override
  Future<void> setViPocketScales(ViPocketScales scales) async {}

  @override
  Stream<EngineStatus> subscribeStatus() => const Stream.empty();

  @override
  Stream<StreamingMetricsEvent> subscribeMetrics() => const Stream.empty();

  @override
  Future<EngineStatus> getStatus() async => const EngineStatus(
    phase: EnginePhase.uninitialized,
    threads: 4,
    buildVersion: 'test',
    activeEngine: LocalTtsEngineKind.vieNeuV3Turbo,
    activeVoice: 'ngoc_huyen',
    sampleRate: 48000,
  );

  @override
  Future<AssetStatus> checkAssetsForEngine({
    required String assetRoot,
    required LocalTtsEngineKind engine,
    required String voiceId,
  }) {
    engineChecks.add((engine: engine, voiceId: voiceId));
    return checkAssets(assetRoot);
  }

  @override
  Future<AssetStatus> checkAssets(String assetRoot) async {
    if (alwaysReadyRoots.contains(assetRoot)) {
      return AssetStatus(root: assetRoot, allReady: true, items: const []);
    }
    final items = entriesToCheck.map((e) {
      final f = File(p.joinAll([assetRoot, ...e.relativePath.split('/')]));
      final ok = f.existsSync() && f.lengthSync() > 0;
      return AssetFileStatus(
        id: e.id,
        label: e.label,
        path: f.path,
        ok: ok,
        detail: ok ? 'ok' : 'missing',
      );
    }).toList();
    return AssetStatus(
      root: assetRoot,
      allReady: items.isNotEmpty && items.every((f) => f.ok),
      items: items,
    );
  }
}
