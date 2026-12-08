import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show VoidCallback, immutable;
import 'package:http/http.dart' as http;
import 'package:win_http/win_http.dart';

/// Active TTS synthesis provider mode persisted in `AppSettings`.
enum TtsProviderMode {
  local('Offline (Local)'),
  remoteOpenAi('Online (OpenAI API)');

  const TtsProviderMode(this.label);
  final String label;
}

/// Supported sample rates (Hz) for OpenAI-compatible raw PCM streaming.
const List<int> kRemoteTtsSampleRates = <int>[16000, 22050, 24000, 44100, 48000];

/// Voice metadata discovered from `/v1/audio/voices` or `/v1/voices`.
@immutable
class RemoteVoiceOption {
  const RemoteVoiceOption({
    required this.id,
    this.name,
    this.label,
  });

  final String id;
  final String? name;
  final String? label;

  /// Human-friendly label prioritizing `label` -> `name` -> `id`.
  String get displayLabel {
    final l = label?.trim();
    if (l != null && l.isNotEmpty) return l;
    final n = name?.trim();
    if (n != null && n.isNotEmpty) return n;
    return id;
  }

  /// Short title prioritizing `name` -> `id`.
  String get shortName {
    final n = name?.trim();
    if (n != null && n.isNotEmpty) return n;
    return id;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    if (name != null) 'name': name,
    if (label != null) 'label': label,
  };

  factory RemoteVoiceOption.fromJson(Object? raw) {
    if (raw is String) {
      final trimmed = raw.trim();
      return RemoteVoiceOption(id: trimmed, name: trimmed);
    }
    if (raw is Map) {
      final map = raw.cast<String, dynamic>();
      final rawId =
          (map['id'] ?? map['voice_id'] ?? map['name'] ?? '').toString().trim();
      final rawName = map['name']?.toString().trim();
      final rawLabel = map['label']?.toString().trim();
      return RemoteVoiceOption(
        id: rawId,
        name: (rawName != null && rawName.isNotEmpty) ? rawName : null,
        label: (rawLabel != null && rawLabel.isNotEmpty) ? rawLabel : null,
      );
    }
    return const RemoteVoiceOption(id: '');
  }

  static List<RemoteVoiceOption> listFromJsonString(String raw) {
    if (raw.trim().isEmpty) return const <RemoteVoiceOption>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <RemoteVoiceOption>[];
      return decoded
          .map(RemoteVoiceOption.fromJson)
          .where((v) => v.id.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const <RemoteVoiceOption>[];
    }
  }

  static String listToJsonString(List<RemoteVoiceOption> voices) {
    return jsonEncode(voices.map((v) => v.toJson()).toList(growable: false));
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RemoteVoiceOption &&
          id == other.id &&
          name == other.name &&
          label == other.label;

  @override
  int get hashCode => Object.hash(id, name, label);
}

/// Resolved OpenAI-compatible HTTP endpoints derived from a user-supplied Base URL.
@immutable
class OpenAiEndpointUrls {
  const OpenAiEndpointUrls({
    required this.normalizedRoot,
    required this.modelsUri,
    required this.primaryVoicesUri,
    required this.fallbackVoicesUri,
    required this.primarySpeechUri,
    required this.fallbackSpeechUri,
  });

  final String normalizedRoot;
  final Uri modelsUri;
  final Uri primaryVoicesUri;
  final Uri fallbackVoicesUri;
  final Uri primarySpeechUri;
  final Uri fallbackSpeechUri;

