import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:win_http/win_http.dart';

import 'speech_service.dart';

/// Descriptor for a single VieNeu-TTS v3 Turbo asset file.
class TtsAssetDescriptor {
  const TtsAssetDescriptor({
    required this.id,
    required this.label,
    required this.relativePath,
    required this.defaultUrl,
    required this.expectedBytes,
    required this.sha256,
  });

  final String id;
  final String label;
  final String relativePath;
  final String defaultUrl;
  final int expectedBytes;
  final String sha256;
}

/// Curated manifest for VieNeu-TTS v3 Turbo + Ngoc Huyen voice assets,
/// matching `scripts/fetch_assets.py`.
class TtsAssetManifest {
  static const String defaultBaseUrl = String.fromEnvironment(
    'ONAS_ASSET_BASE_URL',
    defaultValue: '',
  );

  static const String modelUrl =
      'https://huggingface.co/pnnbao-ump/VieNeu-TTS-v3-Turbo/resolve/main/gguf/vieneu-v3-turbo-q8_0.gguf';
  static const String viPocketFp16ModelUrl =
      'https://huggingface.co/mahpaoh/ViPocket-TTS-v1/resolve/main/onnx/vipocket_tts_v1_fp16.onnx';
  static const String viPocketFp32ModelUrl =
      'https://huggingface.co/mahpaoh/ViPocket-TTS-v1/resolve/main/onnx/vipocket_tts_v1_fp32.onnx';
  static const String viPocketV2Fp16ModelUrl =
      'https://huggingface.co/mahpaoh/ViPocket-TTS-v2/resolve/main/onnx/vipocket_tts_v2_fp16.onnx';
  static const String viPocketV2Fp32ModelUrl =
      'https://huggingface.co/mahpaoh/ViPocket-TTS-v2/resolve/main/onnx/vipocket_tts_v2_fp32.onnx';
  static const String viPocketModelUrl = viPocketFp16ModelUrl;
  static const String g2pDictUrl =
      'https://github.com/pnnbao97/sea-g2p/releases/download/v0.11.0/sea_g2p.bin';
  static const String pr234VoicesJsonUrl =
      'https://github.com/pnnbao97/VieNeu-TTS/raw/34b1d4495aace58fd5caed6ca36146396129ec2d/src/vieneu/assets/voices_v3_turbo.json';
  static const String voicePresetKey = 'Ngọc Huyền';

  static const TtsAssetDescriptor viPocketFp16ModelEntry = TtsAssetDescriptor(
    id: 'vipocket_model',
    label: 'ViPocket-TTS v1 FP16 ONNX',
    relativePath: 'models/vipocket_tts_v1_fp16.onnx',
    defaultUrl: viPocketFp16ModelUrl,
    expectedBytes: 21201948,
    sha256:
        '0fadb8526f456a669d58a2e03a64dbb17b76d5d1e0ee1447bed5ed79d4509989',
  );

  static const TtsAssetDescriptor viPocketFp32ModelEntry = TtsAssetDescriptor(
    id: 'vipocket_model',
    label: 'ViPocket-TTS v1 FP32 ONNX',
    relativePath: 'models/vipocket_tts_v1_fp32.onnx',
    defaultUrl: viPocketFp32ModelUrl,
    expectedBytes: 41953251,
    sha256:
        '9bb64de48c9d41fbe2fbae5d1b052c0899480930e0497bd5710f362bdb052225',
  );

  static const TtsAssetDescriptor viPocketV2Fp16ModelEntry = TtsAssetDescriptor(
    id: 'vipocket_v2_model',
    label: 'ViPocket-TTS v2 FP16 ONNX',
    relativePath: 'models/vipocket_tts_v2_fp16.onnx',
    defaultUrl: viPocketV2Fp16ModelUrl,
    expectedBytes: 46874559,
    sha256:
        '484f5e77e934a9ed531059bd743d191cf79e35786e1bc2a8b5476d09de3236d9',
  );

  static const TtsAssetDescriptor viPocketV2Fp32ModelEntry = TtsAssetDescriptor(
    id: 'vipocket_v2_model',
    label: 'ViPocket-TTS v2 FP32 ONNX',
    relativePath: 'models/vipocket_tts_v2_fp32.onnx',
    defaultUrl: viPocketV2Fp32ModelUrl,
    expectedBytes: 93291378,
    sha256:
        '396b21b25d4c5e3a62f28f8c9a5994cdef29a225c4611f83bc31d88cfed51cd6',
  );

