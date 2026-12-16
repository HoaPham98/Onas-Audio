import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';

import 'controllers/library_controller.dart';
import 'controllers/player_controller.dart';
import 'controllers/prerender_queue_controller.dart';
import 'controllers/tts_controller.dart';
import 'data/audio_cache_manager.dart';
import 'data/audiobook_repository.dart';
import 'data/onas_database.dart';
import 'models/audiobook_models.dart';
import 'screens/onas_shell_screen.dart';
import 'services/audio_player_backend.dart';
import 'services/audio_session_guard.dart';
import 'services/desktop_media_controls_bridge.dart';
import 'services/device_compute_specs.dart';
import 'services/engine_telemetry_tracker.dart';
import 'services/onas_audio_handler.dart';
import 'services/openai_remote_tts_client.dart';
import 'services/speech_service.dart';
import 'services/synthesis_scheduler.dart';
import 'services/tts_asset_manager.dart';
import 'src/rust/frb_generated.dart';
import 'theme/onas_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  JustAudioMediaKit.ensureInitialized();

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
  await repo.seedIfEmpty(packingConfig: settings.packingConfig);

  final books = await repo.watchBooks().first;
  final activeBook = books.isEmpty
      ? buildSampleLibrary().first
      : books.firstWhere(
          (b) => b.id == settings.activeBookId,
          orElse: () => books.first,
        );

  final speechService = FrbSpeechEngineService();
  final remoteClient = OpenAiRemoteTtsClient();
  final assetManager = TtsAssetManager(speechService);
  final cacheManager = AudioCacheManager(db);
  final isRemoteInitial =
      settings.ttsProviderMode == TtsProviderMode.remoteOpenAi;
  final playerAudioBackend = SwitchableAudioPlayerBackend(
    initialEngine: settings.audioPlayerEngine,
  );
  await playerAudioBackend.setPreferSoLoudOverride(isRemoteInitial);
  final ttsAudioBackend = SwitchableAudioPlayerBackend(
    initialEngine: settings.audioPlayerEngine,
  );
  await ttsAudioBackend.setPreferSoLoudOverride(isRemoteInitial);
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
    remoteClient: remoteClient,
    providerModeProvider: () => ttsController.providerMode,
    remoteConfigProvider: () => ttsController.remoteConfig,
  );
  ttsController = TtsController(
    speechService,
    audioPlayer: ttsAudioBackend,
    initialAudioEngine: settings.audioPlayerEngine,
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
        playerController.onProviderOrRemoteConfigChanged(),
    remoteClient: remoteClient,
    initialProviderMode: settings.ttsProviderMode,
    initialRemoteConfig: settings.toRemoteTtsConfig(),
    onProviderModeChanged: (mode) async {
      await repo.saveTtsProviderMode(mode);
      await playerAudioBackend.setPreferSoLoudOverride(
        mode == TtsProviderMode.remoteOpenAi,
      );
    },
    onRemoteConfigChanged: repo.saveRemoteTtsConfig,
    onRemoteVoiceOrProviderChanged: () =>
        playerController.onProviderOrRemoteConfigChanged(),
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
    initialAudioEngine: settings.audioPlayerEngine,
    onAudioEngineChanged: ttsController.setAudioPlayerEngine,
    assetRootResolver: assetManager.resolveAssetRoot,
    telemetryTracker: telemetryTracker,
    synthesisScheduler: synthesisScheduler,
    remoteClient: remoteClient,
    providerModeProvider: () => ttsController.providerMode,
    remoteConfigProvider: () => ttsController.remoteConfig,
    localVoiceIdProvider: () => ttsController.effectiveLocalCacheVoiceId,
    sampleRateProvider: () => ttsController.isRemoteMode
        ? ttsController.remoteConfig.sampleRate
        : ttsController.activeSampleRate,
    onRemoteVoiceChanged: (voiceId) async {
      final updated = ttsController.remoteConfig.copyWith(voice: voiceId);
      await ttsController.updateRemoteConfig(updated);
    },
  );
  final preRenderQueueController = PreRenderQueueController(
    speechService: speechService,
    repository: repo,
    cacheManager: cacheManager,
    telemetryTracker: telemetryTracker,
    synthesisScheduler: synthesisScheduler,
    voiceIdProvider: () => playerController.effectiveVoiceId,
    sampleRateProvider: () => ttsController.isRemoteMode
        ? ttsController.remoteConfig.sampleRate
        : ttsController.activeSampleRate,
    assetRootResolver: assetManager.resolveAssetRoot,
    providerModeProvider: () => ttsController.providerMode,
  );
  final themeController = ThemeController(
    initialMode: settings.themeMode,
    initialLightPreset: settings.lightPreset,
    initialReaderViewMode: settings.readerViewMode,
    initialReaderFontFamily: settings.readerFontFamily,
    initialReaderFontSize: settings.readerFontSize,
    onThemeModeChanged: repo.saveThemeMode,
    onLightPresetChanged: repo.saveLightPreset,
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
        builder: () => OnasAudioHandler(playerController),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.onas.onas_app.channel.audio',
          androidNotificationChannelName: 'Onas Sách Nói',
          androidNotificationIcon: 'drawable/ic_stat_onas',
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
          fastForwardInterval: Duration(seconds: 15),
          rewindInterval: Duration(seconds: 15),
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
      themeController: themeController,
      preRenderQueueController: preRenderQueueController,
      onAppDetached: () async {
        preRenderQueueController.cancel();
        await sessionGuard?.dispose();
        await desktopMediaBridge?.dispose();
        await audioHandler?.stop();
        await audioHandler?.dispose();
        preRenderQueueController.dispose();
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
    ThemeController? themeController,
    this.preRenderQueueController,
    this.onAppDetached,
  }) : libraryController = libraryController ?? LibraryController(),
       playerController =
           playerController ??
           PlayerController(initialBook: buildSampleLibrary().first),
       themeController = themeController ?? ThemeController();

  final TtsController controller;
  final LibraryController libraryController;
  final PlayerController playerController;
  final ThemeController themeController;
  final PreRenderQueueController? preRenderQueueController;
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
          theme: OnasTheme.light(preset: widget.themeController.lightPreset),
          darkTheme: OnasTheme.dark(),
          themeMode: widget.themeController.themeMode,
          home: OnasShellScreen(
            libraryController: widget.libraryController,
            playerController: widget.playerController,
            ttsController: widget.controller,
            themeController: widget.themeController,
            preRenderQueueController: widget.preRenderQueueController,
          ),
        );
      },
    );
  }
}
