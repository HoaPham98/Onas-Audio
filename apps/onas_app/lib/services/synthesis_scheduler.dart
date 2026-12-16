import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart' show VoidCallback;

import '../data/audio_cache_manager.dart';
import '../data/onas_database.dart';
import '../src/rust/api.dart' as rust_api;
import 'engine_telemetry_tracker.dart';
import 'openai_remote_tts_client.dart';
import 'pcm_wav_writer.dart';
import 'speech_service.dart';
import 'tts_asset_manager.dart';

/// Priority lane for serialized TTS synthesis requests.
enum SynthesisPriority { high, low }

/// Thrown to background (`low`) callers when a foreground (`high`) request
/// preempts an active background utterance so the caller can retry cleanly.
class SynthesisPreemptedException implements Exception {
  const SynthesisPreemptedException([
    this.message = 'Background synthesis preempted by high-priority playback',
  ]);

  final String message;

  @override
  String toString() => 'SynthesisPreemptedException: $message';
}

/// Thrown to waiters whose owning subsystem called [SynthesisScheduler.cancelOwner].
class SynthesisCancelledException implements Exception {
  const SynthesisCancelledException([
    this.message = 'Synthesis cancelled by owner',
  ]);

  final String message;

  @override
  String toString() => 'SynthesisCancelledException: $message';
}

class _InitJob {
  _InitJob({
    this.assetRoot,
    this.threads,
    this.backend,
    this.engine,
    this.voiceId,
    this.forceReinit = false,
    required this.onBufferingChanged,
    required this.onBackendDetected,
    required this.onStatusResolved,
  });

  final String? assetRoot;
  final int? threads;
  final ComputeBackendPreference? backend;
  final LocalTtsEngineKind? engine;
  final String? voiceId;
  final bool forceReinit;
  final void Function(bool buffering, bool initializing)? onBufferingChanged;
  final void Function(String? backend)? onBackendDetected;
  final void Function(EngineStatus status)? onStatusResolved;
  final Completer<bool> completer = Completer<bool>();
}

class _SynthJob {
  _SynthJob({
    required this.priority,
    required this.dedupeKey,
    required this.text,
    required this.trailingPauseMs,
    required this.recordTelemetry,
    this.cacheWavPath,
    this.bookId,
    this.chapterId,
    this.utteranceId,
    this.voiceId,
    this.packingSignature,
    this.pinned = false,
  });

  SynthesisPriority priority;
  final String? dedupeKey;
  final String text;
  final int trailingPauseMs;
  final bool recordTelemetry;
  final String? cacheWavPath;

  // Cache-through metadata (non-null when created by getOrSynthesizeUtterance).
  final String? bookId;
  final String? chapterId;
  final String? utteranceId;
  final String? voiceId;
  final String? packingSignature;
  bool pinned;

  bool get isCacheThrough =>
      bookId != null &&
      chapterId != null &&
      utteranceId != null &&
      voiceId != null &&
      packingSignature != null;

  final Map<String, Completer<Object?>> waiters =
      <String, Completer<Object?>>{};

  bool preemptRequested = false;
  bool cancelRequested = false;
}

/// Serializes all [SpeechEngineService.initEngine] and
/// [SpeechEngineService.synthesizeToWav] calls across playback, voice preview,
/// and background pre-rendering so `crates/onas-core`'s single-worker
/// `synth_busy` lock is never contended.
class SynthesisScheduler {
  SynthesisScheduler({
    required SpeechEngineService speechService,
    AudioCacheManager? cacheManager,
    EngineTelemetryTracker? telemetryTracker,
    Future<String> Function()? assetRootResolver,
    Future<String> Function(LocalTtsEngineKind engine)? localAssetRootResolver,
    int Function()? threadsProvider,
    ComputeBackendPreference Function()? backendProvider,
    LocalTtsEngineKind Function()? localEngineProvider,
    String Function()? localVoiceProvider,
    OpenAiRemoteTtsClient? remoteClient,
    TtsProviderMode Function()? providerModeProvider,
    RemoteTtsConfig Function()? remoteConfigProvider,
  }) : _speech = speechService,
       _cacheManager = cacheManager,
       _telemetryTracker = telemetryTracker,
       _assetRootResolver = assetRootResolver,
       _localAssetRootResolver = localAssetRootResolver,
       _threadsProvider = threadsProvider,
       _backendProvider = backendProvider,
       _localEngineProvider = localEngineProvider,
       _localVoiceProvider = localVoiceProvider,
       _remoteClient = remoteClient,
       _providerModeProvider = providerModeProvider,
       _remoteConfigProvider = remoteConfigProvider;