  static TtsAssetDescriptor get viPocketModelEntry =>
      viPocketModelEntryForPlatform();

  static TtsAssetDescriptor viPocketModelEntryForPlatform({bool? isMobile}) {
    final mobile = isMobile ?? (Platform.isAndroid || Platform.isIOS);
    return mobile ? viPocketFp16ModelEntry : viPocketFp32ModelEntry;
  }

  static TtsAssetDescriptor get viPocketV2ModelEntry =>
      viPocketV2ModelEntryForPlatform();

  static TtsAssetDescriptor viPocketV2ModelEntryForPlatform({bool? isMobile}) {
    final mobile = isMobile ?? (Platform.isAndroid || Platform.isIOS);
    return mobile ? viPocketV2Fp16ModelEntry : viPocketV2Fp32ModelEntry;
  }

  static const List<TtsAssetDescriptor> entries = [
    TtsAssetDescriptor(
      id: 'model',
      label: 'VieNeu-TTS v3 Turbo Q8_0 GGUF',
      relativePath: 'models/vieneu-v3-turbo-q8_0.gguf',
      defaultUrl: modelUrl,
      expectedBytes: 187917664,
      sha256:
          'a60569e5d7dd6f24cbb7bb2e7c472bb988ad19563a4e78f0cc67cc53fd189bb4',
    ),
    TtsAssetDescriptor(
      id: 'g2p',
      label: 'SEA-G2P Dictionary (sea_g2p.bin)',
      relativePath: 'g2p/sea_g2p.bin',
      defaultUrl: g2pDictUrl,
      expectedBytes: 62829820,
      sha256:
          '4346e690d0711ebc5231e7a42c5c88aaf6e40377e894b4617c018fd81c6f4096',
    ),
    TtsAssetDescriptor(
      id: 'ref_codes',
      label: 'Ngoc Huyen ref_codes.txt',
      relativePath: 'voices/ngoc_huyen/ref_codes.txt',
      defaultUrl: pr234VoicesJsonUrl,
      expectedBytes: 3956,
      sha256:
          '6e9f05f4b5b32efae9e5745a01465b41cf94b184eddbd8b559ae7cb8adb81d34',
    ),
    TtsAssetDescriptor(
      id: 'speaker_emb',
      label: 'Ngoc Huyen speaker.emb.txt',
      relativePath: 'voices/ngoc_huyen/speaker.emb.txt',
      defaultUrl: pr234VoicesJsonUrl,
      expectedBytes: 2213,
      sha256:
          '0f88586e9d0c741721a44fb1d5ae43050d00212e0d0e64e64d5e2a5a85a3ed0c',
    ),
  ];

  static int get totalExpectedBytes =>
      entries.fold<int>(0, (sum, e) => sum + e.expectedBytes);

  static List<TtsAssetDescriptor> entriesForEngine(
    LocalTtsEngineKind engine, {
    bool? isMobile,
  }) {
    switch (engine) {
      case LocalTtsEngineKind.vieNeuV3Turbo:
        return entries;
      case LocalTtsEngineKind.viPocketV1:
        return <TtsAssetDescriptor>[
          viPocketModelEntryForPlatform(isMobile: isMobile),
          entries[1],
        ];
      case LocalTtsEngineKind.viPocketV2:
        return <TtsAssetDescriptor>[
          viPocketV2ModelEntryForPlatform(isMobile: isMobile),
          entries[1],
        ];
    }
  }

  static Uri resolveUri(
    TtsAssetDescriptor entry, {
    String? baseUrlOverride,
  }) {
    final raw = (baseUrlOverride ?? defaultBaseUrl).trim();
    if (raw.isEmpty) {
      return Uri.parse(entry.defaultUrl);
    }
    final normalized = raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
    return Uri.parse('$normalized/${entry.relativePath}');
  }
}

enum TtsAssetDownloadPhase {
  idle,
  downloading,
  verifying,
  ready,
  cancelled,
  error,
}

