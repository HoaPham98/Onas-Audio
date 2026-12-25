import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';

import 'controllers/background_music_controller.dart';
import 'controllers/library_controller.dart';
import 'controllers/player_controller.dart';
import 'controllers/prerender_queue_controller.dart';
import 'controllers/tts_controller.dart';
import 'data/audio_cache_manager.dart';
import 'data/audiobook_repository.dart';
import 'data/onas_database.dart';
import 'models/audiobook_models.dart';
import 'screens/onas_shell_screen.dart';
import 'services/audio_session_guard.dart';
import 'services/desktop_media_controls_bridge.dart';
import 'services/device_compute_specs.dart';
import 'services/engine_telemetry_tracker.dart';
import 'services/onas_audio_handler.dart';
import 'services/router_telemetry_service.dart';
import 'services/router_telemetry_sink.dart';
import 'services/soloud_player_backend.dart';
import 'services/speech_service.dart';
import 'services/synthesis_scheduler.dart';
import 'services/tts_asset_manager.dart';
import 'src/rust/frb_generated.dart';
import 'theme/onas_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  AudioSession? audioSession;
  try {
    audioSession = await AudioSession.instance;
    await audioSession.configure(const AudioSessionConfiguration.speech());
  } catch (e) {
    debugPrint('[OnasAudioSession] configure skipped: $e');
  }

  await RustLib.init();

  final db = await OnasDatabase.openDefault();
  final repo = AudiobookRepository(db);
  final deviceSpecs = DeviceComputeSpecs.detect();
  final settings = await repo.loadAppSettings(deviceSpecs: deviceSpecs);

  final books = await repo.watchBooks().first;
  final Audiobook? activeBook = books.isEmpty
      ? null
      : books.firstWhere(
          (b) => b.id == settings.activeBookId,
          orElse: () => books.first,
        );

  final speechService = FrbSpeechEngineService();
  final routerTelemetryService = RouterTelemetryService(
    speech: speechService,
    sink: LocalJsonlSegmentSink(),
    onEnabledChanged: repo.saveRouterTelemetryEnabled,
  );
  await routerTelemetryService.restore(
    enabled: settings.routerTelemetryEnabled,
  );
  final assetManager = TtsAssetManager(speechService);
  final cacheManager = AudioCacheManager(db);
  final playerAudioBackend = SoLoudPlayerBackend();
  final ttsAudioBackend = SoLoudPlayerBackend();
  final telemetryTracker = EngineTelemetryTracker(
    initialPolicy: settings.synthesisPolicy,
    initialTotalSynthMs: settings.telemetryTotalSynthMs,
    initialTotalAudioMs: settings.telemetryTotalAudioMs,
    initialSampleCount: settings.telemetrySampleCount,
    initialLastTtfaMs: settings.telemetryLastTtfaMs,
    onPolicyChanged: repo.saveSynthesisPolicy,
    onTotalsChanged: repo.saveTelemetryTotals,
  );
  late final TtsController ttsController;
  late final PlayerController playerController;
  final synthesisScheduler = SynthesisScheduler(
    speechService: speechService,
    cacheManager: cacheManager,
    telemetryTracker: telemetryTracker,
    assetRootResolver: assetManager.resolveAssetRoot,
    localAssetRootResolver: assetManager.resolveAssetRootForEngine,
    threadsProvider: () => settings.ttsThreads,
    backendProvider: () => settings.ttsComputeBackend,
    localEngineProvider: () => ttsController.localEngine,
    localVoiceProvider: () => ttsController.localVoice,
  );
  ttsController = TtsController(
    speechService,
    audioPlayer: ttsAudioBackend,
    assetManager: assetManager,
    telemetryTracker: telemetryTracker,
    synthesisScheduler: synthesisScheduler,
    deviceSpecs: deviceSpecs,
    initialThreads: settings.ttsThreads,
    initialComputeBackend: settings.ttsComputeBackend,
    initialLocalEngine: settings.localTtsEngine,
    initialLocalVoice: settings.localTtsVoice,
    initialViPocketScales: ViPocketScales(
      noiseScale: settings.viPocketNoiseScale,
      lengthScale: settings.viPocketLengthScale,
      noiseScaleW: settings.viPocketNoiseScaleW,
    ),
    onComputeBackendChanged: repo.saveTtsComputeBackend,
    onThreadsChanged: repo.saveTtsThreads,
    onLocalEngineChanged: repo.saveLocalTtsEngine,
    onLocalVoiceChanged: repo.saveLocalTtsVoice,
    onViPocketScalesChanged: repo.saveViPocketScales,
    onLocalVoiceOrEngineChanged: () =>
        playerController.onLocalVoiceOrEngineChanged(),
  );
  final libraryController = LibraryController(
    initialBooks: books,
    repository: repo,
  );
  playerController = PlayerController(
    initialBook: activeBook,
    repository: repo,
    speechService: speechService,
    cacheManager: cacheManager,
    audioPlayer: playerAudioBackend,
    initialSpeed: settings.playbackSpeed,
    initialVoice: settings.selectedVoice,
    assetRootResolver: assetManager.resolveAssetRoot,
    telemetryTracker: telemetryTracker,
    synthesisScheduler: synthesisScheduler,
    localVoiceIdProvider: () => ttsController.effectiveLocalCacheVoiceId,
    sampleRateProvider: () => ttsController.activeSampleRate,
  );
  final backgroundMusicController = BackgroundMusicController(
    playerController: playerController,
    repository: repo,
    initialTracks: settings.bgmLibrary,
    initialEnabled: settings.bgmEnabled,
    initialTrackId: settings.bgmTrackId,
    initialVolume: settings.bgmVolume,
  );
  final preRenderQueueController = PreRenderQueueController(
    speechService: speechService,
    repository: repo,
    cacheManager: cacheManager,
    telemetryTracker: telemetryTracker,
    synthesisScheduler: synthesisScheduler,
    voiceIdProvider: () => playerController.effectiveVoiceId,
    sampleRateProvider: () => ttsController.activeSampleRate,
    assetRootResolver: assetManager.resolveAssetRoot,
  );
  final themeController = ThemeController(
    initialMode: settings.themeMode,
    initialReaderViewMode: settings.readerViewMode,
    initialReaderFontFamily: settings.readerFontFamily,
    initialReaderFontSize: settings.readerFontSize,
    onThemeModeChanged: repo.saveThemeMode,
    onReaderViewModeChanged: repo.saveReaderViewMode,
    onReaderFontFamilyChanged: repo.saveReaderFontFamily,
    onReaderFontSizeChanged: repo.saveReaderFontSize,
  );

  OnasAudioHandler? audioHandler;
  DesktopMediaControlsBridge? desktopMediaBridge;
  if (Platform.isWindows) {
    try {
      desktopMediaBridge = SmtcWindowsBridge(playerController);
    } catch (e) {
      debugPrint('[OnasSMTC] init skipped: $e');
    }
  } else {
    try {
      audioHandler = await AudioService.init<OnasAudioHandler>(
        builder: () => OnasAudioHandler(
          playerController,
          libraryController: libraryController,
        ),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.onas.onas_app.channel.audio',
          androidNotificationChannelName: 'Onas Sách Nói',
          androidNotificationIcon: 'drawable/ic_stat_onas',
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
          fastForwardInterval: Duration(seconds: 15),
          rewindInterval: Duration(seconds: 15),
          androidBrowsableRootExtras: {
            'android.media.browse.CONTENT_STYLE_SUPPORTED': true,
            'android.media.browse.CONTENT_STYLE_BROWSABLE_HINT': 2,
            'android.media.browse.CONTENT_STYLE_PLAYABLE_HINT': 1,
          },
        ),
      );
    } catch (e) {
      debugPrint('[OnasAudioService] init skipped: $e');
    }
  }

  AudioSessionGuard? sessionGuard;
  if (audioSession != null) {
    sessionGuard = AudioSessionGuard.bind(
      session: audioSession,
      controller: playerController,
    );
  }

  runApp(
    OnasApp(
      controller: ttsController,
      libraryController: libraryController,
      playerController: playerController,
      backgroundMusicController: backgroundMusicController,
      themeController: themeController,
      preRenderQueueController: preRenderQueueController,
      routerTelemetryService: routerTelemetryService,
      onAppDetached: () async {
        await routerTelemetryService.shutdown();
        routerTelemetryService.dispose();
        preRenderQueueController.cancel();
        await sessionGuard?.dispose();
        await desktopMediaBridge?.dispose();
        await audioHandler?.stop();
        await audioHandler?.dispose();
        preRenderQueueController.dispose();
        backgroundMusicController.dispose();
        playerController.dispose();
        ttsController.dispose();
        libraryController.dispose();
      },
    ),
  );
}