  final SpeechEngineService _speech;
  final AudioCacheManager? _cacheManager;
  final EngineTelemetryTracker? _telemetryTracker;
  final Future<String> Function()? _assetRootResolver;
  Future<String> Function(LocalTtsEngineKind engine)? _localAssetRootResolver;
  int Function()? _threadsProvider;
  ComputeBackendPreference Function()? _backendProvider;
  LocalTtsEngineKind Function()? _localEngineProvider;
  String Function()? _localVoiceProvider;
  OpenAiRemoteTtsClient? _remoteClient;
  TtsProviderMode Function()? _providerModeProvider;
  RemoteTtsConfig Function()? _remoteConfigProvider;

  bool get _isRemoteMode =>
      (_providerModeProvider?.call() ?? TtsProviderMode.local) ==
      TtsProviderMode.remoteOpenAi;

  void configureComputeProviders({
    int Function()? threadsProvider,
    ComputeBackendPreference Function()? backendProvider,
    LocalTtsEngineKind Function()? localEngineProvider,
    String Function()? localVoiceProvider,
    Future<String> Function(LocalTtsEngineKind engine)? localAssetRootResolver,
  }) {
    if (threadsProvider != null) {
      _threadsProvider = threadsProvider;
    }
    if (backendProvider != null) {
      _backendProvider = backendProvider;
    }
    if (localEngineProvider != null) {
      _localEngineProvider = localEngineProvider;
    }
    if (localVoiceProvider != null) {
      _localVoiceProvider = localVoiceProvider;
    }
    if (localAssetRootResolver != null) {
      _localAssetRootResolver = localAssetRootResolver;
    }
  }

  void configureRemoteProvider({
    OpenAiRemoteTtsClient? remoteClient,
    TtsProviderMode Function()? providerModeProvider,
    RemoteTtsConfig Function()? remoteConfigProvider,
  }) {
    if (remoteClient != null) {
      _remoteClient = remoteClient;
    }
    if (providerModeProvider != null) {
      _providerModeProvider = providerModeProvider;
    }
    if (remoteConfigProvider != null) {
      _remoteConfigProvider = remoteConfigProvider;
    }
  }

  final Queue<_InitJob> _initQueue = Queue<_InitJob>();
  final List<_SynthJob> _highQueue = <_SynthJob>[];
  final List<_SynthJob> _lowQueue = <_SynthJob>[];
  final List<Completer<void>> _highIdleWaiters = <Completer<void>>[];

  _SynthJob? _activeJob;
  VoidCallback? _activeRemoteCancel;
  Future<void>? _pendingCancelFuture;
  bool _isPumping = false;
  bool _disposed = false;
  bool _engineKnownReady = false;

  bool get hasPendingHighWork =>
      _initQueue.isNotEmpty ||
      _highQueue.isNotEmpty ||
      (_activeJob != null &&
          _activeJob!.priority == SynthesisPriority.high &&
          _activeJob!.waiters.isNotEmpty);

  /// Waits until no foreground (`high`) synthesis or init work is queued or active.
  Future<void> waitForHighPriorityIdle() {
    if (!hasPendingHighWork || _disposed) {
      return Future<void>.value();
    }
    final completer = Completer<void>();
    _highIdleWaiters.add(completer);
    return completer.future;
  }