/// Manages cross-platform TTS asset root resolution and resumable, SHA-256
/// verified downloads for VieNeu-TTS v3 Turbo.
class TtsAssetManager extends ChangeNotifier {
  static const String userAgent = 'onas-audio-asset-fetcher/1.0';

  /// Creates the platform-appropriate [http.Client] for asset downloads:
  /// uses native Windows WinHTTP (Schannel TLS, Windows Certificate Store,
  /// system proxy) on Windows and the default Dart client elsewhere.
  static http.Client createDefaultHttpClient({bool? isWindowsOverride}) {
    if (isWindowsOverride ?? Platform.isWindows) {
      return WinHttpClient.defaultConfiguration();
    }
    return http.Client();
  }

  TtsAssetManager(
    this._speech, {
    Future<Directory> Function()? supportDirProvider,
    Future<Directory?> Function()? externalDirProvider,
    http.Client Function()? clientFactory,
    List<TtsAssetDescriptor>? entries,
    String? baseUrl,
    bool verifySha256 = true,
    this.maxDownloadRetries = 3,
    this.retryBaseDelay = const Duration(seconds: 1),
    this.maxRenameRetries = 5,
    this.renameRetryDelay = const Duration(milliseconds: 150),
    this.progressNotifyInterval = const Duration(milliseconds: 100),
    Future<void> Function(File partFile, String targetPath)? renameFileOverride,
  }) : _supportDirProvider =
           supportDirProvider ?? getApplicationSupportDirectory,
       _externalDirProvider =
           externalDirProvider ?? _defaultExternalDirProvider,
       _clientFactory = clientFactory ?? createDefaultHttpClient,
       _customEntries = entries,
       _baseUrl = (baseUrl != null && baseUrl.trim().isNotEmpty)
           ? baseUrl.trim()
           : TtsAssetManifest.defaultBaseUrl,
       _verifySha256 = verifySha256,
       _renameFileOverride = renameFileOverride;

  static Future<Directory?> _defaultExternalDirProvider() async {
    if (!Platform.isAndroid) return null;
    return getExternalStorageDirectory();
  }

  final SpeechEngineService _speech;
  final Future<Directory> Function() _supportDirProvider;
  final Future<Directory?> Function() _externalDirProvider;
  final http.Client Function() _clientFactory;
  final List<TtsAssetDescriptor>? _customEntries;
  final bool _verifySha256;
  final int maxDownloadRetries;
  final Duration retryBaseDelay;
  final int maxRenameRetries;
  final Duration renameRetryDelay;
  final Duration progressNotifyInterval;
  final Future<void> Function(File partFile, String targetPath)?
  _renameFileOverride;

  String _baseUrl;
  String? _resolvedRoot;
  AssetStatus? _assetStatus;
  TtsAssetDownloadPhase _phase = TtsAssetDownloadPhase.idle;
  int _downloadedBytes = 0;
  int _totalBytes = TtsAssetManifest.totalExpectedBytes;
  String _currentFileLabel = '';
  String? _errorMessage;
  bool _cancelRequested = false;
  http.Client? _activeClient;

  String get baseUrl => _baseUrl;
  String? get resolvedRoot => _resolvedRoot;
  AssetStatus? get assetStatus => _assetStatus;
  TtsAssetDownloadPhase get phase => _phase;
  int get downloadedBytes => _downloadedBytes;
  int get totalBytes => _totalBytes;
  String get currentFileLabel => _currentFileLabel;
  String? get errorMessage => _errorMessage;
  bool get isDownloading =>
      _phase == TtsAssetDownloadPhase.downloading ||
      _phase == TtsAssetDownloadPhase.verifying;
  bool get isReady => _assetStatus?.allReady ?? false;
  double get progress =>
      _totalBytes <= 0 ? 0.0 : (_downloadedBytes / _totalBytes).clamp(0.0, 1.0);

  void setBaseUrl(String url) {
    final trimmed = url.trim();
    if (trimmed == _baseUrl) return;
    _baseUrl = trimmed;
    notifyListeners();
  }

