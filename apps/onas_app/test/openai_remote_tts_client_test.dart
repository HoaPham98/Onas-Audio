import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:onas_app/services/openai_remote_tts_client.dart';

class _StreamingFakeClient extends http.BaseClient {
  _StreamingFakeClient(this.handler);

  final Future<http.StreamedResponse> Function(
    http.BaseRequest request,
    _StreamingFakeClient client,
  )
  handler;

  bool closed = false;
  final List<http.BaseRequest> requests = <http.BaseRequest>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    requests.add(request);
    return handler(request, this);
  }

  @override
  void close() {
    closed = true;
    super.close();
  }
}

void main() {
  group('OpenAiEndpointUrls.tryResolve', () {
    test('normalizes root, /v1, /v1/audio/speech, and /v1/speech variants', () {
      final fromRoot = OpenAiEndpointUrls.tryResolve('https://api.example.com')!;
      expect(fromRoot.normalizedRoot, 'https://api.example.com');
      expect(fromRoot.modelsUri.toString(), 'https://api.example.com/v1/models');
      expect(
        fromRoot.primaryVoicesUri.toString(),
        'https://api.example.com/v1/audio/voices',
      );
      expect(
        fromRoot.fallbackVoicesUri.toString(),
        'https://api.example.com/v1/voices',
      );
      expect(
        fromRoot.primarySpeechUri.toString(),
        'https://api.example.com/v1/audio/speech',
      );
      expect(
        fromRoot.fallbackSpeechUri.toString(),
        'https://api.example.com/v1/speech',
      );

      final fromV1 = OpenAiEndpointUrls.tryResolve('https://api.example.com/v1/')!;
      expect(fromV1.normalizedRoot, 'https://api.example.com');
      expect(
        fromV1.primarySpeechUri.toString(),
        'https://api.example.com/v1/audio/speech',
      );

      final fromAudioSpeech = OpenAiEndpointUrls.tryResolve(
        'https://api.example.com/v1/audio/speech',
      )!;
      expect(fromAudioSpeech.normalizedRoot, 'https://api.example.com');
      expect(
        fromAudioSpeech.modelsUri.toString(),
        'https://api.example.com/v1/models',
      );

      final fromShortSpeech = OpenAiEndpointUrls.tryResolve(
        'https://api.example.com/v1/speech/',
      )!;
      expect(fromShortSpeech.normalizedRoot, 'https://api.example.com');
      expect(
        fromShortSpeech.primarySpeechUri.toString(),
        'https://api.example.com/v1/speech',
      );
      expect(
        fromShortSpeech.fallbackSpeechUri.toString(),
        'https://api.example.com/v1/audio/speech',
      );
    });
  });

  group('OpenAiRemoteTtsClient discovery', () {
    test('fetches models and voices with Bearer auth and /v1/voices fallback', () async {
      final seenRequests = <http.Request>[];
      final client = OpenAiRemoteTtsClient(
        clientFactory: () => MockClient((req) async {
          seenRequests.add(req);
          if (req.url.path == '/v1/models') {
            return http.Response(
              jsonEncode({
                'object': 'list',
                'data': [
                  {'id': 'vieneu-v3-turbo'},
                  {'id': 'tts-1'},
                ],
              }),
              200,
            );
          }
          if (req.url.path == '/v1/audio/voices') {
            return http.Response('Not Found', 404);
          }
          if (req.url.path == '/v1/voices') {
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
                    'minh_quan_pro',
                  ],
                }),
              ),
              200,
              headers: const {'content-type': 'application/json'},
            );
          }
          return http.Response('unexpected', 500);
        }),
      );

      const cfg = RemoteTtsConfig(
        baseUrl: 'https://api.example.com',
        apiKey: 'test-api-key',
        model: 'vieneu-v3-turbo',
      );

      final models = await client.fetchModels(cfg);
      expect(models, ['vieneu-v3-turbo', 'tts-1']);
      expect(seenRequests.first.headers['Authorization'], 'Bearer test-api-key');

      final catalog = await client.fetchVoices(cfg);
      expect(catalog.defaultVoiceId, 'ngoc_huyen');
      expect(catalog.voices, const [
        RemoteVoiceOption(
          id: 'ngoc_huyen',
          name: 'Ngọc Huyền',
          label: 'Ngọc Huyền — Nữ · Bắc',
        ),
        RemoteVoiceOption(id: 'minh_quan_pro', name: 'minh_quan_pro'),
      ]);
    });

    test('omits Authorization header when apiKey is empty and throws RemoteTtsAuthException on 401', () async {
      http.Request? captured;
      final noAuthClient = OpenAiRemoteTtsClient(
        clientFactory: () => MockClient((req) async {
          captured = req;
          return http.Response(jsonEncode({'data': ['model-a']}), 200);
        }),
      );

      final models = await noAuthClient.fetchModels(
        const RemoteTtsConfig(baseUrl: 'https://api.example.com', apiKey: ''),
      );
      expect(models, ['model-a']);
      expect(captured?.headers.containsKey('Authorization'), isFalse);

      final authFailClient = OpenAiRemoteTtsClient(
        clientFactory: () => MockClient(
          (_) async => http.Response(
            jsonEncode({'detail': 'Invalid token'}),
            401,
          ),
        ),
      );
      await expectLater(
        () => authFailClient.fetchModels(
          const RemoteTtsConfig(
            baseUrl: 'https://api.example.com',
            apiKey: 'bad-key',
          ),
        ),
        throwsA(isA<RemoteTtsAuthException>()),
      );
    });
  });

  group('OpenAiRemoteTtsClient streaming PCM', () {
    test('omits sample_rate at 24000, respects X-Sample-Rate, falls back to /v1/speech, and aligns odd chunks', () async {
      final bodies = <Map<String, dynamic>>[];
      final paths = <String>[];

      final client = OpenAiRemoteTtsClient(
        clientFactory: () => _StreamingFakeClient((req, _) async {
          paths.add(req.url.path);
          final bodyBytes = await req.finalize().toBytes();
          bodies.add(
            jsonDecode(utf8.decode(bodyBytes)) as Map<String, dynamic>,
          );

          if (req.url.path == '/v1/audio/speech') {
            return http.StreamedResponse(const Stream.empty(), 404);
          }

          final controller = StreamController<List<int>>();
          scheduleMicrotask(() {
            controller.add(<int>[1, 2, 3]); // 3 bytes -> emits [1, 2], keeps [3]
            controller.add(<int>[4, 5, 6]); // +3 bytes -> emits [3, 4, 5, 6]
            controller.close();
          });

          return http.StreamedResponse(
            controller.stream,
            200,
            headers: const {
              'content-type': 'audio/pcm',
              'x-sample-rate': '22050',
            },
          );
        }),
      );

      final stream = await client.streamSpeechPcm(
        config: const RemoteTtsConfig(
          baseUrl: 'https://api.example.com',
          apiKey: 'test-api-key',
          model: 'vieneu-v3-turbo',
          voice: 'ngoc_huyen',
          sampleRate: 24000,
        ),
        text: 'Xin chào.',
      );

      expect(paths, ['/v1/audio/speech', '/v1/speech']);
      expect(bodies.first.containsKey('sample_rate'), isFalse);
      expect(bodies.first['response_format'], 'pcm');
      expect(bodies.first['stream'], isTrue);
      expect(bodies.first['stream_format'], 'audio');
      expect(bodies.first['speed'], 1.0);
      expect(stream.sampleRate, 22050);

      final chunks = await stream.pcmChunks.toList();
      expect(chunks, [
        Uint8List.fromList([1, 2]),
        Uint8List.fromList([3, 4, 5, 6]),
      ]);
    });

    test('includes non-default sample_rate and closes HTTP client on cancel()', () async {
      Map<String, dynamic>? sentBody;
      late _StreamingFakeClient fakeClient;
      final controller = StreamController<List<int>>();

      final client = OpenAiRemoteTtsClient(
        clientFactory: () {
          fakeClient = _StreamingFakeClient((req, _) async {
            final bytes = await req.finalize().toBytes();
            sentBody = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
            return http.StreamedResponse(controller.stream, 200);
          });
          return fakeClient;
        },
      );

      final stream = await client.streamSpeechPcm(
        config: const RemoteTtsConfig(
          baseUrl: 'https://api.example.com',
          model: 'vieneu-v3-turbo',
          sampleRate: 48000,
        ),
        text: 'Hành lý.',
      );

      expect(sentBody?['sample_rate'], 48000);
      stream.cancel();
      expect(fakeClient.closed, isTrue);
      await controller.close();
    });
  });
}