  /// Serializes engine initialization through the scheduler pump so `initEngine`
  /// never collides with an active synthesis job.
  Future<bool> ensureEngineReady({
    String? assetRoot,
    int? threads,
    ComputeBackendPreference? backend,
    LocalTtsEngineKind? engine,
    String? voiceId,
    void Function(bool buffering, bool initializing)? onBufferingChanged,
    void Function(String? backend)? onBackendDetected,
    void Function(EngineStatus status)? onStatusResolved,
  }) {
    if (_disposed) return Future<bool>.value(false);
    if (_isRemoteMode) {
      return Future<bool>.value(
        _remoteConfigProvider?.call().isConfigured ?? false,
      );
    }
    if (_engineKnownReady || _activeJob != null) {
      return Future<bool>.value(true);
    }
    final job = _InitJob(
      assetRoot: assetRoot,
      threads: threads,
      backend: backend,
      engine: engine,
      voiceId: voiceId,
      onBufferingChanged: onBufferingChanged,
      onBackendDetected: onBackendDetected,
      onStatusResolved: onStatusResolved,
    );
    _initQueue.add(job);
    _preemptLowIfNeeded(dedupeKey: null);
    _schedulePump();
    return job.completer.future;
  }

  /// Forces serialized re-initialization (e.g. when compute backend or CPU
  /// thread count changes), preempting active low-priority work first.
  Future<bool> reinitEngine({
    String? assetRoot,
    int? threads,
    ComputeBackendPreference? backend,
    LocalTtsEngineKind? engine,
    String? voiceId,
    void Function(bool buffering, bool initializing)? onBufferingChanged,
    void Function(String? backend)? onBackendDetected,
    void Function(EngineStatus status)? onStatusResolved,
  }) {
    if (_disposed) return Future<bool>.value(false);
    _engineKnownReady = false;
    final job = _InitJob(
      assetRoot: assetRoot,
      threads: threads,
      backend: backend,
      engine: engine,
      voiceId: voiceId,
      forceReinit: true,
      onBufferingChanged: onBufferingChanged,
      onBackendDetected: onBackendDetected,
      onStatusResolved: onStatusResolved,
    );
    _initQueue.add(job);
    _preemptLowIfNeeded(dedupeKey: null);
    _schedulePump();
    return job.completer.future;
  }

  /// Schedules a raw `synthesizeToWav` call (for ephemeral speech like voice
  /// preview) through the priority queue.
  Future<rust_api.WavCacheInfo?> synthesizeToWav({
    required String ownerId,
    required SynthesisPriority priority,
    String? dedupeKey,
    required String text,
    required String cacheWavPath,
    int trailingPauseMs = 0,
    bool recordTelemetry = false,
  }) async {
    if (_disposed) {
      throw const SynthesisCancelledException('Scheduler disposed');
    }
    final result = await _enqueueOrDedupe(
      ownerId: ownerId,
      priority: priority,
      dedupeKey: dedupeKey,
      text: text,
      trailingPauseMs: trailingPauseMs,
      recordTelemetry: recordTelemetry,
      cacheWavPath: cacheWavPath,
    );
    return result as rust_api.WavCacheInfo?;
  }

  /// Unified Cache-Through gate for chapter utterances:
  /// 1. Checks [AudioCacheManager] before enqueueing (zero engine call on hit).
  /// 2. Joins or enqueues a deduplicated priority job.
  /// 3. Double-checks cache right before invoking Rust `synthesizeToWav`.
  /// 4. Records cache + telemetry automatically on synthesis completion.
  Future<UtteranceAudioCacheData?> getOrSynthesizeUtterance({
    required String ownerId,
    required SynthesisPriority priority,
    required String bookId,
    required String chapterId,
    required String utteranceId,
    required String voiceId,
    required String packingSignature,
    required String speechText,
    required int trailingPauseMs,
    bool pinned = false,
  }) async {
    if (_disposed) {
      throw const SynthesisCancelledException('Scheduler disposed');
    }
    final cache = _cacheManager;
    if (cache == null) {
      throw StateError(
        'AudioCacheManager is required for getOrSynthesizeUtterance',
      );
    }

    final preCached = await cache.lookupUtteranceCache(
      utteranceId: utteranceId,
      voiceId: voiceId,
      packingSignature: packingSignature,
    );
    if (preCached != null) {
      if (pinned && !preCached.pinned) {
        await cache.recordUtteranceCache(
          bookId: bookId,
          chapterId: chapterId,
          utteranceId: utteranceId,
          voiceId: voiceId,
          packingSignature: packingSignature,
          filePath: preCached.filePath,
          durationMs: preCached.durationMs,
          sizeBytes: preCached.sizeBytes,
          pinned: true,
        );
      }
      return preCached;
    }

    final dedupeKey = '$chapterId::$utteranceId::$voiceId::$packingSignature';
    final result = await _enqueueOrDedupe(
      ownerId: ownerId,
      priority: priority,
      dedupeKey: dedupeKey,
      text: speechText,
      trailingPauseMs: trailingPauseMs,
      recordTelemetry: true,
      bookId: bookId,
      chapterId: chapterId,
      utteranceId: utteranceId,
      voiceId: voiceId,
      packingSignature: packingSignature,
      pinned: pinned,
    );
    return result as UtteranceAudioCacheData?;
  }