  /// Resolves the active TTS asset directory:
  /// 1. Explicit [customRoot] if non-empty.
  /// 2. Dev repository `defaultAssetRoot()` when it already contains valid assets.
  /// 3. Writable `<ApplicationSupportDirectory>/vieneu`.
  Future<String> resolveAssetRoot({String? customRoot}) async {
    final trimmed = customRoot?.trim() ?? '';
    if (trimmed.isNotEmpty) {
      _resolvedRoot = trimmed;
      return trimmed;
    }

    if (Platform.isAndroid) {
      Directory? extDir;
      try {
        extDir = await _externalDirProvider();
        if (extDir != null) {
          final extVi = p.join(extDir.path, 'vieneu');
          if (Directory(extVi).existsSync()) {
            _resolvedRoot = extVi;
            return extVi;
          }
        }
      } catch (_) {}
      try {
        final supportDir = await _supportDirProvider();
        final supportVi = p.join(supportDir.path, 'vieneu');
        if (Directory(supportVi).existsSync()) {
          _resolvedRoot = supportVi;
          return supportVi;
        }
      } catch (_) {}
      if (extDir != null) {
        final extVi = p.join(extDir.path, 'vieneu');
        _resolvedRoot = extVi;
        return extVi;
      }
    }

    String devRoot = '';
    try {
      devRoot = await _speech.defaultAssetRoot();
      if (devRoot.isNotEmpty) {
        final devStatus = await _speech.checkAssets(devRoot);
        if (devStatus.allReady) {
          _resolvedRoot = devRoot;
          _assetStatus = devStatus;
          _phase = TtsAssetDownloadPhase.ready;
          notifyListeners();
          return devRoot;
        }
      }
    } catch (_) {
      // Fall back to writable app support directory below.
    }

    try {
      final supportDir = await _supportDirProvider();
      final appRoot = p.join(supportDir.path, 'vieneu');
      _resolvedRoot = appRoot;
      return appRoot;
    } catch (_) {
      _resolvedRoot = devRoot;
      return devRoot;
    }
  }

  Future<AssetStatus> checkResolvedAssets({String? customRoot}) async {
    final root = await resolveAssetRoot(customRoot: customRoot);
    final status = await _speech.checkAssets(root);
    _assetStatus = status;
    if (!isDownloading) {
      _phase = status.allReady
          ? TtsAssetDownloadPhase.ready
          : TtsAssetDownloadPhase.idle;
    }
    notifyListeners();
    return status;
  }

  /// Resolves the shared local TTS asset root for [engine].
  Future<String> resolveAssetRootForEngine(
    LocalTtsEngineKind engine, {
    String? customRoot,
  }) => resolveAssetRoot(customRoot: customRoot);

  Future<AssetStatus> checkAssetsForEngine({
    required LocalTtsEngineKind engine,
    String voiceId = 'ngoc_huyen',
    String? customRoot,
  }) async {
    if (engine == LocalTtsEngineKind.vieNeuV3Turbo) {
      return checkResolvedAssets(customRoot: customRoot);
    }
    final root = await resolveAssetRootForEngine(engine, customRoot: customRoot);
    final status = await _speech.checkAssetsForEngine(
      assetRoot: root,
      engine: engine,
      voiceId: voiceId,
    );
    _assetStatus = status;
    if (!isDownloading) {
      _phase = status.allReady
          ? TtsAssetDownloadPhase.ready
          : TtsAssetDownloadPhase.idle;
    }
    notifyListeners();
    return status;
  }

