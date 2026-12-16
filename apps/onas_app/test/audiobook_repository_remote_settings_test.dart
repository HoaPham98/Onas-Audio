import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/data/audiobook_repository.dart';
import 'package:onas_app/data/onas_database.dart';
import 'package:onas_app/services/openai_remote_tts_client.dart';
import 'package:onas_app/src/rust/engine.dart';

void main() {
  late OnasDatabase db;
  late AudiobookRepository repo;

  setUp(() {
    db = OnasDatabase.inMemory();
    repo = AudiobookRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  group('AudiobookRepository remote TTS settings', () {
    test('defaults to local provider mode and 24000 Hz sample rate', () async {
      final settings = await repo.loadAppSettings();
      expect(settings.ttsProviderMode, TtsProviderMode.local);
      expect(settings.remoteBaseUrl, isEmpty);
      expect(settings.remoteApiKey, isEmpty);
      expect(settings.remoteModel, isEmpty);
      expect(settings.remoteVoice, isEmpty);
      expect(settings.remoteSampleRate, 24000);
      expect(settings.remoteCachedModels, isEmpty);
      expect(settings.remoteCachedVoices, isEmpty);
    });

    test('persists and restores full remote OpenAI config and caches', () async {
      const voices = <RemoteVoiceOption>[
        RemoteVoiceOption(
          id: 'ngoc_huyen',
          name: 'Ngọc Huyền',
          label: 'Ngọc Huyền — Nữ · Bắc',
        ),
        RemoteVoiceOption(id: 'minh_quan_pro', name: 'Minh Quân Pro'),
      ];

      await repo.saveTtsProviderMode(TtsProviderMode.remoteOpenAi);
      await repo.saveRemoteTtsConfig(
        const RemoteTtsConfig(
          baseUrl: 'https://api.example.com/v1/',
          apiKey: 'test-api-key',
          model: 'vieneu-v3-turbo',
          voice: 'ngoc_huyen',
          sampleRate: 48000,
          cachedModels: <String>['vieneu-v3-turbo', 'tts-1'],
          cachedVoices: voices,
        ),
      );

      final loaded = await repo.loadAppSettings();
      expect(loaded.ttsProviderMode, TtsProviderMode.remoteOpenAi);
      expect(loaded.remoteBaseUrl, 'https://api.example.com/v1/');
      expect(loaded.remoteApiKey, 'test-api-key');
      expect(loaded.remoteModel, 'vieneu-v3-turbo');
      expect(loaded.remoteVoice, 'ngoc_huyen');
      expect(loaded.remoteSampleRate, 48000);
      expect(loaded.remoteCachedModels, ['vieneu-v3-turbo', 'tts-1']);
      expect(loaded.remoteCachedVoices, voices);

      final cfg = loaded.toRemoteTtsConfig();
      expect(cfg.isConfigured, isTrue);
      expect(
        cfg.namespacedVoiceId,
        RemoteTtsConfig.namespaceVoiceId(
          baseUrl: 'https://api.example.com',
          model: 'vieneu-v3-turbo',
          voice: 'ngoc_huyen',
        ),
      );
    });

    test('falls back safely when cached JSON or sample rate is malformed', () async {
      await db.into(db.appSettings).insertOnConflictUpdate(
        AppSettingsCompanion.insert(
          key: 'remoteCachedModelsJson',
          value: '{not valid json',
        ),
      );
      await db.into(db.appSettings).insertOnConflictUpdate(
        AppSettingsCompanion.insert(
          key: 'remoteCachedVoicesJson',
          value: '["valid_id", {"id": ""}, 123]',
        ),
      );
      await db.into(db.appSettings).insertOnConflictUpdate(
        AppSettingsCompanion.insert(
          key: 'remoteSampleRate',
          value: 'invalid',
        ),
      );

      final loaded = await repo.loadAppSettings();
      expect(loaded.remoteCachedModels, isEmpty);
      expect(loaded.remoteCachedVoices, const [
        RemoteVoiceOption(id: 'valid_id', name: 'valid_id'),
      ]);
      expect(loaded.remoteSampleRate, 24000);
    });

    test('persists and restores localTtsEngine and ViPocket scales', () async {
      final initial = await repo.loadAppSettings();
      expect(initial.localTtsEngine, LocalTtsEngineKind.vieNeuV3Turbo);
      expect(initial.localTtsVoice, 'ngoc_huyen');
      expect(initial.viPocketNoiseScale, closeTo(0.667, 1e-6));
      expect(initial.viPocketLengthScale, closeTo(1.0, 1e-6));
      expect(initial.viPocketNoiseScaleW, closeTo(0.45, 1e-6));

      await repo.saveLocalTtsEngine(LocalTtsEngineKind.viPocketV1);
      await repo.saveViPocketScales(
        noiseScale: 0.55,
        lengthScale: 1.15,
        noiseScaleW: 0.40,
      );

      final loaded = await repo.loadAppSettings();
      expect(loaded.localTtsEngine, LocalTtsEngineKind.viPocketV1);
      expect(loaded.localTtsVoice, 'vipocket_v1');
      expect(loaded.viPocketNoiseScale, closeTo(0.55, 1e-3));
      expect(loaded.viPocketLengthScale, closeTo(1.15, 1e-3));
      expect(loaded.viPocketNoiseScaleW, closeTo(0.40, 1e-3));
    });
  });
}
