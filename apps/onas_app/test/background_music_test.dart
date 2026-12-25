import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/controllers/background_music_controller.dart';
import 'package:onas_app/controllers/player_controller.dart';
import 'package:onas_app/data/audiobook_repository.dart';
import 'package:onas_app/data/onas_database.dart';
import 'package:onas_app/models/bgm_track.dart';
import 'package:onas_app/services/background_music_service.dart';
import 'package:onas_app/services/bgm_library_store.dart';
import 'package:onas_app/theme/onas_theme.dart';
import 'package:onas_app/widgets/player_sheets.dart';
import 'package:path/path.dart' as p;

import 'support/sample_library.dart';

class _FakeBgmService implements BackgroundMusicService {
  final List<String> calls = <String>[];
  String? _loadedTrackId;
  bool _isPlaying = false;
  double? lastVolume;
  bool disposed = false;
  bool failNextPlay = false;

  @override
  String? get loadedTrackId => _loadedTrackId;

  @override
  bool get isPlaying => _isPlaying;

  @override
  Future<void> playOrResume({
    required BgmTrack track,
    required double volume,
    Duration fadeDuration = kBgmFadeInDuration,
  }) async {
    if (failNextPlay) {
      failNextPlay = false;
      throw StateError('file load failed');
    }
    calls.add('play:${track.id}@${volume.toStringAsFixed(2)}');
    _loadedTrackId = track.id;
    lastVolume = volume;
    _isPlaying = true;
  }

  @override
  Future<void> fadeOutAndPause({
    Duration fadeDuration = kBgmFadeOutDuration,
  }) async {
    calls.add('fadeOutAndPause');
    _isPlaying = false;
  }

  @override
  Future<void> stopAndUnload() async {
    calls.add('stopAndUnload');
    _loadedTrackId = null;
    _isPlaying = false;
  }

  @override
  Future<void> setVolume(double volume) async {
    lastVolume = volume;
    calls.add('setVolume:${volume.toStringAsFixed(2)}');
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    calls.add('dispose');
    _isPlaying = false;
    _loadedTrackId = null;
  }
}

class _FakeBgmStore implements BgmLibraryStore {
  String? nextPickedPath;
  final List<String> deletedPaths = <String>[];
  int _seq = 0;

  @override
  Future<String?> pickAudioFilePath() async => nextPickedPath;

  @override
  Future<BgmTrack> importFromPath(
    String sourcePath, {
    String? titleOverride,
  }) async {
    if (!isSupportedBgmPath(sourcePath)) {
      throw ArgumentError.value(sourcePath, 'sourcePath', 'unsupported');
    }
    final id = 'imp_${_seq++}';
    final ext = p.extension(sourcePath).toLowerCase();
    return BgmTrack(
      id: id,
      title: titleOverride ?? p.basenameWithoutExtension(sourcePath),
      filePath: '/app/bgm/$id$ext',
      subtitle: ext == '.ogg' ? 'OGG' : 'MP3',
    );
  }

  @override
  Future<void> deleteFile(String filePath) async {
    deletedPaths.add(filePath);
  }
}