  /// Downloads any missing local TTS files for [engine] into [targetRoot]
  /// (or [resolveAssetRoot]) with HTTP `Range` resume, `.part` atomic writes,
  /// and SHA-256 verification.
  Future<bool> downloadMissingAssets({
    LocalTtsEngineKind engine = LocalTtsEngineKind.vieNeuV3Turbo,
    String? targetRoot,
    String? baseUrlOverride,
  }) async {
    if (isDownloading) return false;

    final activeEntries =
        _customEntries ?? TtsAssetManifest.entriesForEngine(engine);
    final root = await resolveAssetRootForEngine(engine, customRoot: targetRoot);
    final urlBase = (baseUrlOverride ?? _baseUrl).trim();
    _cancelRequested = false;
    _errorMessage = null;
    _phase = TtsAssetDownloadPhase.downloading;
    _totalBytes = activeEntries.fold<int>(0, (sum, e) => sum + e.expectedBytes);
    _downloadedBytes = _computeExistingBytes(root, activeEntries);
    notifyListeners();

    final client = _clientFactory();
    _activeClient = client;
    try {
      var completedBytesBase = 0;
      for (final entry in activeEntries) {
        if (_cancelRequested) {
          _phase = TtsAssetDownloadPhase.cancelled;
          notifyListeners();
          return false;
        }

        final targetFile = File(p.joinAll([root, ...entry.relativePath.split('/')]));
        if (await targetFile.exists() &&
            await _isValidFile(targetFile, entry)) {
          completedBytesBase += await targetFile.length();
          _downloadedBytes = completedBytesBase;
          notifyListeners();
          continue;
        }

        _currentFileLabel = entry.label;
        notifyListeners();

        final ok = await _downloadSingleEntry(
          client: client,
          entry: entry,
          targetFile: targetFile,
          baseUrl: urlBase,
          completedBytesBase: completedBytesBase,
        );
        if (!ok) {
          return false;
        }
        completedBytesBase += await targetFile.length();
        _downloadedBytes = completedBytesBase;
        notifyListeners();
      }

      _phase = TtsAssetDownloadPhase.verifying;
      _currentFileLabel = '';
      notifyListeners();

      final status = engine == LocalTtsEngineKind.vieNeuV3Turbo
          ? await _speech.checkAssets(root)
          : await _speech.checkAssetsForEngine(
              assetRoot: root,
              engine: engine,
              voiceId: engine == LocalTtsEngineKind.viPocketV2
                  ? 'ngoc_huyen'
                  : 'vipocket_v1',
            );
      _assetStatus = status;
      if (status.allReady) {
        _phase = TtsAssetDownloadPhase.ready;
        notifyListeners();
        return true;
      }

      _phase = TtsAssetDownloadPhase.error;
      _errorMessage = 'Downloaded assets failed engine validation.';
      notifyListeners();
      return false;
    } catch (e) {
      if (_cancelRequested) {
        _phase = TtsAssetDownloadPhase.cancelled;
      } else {
        _phase = TtsAssetDownloadPhase.error;
        _errorMessage = e.toString();
      }
      notifyListeners();
      return false;
    } finally {
      _activeClient = null;
      client.close();
    }
  }

  void cancelDownload() {
    if (!isDownloading) return;
    _cancelRequested = true;
    _activeClient?.close();
    _phase = TtsAssetDownloadPhase.cancelled;
    notifyListeners();
  }

  Future<void> deleteDownloadedAssets({
    LocalTtsEngineKind? engine,
    String? targetRoot,
    bool? isMobile,
  }) async {
    if (isDownloading) {
      cancelDownload();
    }
    final root = await resolveAssetRoot(customRoot: targetRoot);
    final modelEntry = switch (engine) {
      LocalTtsEngineKind.viPocketV1 =>
        TtsAssetManifest.viPocketModelEntryForPlatform(isMobile: isMobile),
      LocalTtsEngineKind.viPocketV2 =>
        TtsAssetManifest.viPocketV2ModelEntryForPlatform(isMobile: isMobile),
      _ => null,
    };
    if (modelEntry != null) {
      final modelFile = File(
        p.joinAll([root, ...modelEntry.relativePath.split('/')]),
      );
      if (await modelFile.exists()) {
        await modelFile.delete();
      }
    } else {
      for (final subdir in const ['models', 'g2p', 'voices']) {
        final dir = Directory(p.join(root, subdir));
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      }
    }
    _downloadedBytes = 0;
    _errorMessage = null;
    if (engine != null) {
      await checkAssetsForEngine(
        engine: engine,
        voiceId: engine == LocalTtsEngineKind.viPocketV1
            ? 'vipocket_v1'
            : 'ngoc_huyen',
        customRoot: root,
      );
    } else {
      await checkResolvedAssets(customRoot: root);
    }
  }

  int _computeExistingBytes(String root, List<TtsAssetDescriptor> entries) {
    var total = 0;
    for (final entry in entries) {
      final f = File(p.joinAll([root, ...entry.relativePath.split('/')]));
      if (f.existsSync()) {
        total += f.lengthSync();
      } else {
        final part = File('${f.path}.part');
        if (part.existsSync()) {
          total += part.lengthSync();
        }
      }
    }
    return total;
  }