class OnasApp extends StatefulWidget {
  OnasApp({
    super.key,
    required this.controller,
    LibraryController? libraryController,
    PlayerController? playerController,
    this.backgroundMusicController,
    ThemeController? themeController,
    this.preRenderQueueController,
    this.routerTelemetryService,
    this.onAppDetached,
  }) : libraryController = libraryController ?? LibraryController(),
       playerController = playerController ?? PlayerController(),
       themeController = themeController ?? ThemeController();

  final TtsController controller;
  final LibraryController libraryController;
  final PlayerController playerController;
  final BackgroundMusicController? backgroundMusicController;
  final ThemeController themeController;
  final PreRenderQueueController? preRenderQueueController;
  final RouterTelemetryService? routerTelemetryService;
  final Future<void> Function()? onAppDetached;

  @override
  State<OnasApp> createState() => _OnasAppState();
}

class _OnasAppState extends State<OnasApp> with WidgetsBindingObserver {
  bool _detachedHandled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached && !_detachedHandled) {
      _detachedHandled = true;
      final onDetached = widget.onAppDetached;
      if (onDetached != null) {
        unawaited(onDetached());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.themeController,
      builder: (context, _) {
        return MaterialApp(
          title: 'Onas — Sách Nói',
          theme: OnasTheme.light(),
          darkTheme: OnasTheme.dark(),
          themeMode: widget.themeController.themeMode,
          home: OnasShellScreen(
            libraryController: widget.libraryController,
            playerController: widget.playerController,
            backgroundMusicController: widget.backgroundMusicController,
            ttsController: widget.controller,
            themeController: widget.themeController,
            preRenderQueueController: widget.preRenderQueueController,
            routerTelemetryService: widget.routerTelemetryService,
          ),
        );
      },
    );
  }
}