  /// Normalizes `https://api.example.com`, `https://api.example.com/v1`,
  /// `.../v1/audio/speech`, or `.../v1/speech` into concrete endpoint URIs.
  static OpenAiEndpointUrls? tryResolve(String rawBaseUrl) {
    var trimmed = rawBaseUrl.trim();
    if (trimmed.isEmpty) return null;
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (trimmed.isEmpty) return null;

    var root = trimmed;
    var preferShortSpeechPath = false;

    if (root.toLowerCase().endsWith('/v1/audio/speech')) {
      root = root.substring(0, root.length - '/v1/audio/speech'.length);
    } else if (root.toLowerCase().endsWith('/v1/speech')) {
      root = root.substring(0, root.length - '/v1/speech'.length);
      preferShortSpeechPath = true;
    } else if (root.toLowerCase().endsWith('/v1')) {
      root = root.substring(0, root.length - '/v1'.length);
    }

    while (root.endsWith('/')) {
      root = root.substring(0, root.length - 1);
    }
    if (root.isEmpty) return null;

    final parsedRoot = Uri.tryParse(root);
    if (parsedRoot == null || !parsedRoot.hasScheme || parsedRoot.host.isEmpty) {
      return null;
    }

    final audioSpeechUri = Uri.parse('$root/v1/audio/speech');
    final shortSpeechUri = Uri.parse('$root/v1/speech');

    return OpenAiEndpointUrls(
      normalizedRoot: root,
      modelsUri: Uri.parse('$root/v1/models'),
      primaryVoicesUri: Uri.parse('$root/v1/audio/voices'),
      fallbackVoicesUri: Uri.parse('$root/v1/voices'),
      primarySpeechUri: preferShortSpeechPath ? shortSpeechUri : audioSpeechUri,
      fallbackSpeechUri: preferShortSpeechPath ? audioSpeechUri : shortSpeechUri,
    );
  }
}

/// Persisted configuration for OpenAI-compatible remote TTS streaming.
@immutable
class RemoteTtsConfig {
  const RemoteTtsConfig({
    this.baseUrl = '',
    this.apiKey = '',
    this.model = '',
    this.voice = '',
    this.sampleRate = 24000,
    this.cachedModels = const <String>[],
    this.cachedVoices = const <RemoteVoiceOption>[],
  });

  final String baseUrl;
  final String apiKey;
  final String model;
  final String voice;
  final int sampleRate;
  final List<String> cachedModels;
  final List<RemoteVoiceOption> cachedVoices;

  bool get isConfigured =>
      OpenAiEndpointUrls.tryResolve(baseUrl) != null && model.trim().isNotEmpty;

  String get effectiveVoice => voice.trim().isNotEmpty ? voice.trim() : 'default';

  String get namespacedVoiceId => namespaceVoiceId(
    baseUrl: baseUrl,
    model: model,
    voice: effectiveVoice,
  );

  /// Builds a collision-free cache `voiceId` scoped to endpoint, model, and voice.
  static String namespaceVoiceId({
    required String baseUrl,
    required String model,
    required String voice,
  }) {
    final resolved = OpenAiEndpointUrls.tryResolve(baseUrl);
    final root = resolved?.normalizedRoot ?? baseUrl.trim().toLowerCase();
    final digest = sha256.convert(utf8.encode(root)).toString().substring(0, 8);
    final safeModel = model.trim().isEmpty ? 'default' : model.trim();
    final safeVoice = voice.trim().isEmpty ? 'default' : voice.trim();
    return 'remote:$digest:$safeModel:$safeVoice';
  }

  RemoteTtsConfig copyWith({
    String? baseUrl,
    String? apiKey,
    String? model,
    String? voice,
    int? sampleRate,
    List<String>? cachedModels,
    List<RemoteVoiceOption>? cachedVoices,
  }) {
    return RemoteTtsConfig(
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
      voice: voice ?? this.voice,
      sampleRate: sampleRate ?? this.sampleRate,
      cachedModels: cachedModels ?? this.cachedModels,
      cachedVoices: cachedVoices ?? this.cachedVoices,
    );
  }
}

/// Discovery result from `/v1/audio/voices` or `/v1/voices`.
@immutable
class RemoteVoiceCatalog {
  const RemoteVoiceCatalog({
    required this.voices,
    this.defaultVoiceId,
  });

  final List<RemoteVoiceOption> voices;
  final String? defaultVoiceId;
}

/// Active streamed PCM audio response from `/v1/audio/speech` or `/v1/speech`.
class RemoteSpeechStream {
  const RemoteSpeechStream({
    required this.pcmChunks,
    required this.sampleRate,
    required this.channels,
    required this.cancel,
  });