  Future<bool> _isValidFile(File file, TtsAssetDescriptor entry) async {
    final len = await file.length();
    if (len <= 0) return false;
    if (_verifySha256 && entry.sha256.isNotEmpty) {
      final digest = await sha256.bind(file.openRead()).first;
      return digest.toString().toLowerCase() == entry.sha256.toLowerCase();
    }
    return len == entry.expectedBytes || entry.expectedBytes <= 0;
  }

  Future<bool> _downloadSingleEntry({
    required http.Client client,
    required TtsAssetDescriptor entry,
    required File targetFile,
    required String baseUrl,
    required int completedBytesBase,
  }) async {
    await targetFile.parent.create(recursive: true);
    final partFile = File('${targetFile.path}.part');

    final uri = TtsAssetManifest.resolveUri(entry, baseUrlOverride: baseUrl);
    if (uri.path.endsWith('voices_v3_turbo.json')) {
      return _extractVoiceFromJson(
        client: client,
        uri: uri,
        entry: entry,
        targetFile: targetFile,
        partFile: partFile,
        completedBytesBase: completedBytesBase,
      );
    }

    for (var attempt = 0; attempt <= maxDownloadRetries; attempt++) {
      if (_cancelRequested) {
        _phase = TtsAssetDownloadPhase.cancelled;
        notifyListeners();
        return false;
      }
      if (attempt > 0 && retryBaseDelay > Duration.zero) {
        await Future<void>.delayed(retryBaseDelay * attempt);
        if (_cancelRequested) {
          _phase = TtsAssetDownloadPhase.cancelled;
          notifyListeners();
          return false;
        }
      }

      var existingLen = await partFile.exists() ? await partFile.length() : 0;
      var retryFromScratchAfterVerify = false;

      try {
        final req = http.Request('GET', uri);
        req.headers['User-Agent'] = userAgent;
        if (existingLen > 0) {
          req.headers['Range'] = 'bytes=$existingLen-';
        }

        final response = await client.send(req);
        if (response.statusCode == 416 && existingLen > 0) {
          retryFromScratchAfterVerify = true;
        } else if (response.statusCode != 200 && response.statusCode != 206) {
          throw _RetryableHttpStatusException(
            response.statusCode,
            'HTTP ${response.statusCode} downloading ${entry.relativePath}',
            uri: uri,
          );
        }

        if (response.statusCode != 416) {
          final append = response.statusCode == 206 && existingLen > 0;
          if (!append) {
            existingLen = 0;
          }
          final sink = partFile.openWrite(
            mode: append ? FileMode.append : FileMode.writeOnly,
          );
          var written = existingLen;
          final notifyWatch = Stopwatch()..start();
          try {
            await for (final chunk in response.stream) {
              if (_cancelRequested) {
                _phase = TtsAssetDownloadPhase.cancelled;
                notifyListeners();
                return false;
              }
              sink.add(chunk);
              written += chunk.length;
              _downloadedBytes = completedBytesBase + written;
              if (progressNotifyInterval <= Duration.zero ||
                  notifyWatch.elapsed >= progressNotifyInterval) {
                notifyWatch.reset();
                notifyListeners();
              }
            }
            await sink.flush();
            _downloadedBytes = completedBytesBase + written;
            notifyListeners();
          } finally {
            await sink.close();
          }
        }
      } catch (e) {
        if (_cancelRequested) {
          _phase = TtsAssetDownloadPhase.cancelled;
          notifyListeners();
          return false;
        }
        if (_isRetryableDownloadError(e) && attempt < maxDownloadRetries) {
          continue;
        }
        rethrow;
      }

      _phase = TtsAssetDownloadPhase.verifying;
      notifyListeners();

      if (_verifySha256 && entry.sha256.isNotEmpty) {
        final digest = await sha256.bind(partFile.openRead()).first;
        if (digest.toString().toLowerCase() != entry.sha256.toLowerCase()) {
          await partFile.delete();
          if (retryFromScratchAfterVerify && attempt < maxDownloadRetries) {
            _phase = TtsAssetDownloadPhase.downloading;
            notifyListeners();
            continue;
          }
          throw StateError(
            'SHA-256 mismatch for ${entry.relativePath} '
            '(expected ${entry.sha256}, got $digest)',
          );
        }
      }

      await _renameWithRetry(partFile, targetFile);
      _phase = TtsAssetDownloadPhase.downloading;
      return true;
    }

    throw StateError('Exceeded download retries for ${entry.relativePath}');
  }