  /// Cancels all queued and exclusive active jobs belonging to [ownerId].
  /// Co-owners on a deduplicated job are left intact.
  void cancelOwner(String ownerId) {
    _removeOwnerFromQueue(_highQueue, ownerId);
    _removeOwnerFromQueue(_lowQueue, ownerId);

    final active = _activeJob;
    if (active != null) {
      final waiter = active.waiters.remove(ownerId);
      if (waiter != null && !waiter.isCompleted) {
        waiter.completeError(const SynthesisCancelledException());
      }
      if (active.waiters.isEmpty && !active.cancelRequested) {
        active.cancelRequested = true;
        unawaited(_cancelNativeQuietly());
      }
    }
    _notifyHighIdleIfDrained();
  }

  void dispose() {
    _disposed = true;
    while (_initQueue.isNotEmpty) {
      final initJob = _initQueue.removeFirst();
      if (!initJob.completer.isCompleted) {
        initJob.completer.complete(false);
      }
    }
    for (final job in <_SynthJob>[..._highQueue, ..._lowQueue]) {
      for (final waiter in job.waiters.values) {
        if (!waiter.isCompleted) {
          waiter.completeError(const SynthesisCancelledException('Disposed'));
        }
      }
      job.waiters.clear();
    }
    _highQueue.clear();
    _lowQueue.clear();
    final active = _activeJob;
    if (active != null) {
      for (final waiter in active.waiters.values) {
        if (!waiter.isCompleted) {
          waiter.completeError(const SynthesisCancelledException('Disposed'));
        }
      }
      active.waiters.clear();
      if (!active.cancelRequested) {
        active.cancelRequested = true;
        unawaited(_cancelNativeQuietly());
      }
    }
    _notifyHighIdleIfDrained();
  }

  Future<Object?> _enqueueOrDedupe({
    required String ownerId,
    required SynthesisPriority priority,
    required String? dedupeKey,
    required String text,
    required int trailingPauseMs,
    required bool recordTelemetry,
    String? cacheWavPath,
    String? bookId,
    String? chapterId,
    String? utteranceId,
    String? voiceId,
    String? packingSignature,
    bool pinned = false,
  }) {
    final existing = dedupeKey == null ? null : _findJobByDedupeKey(dedupeKey);
    if (existing != null &&
        !existing.cancelRequested &&
        !existing.preemptRequested) {
      existing.pinned = existing.pinned || pinned;
      if (priority == SynthesisPriority.high &&
          existing.priority == SynthesisPriority.low) {
        existing.priority = SynthesisPriority.high;
        if (_lowQueue.remove(existing)) {
          _highQueue.add(existing);
        }
      }
      final existingWaiter = existing.waiters[ownerId];
      if (existingWaiter != null && !existingWaiter.isCompleted) {
        return existingWaiter.future;
      }
      final completer = Completer<Object?>();
      existing.waiters[ownerId] = completer;
      _schedulePump();
      return completer.future;
    }

    final job = _SynthJob(
      priority: priority,
      dedupeKey: dedupeKey,
      text: text,
      trailingPauseMs: trailingPauseMs,
      recordTelemetry: recordTelemetry,
      cacheWavPath: cacheWavPath,
      bookId: bookId,
      chapterId: chapterId,
      utteranceId: utteranceId,
      voiceId: voiceId,
      packingSignature: packingSignature,
      pinned: pinned,
    );
    final completer = Completer<Object?>();
    job.waiters[ownerId] = completer;

    if (priority == SynthesisPriority.high) {
      _highQueue.add(job);
      _preemptLowIfNeeded(dedupeKey: dedupeKey);
    } else {
      _lowQueue.add(job);
    }
    _schedulePump();
    return completer.future;
  }