  final Stream<Uint8List> pcmChunks;
  final int sampleRate;
  final int channels;
  final VoidCallback cancel;
}

/// General error thrown by [OpenAiRemoteTtsClient].
class RemoteTtsException implements Exception {
  const RemoteTtsException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => statusCode != null
      ? 'RemoteTtsException($statusCode): $message'
      : 'RemoteTtsException: $message';
}

/// Thrown when the remote TTS endpoint rejects authentication (`401`/`403`).
class RemoteTtsAuthException extends RemoteTtsException {
  const RemoteTtsAuthException(super.message, {super.statusCode});
}

/// Cross-platform OpenAI-compatible TTS HTTP client supporting `/v1/models`,
/// `/v1/audio/voices` (`/v1/voices` fallback), and raw `s16le` PCM streaming
/// from `/v1/audio/speech` (`/v1/speech` fallback).
class OpenAiRemoteTtsClient {
  static const String userAgent = 'onas-audio-remote-tts/1.0';

  OpenAiRemoteTtsClient({
    http.Client Function()? clientFactory,
    this.requestTimeout = const Duration(seconds: 45),
  }) : _clientFactory = clientFactory ?? createDefaultHttpClient;

  final http.Client Function() _clientFactory;
  final Duration requestTimeout;

  /// Uses native Windows WinHTTP (Schannel TLS + system proxy) on Windows
  /// and standard `http.Client` elsewhere.
  static http.Client createDefaultHttpClient({bool? isWindowsOverride}) {
    if (isWindowsOverride ?? Platform.isWindows) {
      return WinHttpClient.defaultConfiguration();
    }
    return http.Client();
  }

  Map<String, String> _headers(RemoteTtsConfig config, {bool jsonBody = false}) {
    final headers = <String, String>{
      'User-Agent': userAgent,
      'Accept': jsonBody ? 'audio/pcm, application/octet-stream, */*' : 'application/json',
    };
    if (jsonBody) {
      headers['Content-Type'] = 'application/json';
    }
    final key = config.apiKey.trim();
    if (key.isNotEmpty) {
      headers['Authorization'] = 'Bearer $key';
    }
    return headers;
  }

  /// Queries `GET /v1/models` and extracts available model identifiers.
  Future<List<String>> fetchModels(RemoteTtsConfig config) async {
    final endpoints = _requireEndpoints(config);
    final client = _clientFactory();
    try {
      final response = await client
          .get(endpoints.modelsUri, headers: _headers(config))
          .timeout(requestTimeout);
      final bodyText = utf8.decode(response.bodyBytes, allowMalformed: true);
      _throwIfErrorStatus(response.statusCode, bodyText, 'tải danh sách model');
      final decoded = jsonDecode(bodyText);
      return _parseModelsPayload(decoded);
    } on TimeoutException {
      throw const RemoteTtsException('Hết thời gian kết nối tới endpoint /v1/models.');
    } on RemoteTtsException {
      rethrow;
    } catch (err) {
      throw RemoteTtsException('Không thể kết nối tới endpoint models: $err');
    } finally {
      client.close();
    }
  }

  /// Queries `GET /v1/audio/voices` (falling back to `GET /v1/voices` on 404/405).
  Future<RemoteVoiceCatalog> fetchVoices(RemoteTtsConfig config) async {
    final endpoints = _requireEndpoints(config);
    final client = _clientFactory();
    try {
      var response = await client
          .get(endpoints.primaryVoicesUri, headers: _headers(config))
          .timeout(requestTimeout);
      if (response.statusCode == 404 || response.statusCode == 405) {
        response = await client
            .get(endpoints.fallbackVoicesUri, headers: _headers(config))
            .timeout(requestTimeout);
      }
      final bodyText = utf8.decode(response.bodyBytes, allowMalformed: true);
      _throwIfErrorStatus(response.statusCode, bodyText, 'tải danh sách giọng đọc');
      final decoded = jsonDecode(bodyText);
      return _parseVoicesPayload(decoded);
    } on TimeoutException {
      throw const RemoteTtsException('Hết thời gian kết nối tới endpoint voices.');
    } on RemoteTtsException {
      rethrow;
    } catch (err) {
      throw RemoteTtsException('Không thể kết nối tới endpoint voices: $err');
    } finally {
      client.close();
    }
  }