  bool _isRetryableDownloadError(Object error) {
    if (error is _RetryableHttpStatusException) {
      return error.statusCode >= 500 && error.statusCode < 600;
    }
    if (error is SocketException || error is http.ClientException) {
      return true;
    }
    if (error is WinHttpException) {
      return error.errorCode != 12175; // ERROR_WINHTTP_SECURE_FAILURE
    }
    return error is HttpException;
  }

  Future<void> _renameWithRetry(File partFile, File targetFile) async {
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    for (var attempt = 0; attempt <= maxRenameRetries; attempt++) {
      try {
        if (_renameFileOverride != null) {
          await _renameFileOverride(partFile, targetFile.path);
        } else {
          await partFile.rename(targetFile.path);
        }
        return;
      } on FileSystemException {
        if (attempt >= maxRenameRetries) rethrow;
        if (renameRetryDelay > Duration.zero) {
          await Future<void>.delayed(renameRetryDelay);
        }
      }
    }
  }

  Map<String, dynamic>? _cachedVoicesJson;

  Future<bool> _extractVoiceFromJson({
    required http.Client client,
    required Uri uri,
    required TtsAssetDescriptor entry,
    required File targetFile,
    required File partFile,
    required int completedBytesBase,
  }) async {
    if (_cachedVoicesJson == null) {
      for (var attempt = 0; attempt <= maxDownloadRetries; attempt++) {
        if (attempt > 0 && retryBaseDelay > Duration.zero) {
          await Future<void>.delayed(retryBaseDelay * attempt);
        }
        try {
          final resp = await client.get(
            uri,
            headers: const {'User-Agent': userAgent},
          );
          if (resp.statusCode != 200) {
            throw _RetryableHttpStatusException(
              resp.statusCode,
              'HTTP ${resp.statusCode} downloading ${entry.relativePath}',
              uri: uri,
            );
          }
          _cachedVoicesJson =
              jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
          break;
        } catch (e) {
          if (_isRetryableDownloadError(e) && attempt < maxDownloadRetries) {
            continue;
          }
          rethrow;
        }
      }
    }

    final presets = _cachedVoicesJson!['presets'] as Map<String, dynamic>?;
    final preset =
        presets?[TtsAssetManifest.voicePresetKey] as Map<String, dynamic>?;
    if (preset == null) {
      throw StateError(
        'Voice preset "${TtsAssetManifest.voicePresetKey}" not found in $uri',
      );
    }

    final String content;
    if (entry.id == 'speaker_emb') {
      final emb = (preset['speaker_emb'] as List<dynamic>)
          .map((v) => (v as num).toDouble().toStringAsFixed(8))
          .join(',');
      content = '$emb\n';
    } else if (entry.id == 'ref_codes') {
      final codes = (preset['codes'] as List<dynamic>)
          .map(
            (row) => (row as List<dynamic>)
                .map((c) => (c as num).toInt().toString())
                .join(' '),
          )
          .join('\n');
      content = '$codes\n';
    } else {
      throw StateError('Unsupported JSON-extracted asset id: ${entry.id}');
    }

    final bytes = utf8.encode(content);
    await partFile.writeAsBytes(bytes, flush: true);
    _downloadedBytes = completedBytesBase + bytes.length;
    notifyListeners();

    if (_verifySha256 && entry.sha256.isNotEmpty) {
      final digest = sha256.convert(bytes);
      if (digest.toString().toLowerCase() != entry.sha256.toLowerCase()) {
        await partFile.delete();
        throw StateError(
          'SHA-256 mismatch for ${entry.relativePath} '
          '(expected ${entry.sha256}, got $digest)',
        );
      }
    }

    await _renameWithRetry(partFile, targetFile);
    return true;
  }
}

class _RetryableHttpStatusException extends HttpException {
  _RetryableHttpStatusException(this.statusCode, super.message, {super.uri});

  final int statusCode;
}