  _SynthJob? _findJobByDedupeKey(String key) {
    final active = _activeJob;
    if (active != null && active.dedupeKey == key) return active;
    for (final j in _highQueue) {
      if (j.dedupeKey == key) return j;
    }
    for (final j in _lowQueue) {
      if (j.dedupeKey == key) return j;
    }
    return null;
  }

  void _preemptLowIfNeeded({required String? dedupeKey}) {
    final active = _activeJob;
    if (active == null) return;
    if (active.priority == SynthesisPriority.low &&
        (dedupeKey == null || active.dedupeKey != dedupeKey) &&
        !active.preemptRequested &&
        !active.cancelRequested) {
      active.preemptRequested = true;
      unawaited(_cancelNativeQuietly());
    }
  }

  void _removeOwnerFromQueue(List<_SynthJob> queue, String ownerId) {
    for (var i = queue.length - 1; i >= 0; i--) {
      final job = queue[i];
      final waiter = job.waiters.remove(ownerId);
      if (waiter != null && !waiter.isCompleted) {
        waiter.completeError(const SynthesisCancelledException());
      }
      if (job.waiters.isEmpty) {
        queue.removeAt(i);
      }
    }
  }

  Future<void> _cancelNativeQuietly() {
    final remoteCancel = _activeRemoteCancel;
    if (remoteCancel != null) {
      remoteCancel();
      return Future<void>.value();
    }
    final previous = _pendingCancelFuture;
    late final Future<void> current;
    current = () async {
      if (previous != null) {
        try {
          await previous;
        } catch (_) {}
      }
      try {
        await _speech.cancelSynthesis();
      } catch (_) {}
    }().whenComplete(() {
      if (identical(_pendingCancelFuture, current)) {
        _pendingCancelFuture = null;
      }
    });
    _pendingCancelFuture = current;
    return current;
  }

  Future<void> _drainPendingCancel() async {
    while (_pendingCancelFuture != null) {
      await _pendingCancelFuture;
    }
  }

  void _schedulePump() {
    if (_isPumping || _disposed) return;
    _isPumping = true;
    scheduleMicrotask(_pump);
  }

  Future<void> _pump() async {
    try {
      while (!_disposed) {
        if (_initQueue.isNotEmpty) {
          final initJob = _initQueue.removeFirst();
          await _runInitJob(initJob);
          continue;
        }

        _SynthJob? next;
        if (_highQueue.isNotEmpty) {
          next = _highQueue.removeAt(0);
        } else if (_lowQueue.isNotEmpty) {
          next = _lowQueue.removeAt(0);
        } else {
          break;
        }

        if (next.waiters.isEmpty) continue;
        _activeJob = next;
        try {
          await _runSynthJob(next);
        } finally {
          _activeJob = null;
        }
      }
    } finally {
      _isPumping = false;
      _notifyHighIdleIfDrained();
      if (!_disposed &&
          (_initQueue.isNotEmpty ||
              _highQueue.isNotEmpty ||
              _lowQueue.isNotEmpty)) {
        _schedulePump();
      }
    }
  }