  /// Streams raw `s16le` mono PCM chunks from `POST /v1/audio/speech` (falling
  /// back to `POST /v1/speech` on 404/405).
  Future<RemoteSpeechStream> streamSpeechPcm({
    required RemoteTtsConfig config,
    required String text,
  }) async {
    final endpoints = _requireEndpoints(config);
    if (config.model.trim().isEmpty) {
      throw const RemoteTtsException('Chưa chọn model TTS.');
    }

    final payloadMap = <String, dynamic>{
      'model': config.model.trim(),
      'input': text,
      if (config.voice.trim().isNotEmpty) 'voice': config.voice.trim(),
      'response_format': 'pcm',
      'stream': true,
      'stream_format': 'audio',
      'speed': 1.0,
      if (config.sampleRate != 24000) 'sample_rate': config.sampleRate,
    };
    final bodyJson = jsonEncode(payloadMap);
    final headers = _headers(config, jsonBody: true);

    var client = _clientFactory();
    http.StreamedResponse response;
    try {
      response = await _sendSpeechRequest(
        client: client,
        uri: endpoints.primarySpeechUri,
        headers: headers,
        bodyJson: bodyJson,
      );
      if (response.statusCode == 404 || response.statusCode == 405) {
        await response.stream.drain<void>().catchError((_) {});
        client.close();
        client = _clientFactory();
        response = await _sendSpeechRequest(
          client: client,
          uri: endpoints.fallbackSpeechUri,
          headers: headers,
          bodyJson: bodyJson,
        );
      }
    } on TimeoutException {
      client.close();
      throw const RemoteTtsException('Hết thời gian chờ phản hồi từ server TTS.');
    } catch (err) {
      client.close();
      if (err is RemoteTtsException) rethrow;
      throw RemoteTtsException('Lỗi kết nối tới server TTS: $err');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      var bodyText = '';
      try {
        final rawBytes = await response.stream.toBytes();
        bodyText = utf8.decode(rawBytes, allowMalformed: true);
      } catch (_) {}
      client.close();
      _throwIfErrorStatus(response.statusCode, bodyText, 'tổng hợp giọng nói');
    }

    final sampleRate = _resolveSampleRate(
      response.headers,
      fallbackSampleRate: config.sampleRate,
    );

    var cancelled = false;
    var closed = false;
    void closeClient() {
      if (!closed) {
        closed = true;
        client.close();
      }
    }

    late final StreamController<Uint8List> outController;
    StreamSubscription<List<int>>? sourceSub;

    void cancelStream() {
      if (cancelled) return;
      cancelled = true;
      unawaited(sourceSub?.cancel());
      closeClient();
      if (!outController.isClosed) {
        unawaited(outController.close());
      }
    }

    int? oddRemainder;
    outController = StreamController<Uint8List>(
      onCancel: cancelStream,
    );

    sourceSub = response.stream.listen(
      (rawChunk) {
        if (cancelled || outController.isClosed || rawChunk.isEmpty) return;
        final aligned = _alignChunkPairBytes(rawChunk, oddRemainder);
        oddRemainder = aligned.nextRemainder;
        if (aligned.bytes.isNotEmpty) {
          outController.add(aligned.bytes);
        }
      },
      onError: (Object error, StackTrace st) {
        closeClient();
        if (!cancelled && !outController.isClosed) {
          outController.addError(error, st);
          unawaited(outController.close());
        }
      },
      onDone: () {
        closeClient();
        if (!outController.isClosed) {
          unawaited(outController.close());
        }
      },
      cancelOnError: true,
    );

    return RemoteSpeechStream(
      pcmChunks: outController.stream,
      sampleRate: sampleRate,
      channels: 1,
      cancel: cancelStream,
    );
  }

  Future<http.StreamedResponse> _sendSpeechRequest({
    required http.Client client,
    required Uri uri,
    required Map<String, String> headers,
    required String bodyJson,
  }) {
    final request = http.Request('POST', uri)
      ..headers.addAll(headers)
      ..body = bodyJson;
    return client.send(request).timeout(requestTimeout);
  }

  OpenAiEndpointUrls _requireEndpoints(RemoteTtsConfig config) {
    final resolved = OpenAiEndpointUrls.tryResolve(config.baseUrl);
    if (resolved == null) {
      throw const RemoteTtsException('URL endpoint không hợp lệ.');
    }
    return resolved;
  }