void main() {
  const sampleTracks = <BgmTrack>[
    BgmTrack(
      id: 'rain',
      title: 'Mưa đêm',
      filePath: '/app/bgm/rain.ogg',
      subtitle: 'OGG',
    ),
    BgmTrack(
      id: 'piano',
      title: 'Piano nhẹ',
      filePath: '/app/bgm/piano.mp3',
      subtitle: 'MP3',
    ),
  ];

  group('BgmTrack format validation & JSON serialization', () {
    test('accepts .ogg and .mp3 case-insensitively and rejects others', () {
      expect(isSupportedBgmPath('/music/rain.ogg'), isTrue);
      expect(isSupportedBgmPath('/music/PIANO.MP3'), isTrue);
      expect(isSupportedBgmPath('/music/track.wav'), isFalse);
      expect(isSupportedBgmPath('/music/track.m4a'), isFalse);
    });

    test('round-trips valid track list and drops malformed entries', () {
      final encoded = encodeBgmLibrary(sampleTracks);
      final decoded = decodeBgmLibrary(encoded);
      expect(decoded, hasLength(2));
      expect(decoded.first.id, 'rain');
      expect(decoded.first.filePath, '/app/bgm/rain.ogg');
      expect(decoded.last.title, 'Piano nhẹ');

      expect(decodeBgmLibrary('not-json'), isEmpty);
      expect(
        decodeBgmLibrary('[{"id":"x","title":"Bad","filePath":"/a.wav"}]'),
        isEmpty,
      );
    });

    test('handles empty library safely', () {
      expect(findBgmTrackById('rain', tracks: const []), isNull);
      final player = PlayerController(initialBook: buildSampleLibrary().first);
      final fake = _FakeBgmService();
      final bgm = BackgroundMusicController(
        playerController: player,
        service: fake,
        store: _FakeBgmStore(),
        initialTracks: const [],
        initialEnabled: true,
        initialTrackId: 'missing',
      );
      expect(bgm.hasTracks, isFalse);
      expect(bgm.enabled, isFalse);
      expect(bgm.selectedTrack, isNull);
      bgm.dispose();
      player.dispose();
    });
  });

  group('LocalBgmLibraryStore', () {
    test('copies .ogg/.mp3 into app_support_dir/bgm and deletes cleanly', () async {
      final tmp = await Directory.systemTemp.createTemp('onas_bgm_test_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });
      final sourceOgg = File(p.join(tmp.path, 'night_rain.ogg'));
      await sourceOgg.writeAsBytes(const <int>[1, 2, 3, 4]);
      final sourceWav = File(p.join(tmp.path, 'bad.wav'));
      await sourceWav.writeAsBytes(const <int>[5, 6]);

      final store = LocalBgmLibraryStore(
        storageDirProvider: () async => tmp,
      );

      final imported = await store.importFromPath(sourceOgg.path);
      expect(imported.title, 'night_rain');
      expect(imported.subtitle, 'OGG');
      expect(imported.filePath.endsWith('.ogg'), isTrue);
      expect(await File(imported.filePath).exists(), isTrue);

      await expectLater(
        () => store.importFromPath(sourceWav.path),
        throwsArgumentError,
      );

      await store.deleteFile(imported.filePath);
      expect(await File(imported.filePath).exists(), isFalse);
    });
  });

  group('BackgroundMusicController', () {
    test('imports, rejects unsupported/cancel, deletes active track, and persists', () async {
      final db = OnasDatabase.inMemory();
      final repo = AudiobookRepository(db);
      final player = PlayerController(initialBook: buildSampleLibrary().first);
      final fake = _FakeBgmService();
      final store = _FakeBgmStore();
      final bgm = BackgroundMusicController(
        playerController: player,
        service: fake,
        store: store,
        repository: repo,
        initialVolume: 0.2,
      );

      // Cancelled picker does nothing.
      store.nextPickedPath = null;
      expect(await bgm.importTrackFromPicker(), isNull);
      expect(bgm.tracks, isEmpty);
      expect(bgm.lastError, isNull);

      // Unsupported file surfaces an error and leaves library unchanged.
      store.nextPickedPath = '/downloads/bad.wav';
      expect(await bgm.importTrackFromPicker(), isNull);
      expect(bgm.tracks, isEmpty);
      expect(bgm.lastError, isNotNull);

      // Import valid OGG track.
      store.nextPickedPath = '/downloads/rain_loop.ogg';
      final oggTrack = await bgm.importTrackFromPicker();
      expect(oggTrack, isNotNull);
      expect(bgm.tracks, hasLength(1));
      expect(bgm.lastError, isNull);

      // Select imported track and play narration.
      await bgm.selectTrack(oggTrack!.id);
      player.togglePlayPause();
      await Future<void>.delayed(Duration.zero);
      expect(fake.isPlaying, isTrue);

      // Adjust volume.
      bgm.setVolume(0.35);
      await Future<void>.delayed(Duration.zero);
      expect(bgm.volume, closeTo(0.35, 1e-6));
      expect(fake.lastVolume, closeTo(0.35, 1e-6));

      // Persisted state includes library + volume + selection.
      final loaded = await repo.loadAppSettings();
      expect(loaded.bgmLibrary, hasLength(1));
      expect(loaded.bgmEnabled, isTrue);
      expect(loaded.bgmTrackId, oggTrack.id);
      expect(loaded.bgmVolume, closeTo(0.35, 1e-6));

      // Deleting active track stops/unloads, disables BGM, deletes file, persists.
      await bgm.deleteTrack(oggTrack.id);
      expect(bgm.tracks, isEmpty);
      expect(bgm.enabled, isFalse);
      expect(fake.isPlaying, isFalse);
      expect(fake.calls, contains('stopAndUnload'));
      expect(store.deletedPaths, [oggTrack.filePath]);

      final afterDelete = await repo.loadAppSettings();
      expect(afterDelete.bgmLibrary, isEmpty);
      expect(afterDelete.bgmEnabled, isFalse);

      bgm.dispose();
      player.dispose();
      await db.close();
    });

    test('surfaces error without crashing when file load fails', () async {
      final player = PlayerController(initialBook: buildSampleLibrary().first);
      final fake = _FakeBgmService()..failNextPlay = true;
      final bgm = BackgroundMusicController(
        playerController: player,
        service: fake,
        store: _FakeBgmStore(),
        initialTracks: sampleTracks,
      );

      player.togglePlayPause();
      await bgm.selectTrack('rain');

      expect(bgm.lastError, isNotNull);
      expect(player.isPlaying, isTrue);

      bgm.dispose();
      player.dispose();
    });
  });

  group('BGM UI controls', () {
    testWidgets('EreaderAudioDock imports, selects, adjusts volume, and deletes active track', (
      tester,
    ) async {
      final player = PlayerController(initialBook: buildSampleLibrary().first);
      final fake = _FakeBgmService();
      final store = _FakeBgmStore()..nextPickedPath = '/music/calm.mp3';
      final bgm = BackgroundMusicController(
        playerController: player,
        service: fake,
        store: store,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: OnasTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 420,
                child: EreaderAudioDock(
                  controller: player,
                  backgroundMusicController: bgm,
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('ereaderDockBgmBtn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('bgmEmptyState')), findsOneWidget);
      await tester.tap(find.byKey(const Key('bgmImportBtn')));
      await tester.pumpAndSettle();

      expect(bgm.tracks, hasLength(1));
      final imported = bgm.tracks.first;
      expect(find.byKey(Key('bgmOption_${imported.id}')), findsOneWidget);

      await tester.tap(find.byKey(Key('bgmOption_${imported.id}')));
      await tester.pumpAndSettle();
      expect(bgm.enabled, isTrue);

      await tester.drag(
        find.byKey(const Key('bgmVolumeSlider')),
        const Offset(100, 0),
      );
      await tester.pumpAndSettle();
      expect(bgm.volume, greaterThan(0.2));

      await tester.tap(find.byKey(Key('bgmDelete_${imported.id}')));
      await tester.pumpAndSettle();
      expect(bgm.tracks, isEmpty);
      expect(bgm.enabled, isFalse);

      bgm.dispose();
      player.dispose();
    });

    testWidgets('EreaderCompactAudioFooter fits 360dp with empty BGM library and no overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final player = PlayerController(initialBook: buildSampleLibrary().first);
      final fake = _FakeBgmService();
      final bgm = BackgroundMusicController(
        playerController: player,
        service: fake,
        store: _FakeBgmStore(),
        initialTracks: const [],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: OnasTheme.light(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 360,
                child: EreaderCompactAudioFooter(
                  controller: player,
                  backgroundMusicController: bgm,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final btn = find.byKey(const Key('ereaderFooterBgmBtn'));
      expect(btn, findsOneWidget);
      final size = tester.getSize(btn);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));

      await tester.tap(btn);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('bgmEmptyState')), findsOneWidget);
      expect(find.byKey(const Key('bgmImportBtn')), findsOneWidget);

      bgm.dispose();
      player.dispose();
    });
  });
}