  Future<void> _runInitJob(_InitJob job) async {
    try {
      if (_isRemoteMode) {
        final ok = _remoteConfigProvider?.call().isConfigured ?? false;
        job.onBufferingChanged?.call(false, false);
        if (!job.completer.isCompleted) job.completer.complete(ok);
        return;
      }
      if (!job.forceReinit) {
        final status = await _speech.getStatus();
        if (status.phase == EnginePhase.ready ||
            status.phase == EnginePhase.synthesizing) {
          _engineKnownReady = true;
          _telemetryTracker?.setActiveBackend(status.activeBackend);
          job.onBackendDetected?.call(status.activeBackend);
          job.onStatusResolved?.call(status);
          if (!job.completer.isCompleted) job.completer.complete(true);
          return;
        }
      }

      job.onBufferingChanged?.call(true, true);
      final engine =
          job.engine ??
          _localEngineProvider?.call() ??
          LocalTtsEngineKind.vieNeuV3Turbo;
      final voiceId =
          job.voiceId ??
          _localVoiceProvider?.call() ??
          (engine == LocalTtsEngineKind.viPocketV1
              ? 'vipocket_v1'
              : 'ngoc_huyen');
      final root =
          job.assetRoot ??
          (_localAssetRootResolver != null
              ? await _localAssetRootResolver!(engine)
              : (_assetRootResolver != null &&
                        engine == LocalTtsEngineKind.vieNeuV3Turbo
                    ? await _assetRootResolver()
                    : await TtsAssetManager(_speech).resolveAssetRootForEngine(
                        engine,
                      )));
      final assets = engine == LocalTtsEngineKind.vieNeuV3Turbo
          ? await _speech.checkAssets(root)
          : await _speech.checkAssetsForEngine(
              assetRoot: root,
              engine: engine,
              voiceId: voiceId,
            );
      if (!assets.allReady) {
        job.onBufferingChanged?.call(false, false);
        if (!job.completer.isCompleted) job.completer.complete(false);
        return;
      }

      final threads = (job.threads ?? _threadsProvider?.call() ?? 4).clamp(
        1,
        128,
      );
      final backend =
          job.backend ??
          _backendProvider?.call() ??
          ComputeBackendPreference.cpu;
      await _drainPendingCancel();
      final initialized = engine == LocalTtsEngineKind.vieNeuV3Turbo
          ? await _speech.initEngine(
              assetRoot: root,
              threads: threads,
              backend: backend,
            )
          : await _speech.initEngine(
              assetRoot: root,
              threads: threads,
              backend: backend,
              engine: engine,
              voiceId: voiceId,
            );
      job.onBufferingChanged?.call(false, false);
      if (initialized.phase == EnginePhase.ready) {
        _engineKnownReady = true;
      }
      _telemetryTracker?.setActiveBackend(initialized.activeBackend);
      job.onBackendDetected?.call(initialized.activeBackend);
      job.onStatusResolved?.call(initialized);
      if (!job.completer.isCompleted) {
        job.completer.complete(initialized.phase == EnginePhase.ready);
      }
    } catch (e, st) {
      job.onBufferingChanged?.call(false, false);
      if (!job.completer.isCompleted) job.completer.completeError(e, st);
    }
  }

  Future<void> _runSynthJob(_SynthJob job) async {
    try {
      final cache = _cacheManager;
      if (job.isCacheThrough && cache != null) {
        final doubleChecked = await cache.lookupUtteranceCache(
          utteranceId: job.utteranceId!,
          voiceId: job.voiceId!,
          packingSignature: job.packingSignature!,
        );
        if (doubleChecked != null) {
          if (job.pinned && !doubleChecked.pinned) {
            await cache.recordUtteranceCache(
              bookId: job.bookId!,
              chapterId: job.chapterId!,
              utteranceId: job.utteranceId!,
              voiceId: job.voiceId!,
              packingSignature: job.packingSignature!,
              filePath: doubleChecked.filePath,
              durationMs: doubleChecked.durationMs,
              sizeBytes: doubleChecked.sizeBytes,
              pinned: true,
            );
          }
          _completeJobSuccess(job, doubleChecked);
          return;
        }
      }

      final wavPath = job.isCacheThrough
          ? await cache!.buildUtteranceWavPath(
              bookId: job.bookId!,
              chapterId: job.chapterId!,
              utteranceId: job.utteranceId!,
              voiceId: job.voiceId!,
              packingSignature: job.packingSignature!,
            )
          : job.cacheWavPath!;

      await _drainPendingCancel();
      if (job.preemptRequested) {
        _completeJobError(job, const SynthesisPreemptedException());
        return;
      }
      if (job.cancelRequested || job.waiters.isEmpty) {
        _completeJobError(job, const SynthesisCancelledException());
        return;
      }

      final isRemote = _isRemoteMode;
      final sw = Stopwatch()..start();
      final rust_api.WavCacheInfo? info;
      if (isRemote) {
        info = await _synthesizeRemoteToWav(job: job, wavPath: wavPath);
      } else {
        info = await _speech.synthesizeToWav(
          text: job.text,
          cacheWavPath: wavPath,
          trailingPauseMs: job.trailingPauseMs,
        );
      }
      sw.stop();

      if (info == null) {
        if (job.preemptRequested) {
          _completeJobError(job, const SynthesisPreemptedException());
          return;
        }
        if (job.cancelRequested || job.waiters.isEmpty) {
          _completeJobError(job, const SynthesisCancelledException());
          return;
        }
        _completeJobSuccess(job, null);
        return;
      }

      final durMs = info.durationMs.toInt();
      if (!isRemote && job.recordTelemetry && durMs > 0) {
        _telemetryTracker?.recordSynthesis(
          synthMs: sw.elapsedMilliseconds.clamp(1, 1 << 30),
          audioMs: durMs,
        );
      }

      if (job.isCacheThrough && cache != null) {
        await cache.recordUtteranceCache(
          bookId: job.bookId!,
          chapterId: job.chapterId!,
          utteranceId: job.utteranceId!,
          voiceId: job.voiceId!,
          packingSignature: job.packingSignature!,
          filePath: info.filePath,
          durationMs: durMs,
          sizeBytes: info.sizeBytes.toInt(),
          pinned: job.pinned,
        );
        final stored = await cache.lookupUtteranceCache(
          utteranceId: job.utteranceId!,
          voiceId: job.voiceId!,
          packingSignature: job.packingSignature!,
        );
        _completeJobSuccess(job, stored);
      } else {
        _completeJobSuccess(job, info);
      }
    } catch (e, st) {
      if (job.preemptRequested) {
        _completeJobError(job, const SynthesisPreemptedException());
      } else if (job.cancelRequested || job.waiters.isEmpty) {
        _completeJobError(job, const SynthesisCancelledException());
      } else {
        _completeJobError(job, e, st);
      }
    }
  }