  void _throwIfErrorStatus(int statusCode, String body, String actionLabel) {
    if (statusCode >= 200 && statusCode < 300) return;
    final detail = _extractErrorDetail(body);
    if (statusCode == 401 || statusCode == 403) {
      throw RemoteTtsAuthException(
        detail.isNotEmpty
            ? 'Xác thực API Key thất bại ($statusCode): $detail'
            : 'Xác thực API Key thất bại (HTTP $statusCode).',
        statusCode: statusCode,
      );
    }
    throw RemoteTtsException(
      detail.isNotEmpty
          ? 'Lỗi $actionLabel (HTTP $statusCode): $detail'
          : 'Lỗi $actionLabel (HTTP $statusCode).',
      statusCode: statusCode,
    );
  }

  static String _extractErrorDetail(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return '';
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        final err = decoded['error'];
        if (err is Map && err['message'] != null) {
          return err['message'].toString();
        }
        if (decoded['detail'] != null) {
          return decoded['detail'].toString();
        }
        if (decoded['message'] != null) {
          return decoded['message'].toString();
        }
      }
    } catch (_) {}
    return trimmed.length > 180 ? trimmed.substring(0, 180) : trimmed;
  }

  static List<String> _parseModelsPayload(Object? decoded) {
    final rawList = switch (decoded) {
      Map m when m['data'] is List => m['data'] as List,
      Map m when m['models'] is List => m['models'] as List,
      List l => l,
      _ => const <Object?>[],
    };
    final result = <String>[];
    for (final item in rawList) {
      if (item is String && item.trim().isNotEmpty) {
        result.add(item.trim());
      } else if (item is Map) {
        final id = (item['id'] ?? item['name'] ?? '').toString().trim();
        if (id.isNotEmpty) result.add(id);
      }
    }
    return result;
  }

  static RemoteVoiceCatalog _parseVoicesPayload(Object? decoded) {
    String? defaultVoiceId;
    List<Object?> rawList = const <Object?>[];

    if (decoded is Map) {
      final def = decoded['default']?.toString().trim();
      if (def != null && def.isNotEmpty) {
        defaultVoiceId = def;
      }
      if (decoded['voices'] is List) {
        rawList = decoded['voices'] as List<Object?>;
      } else if (decoded['data'] is List) {
        rawList = decoded['data'] as List<Object?>;
      }
    } else if (decoded is List) {
      rawList = decoded;
    }

    final voices = rawList
        .map(RemoteVoiceOption.fromJson)
        .where((v) => v.id.isNotEmpty)
        .toList(growable: false);
    return RemoteVoiceCatalog(voices: voices, defaultVoiceId: defaultVoiceId);
  }

  static int _resolveSampleRate(
    Map<String, String> headers, {
    required int fallbackSampleRate,
  }) {
    for (final entry in headers.entries) {
      final k = entry.key.toLowerCase();
      if (k == 'x-sample-rate' || k == 'x-audio-sample-rate') {
        final parsed = int.tryParse(entry.value.trim());
        if (parsed != null && parsed >= 8000) return parsed;
      }
      if (k == 'content-type') {
        final match = RegExp(r'rate=(\d+)').firstMatch(entry.value.toLowerCase());
        if (match != null) {
          final parsed = int.tryParse(match.group(1)!);
          if (parsed != null && parsed >= 8000) return parsed;
        }
      }
    }
    return fallbackSampleRate >= 8000 ? fallbackSampleRate : 24000;
  }

  /// Aligns raw byte chunks to 2-byte (`s16le`) sample boundaries, carrying over
  /// any trailing odd byte to the next chunk.
  static ({Uint8List bytes, int? nextRemainder}) _alignChunkPairBytes(
    List<int> chunk,
    int? pendingByte,
  ) {
    final total = (pendingByte != null ? 1 : 0) + chunk.length;
    if (total < 2) {
      return (
        bytes: Uint8List(0),
        nextRemainder: pendingByte ?? (chunk.isNotEmpty ? chunk.first : null),
      );
    }

    final hasOdd = total.isOdd;
    final emitLen = hasOdd ? total - 1 : total;
    final out = Uint8List(emitLen);
    var offset = 0;

    if (pendingByte != null) {
      out[0] = pendingByte;
      offset = 1;
    }

    final copyFromChunk = emitLen - offset;
    out.setRange(offset, emitLen, chunk, 0);

    final nextRem = hasOdd ? chunk[copyFromChunk] : null;
    return (bytes: out, nextRemainder: nextRem);
  }
}