  Future<rust_api.WavCacheInfo?> _synthesizeRemoteToWav({
    required _SynthJob job,
    required String wavPath,
  }) async {
    final client = _remoteClient;
    final config = _remoteConfigProvider?.call();
    if (client == null || config == null || !config.isConfigured) {
      throw StateError('Chưa cấu hình OpenAI TTS Endpoint hoặc Model.');
    }

    final stream = await client.streamSpeechPcm(config: config, text: job.text);
    _activeRemoteCancel = stream.cancel;
    AtomicPcmWavWriter? writer;
    try {
      writer = await AtomicPcmWavWriter.create(
        wavPath,
        sampleRate: stream.sampleRate,
        channels: stream.channels,
      );
      await for (final chunk in stream.pcmChunks) {
        if (job.preemptRequested || job.cancelRequested || job.waiters.isEmpty) {
          stream.cancel();
          await writer.abort();
          return null;
        }
        await writer.addPcmBytes(chunk);
      }
      if (job.preemptRequested || job.cancelRequested || job.waiters.isEmpty) {
        await writer.abort();
        return null;
      }
      await writer.appendSilenceMs(job.trailingPauseMs);
      final res = await writer.finalize();
      return rust_api.WavCacheInfo(
        filePath: res.filePath,
        durationMs: BigInt.from(res.durationMs),
        sizeBytes: BigInt.from(res.sizeBytes),
      );
    } catch (err) {
      await writer?.abort();
      if (job.preemptRequested || job.cancelRequested || job.waiters.isEmpty) {
        return null;
      }
      rethrow;
    } finally {
      _activeRemoteCancel = null;
      stream.cancel();
    }
  }

  void _completeJobSuccess(_SynthJob job, Object? value) {
    final waiters = List<Completer<Object?>>.from(job.waiters.values);
    job.waiters.clear();
    for (final waiter in waiters) {
      if (!waiter.isCompleted) {
        waiter.complete(value);
      }
    }
  }

  void _completeJobError(_SynthJob job, Object error, [StackTrace? st]) {
    final waiters = List<Completer<Object?>>.from(job.waiters.values);
    job.waiters.clear();
    for (final waiter in waiters) {
      if (!waiter.isCompleted) {
        waiter.completeError(error, st);
      }
    }
  }

  void _notifyHighIdleIfDrained() {
    if (hasPendingHighWork) return;
    if (_highIdleWaiters.isEmpty) return;
    final waiters = List<Completer<void>>.from(_highIdleWaiters);
    _highIdleWaiters.clear();
    for (final w in waiters) {
      if (!w.isCompleted) w.complete();
    }
  }
}
