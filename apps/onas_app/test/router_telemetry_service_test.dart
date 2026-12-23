import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/services/router_telemetry_service.dart';
import 'package:onas_app/services/router_telemetry_sink.dart';
import 'package:onas_app/services/speech_service.dart';

class _FakeSpeech extends Fake implements SpeechEngineService {
  _FakeSpeech() {
    controller = StreamController<String>.broadcast(
      onListen: () => events.add('listen'),
      onCancel: () => events.add('cancel'),
    );
  }

  late final StreamController<String> controller;
  final List<String> events = [];
  final List<({bool enabled, bool includePhonemes})> calls = [];
  Object? enableError;

  @override
  Stream<String> subscribeRouterTelemetry() {
    events.add('subscribe');
    return controller.stream;
  }

  @override
  Future<void> setRouterTelemetryEnabled({
    required bool enabled,
    bool includePhonemes = false,
  }) async {
    events.add('enable:$enabled');
    calls.add((enabled: enabled, includePhonemes: includePhonemes));
    if (enabled && enableError != null) {
      throw enableError!;
    }
  }
}

class _FakeSink implements RouterTelemetrySink {
  _FakeSink()
    : stats = const RouterTelemetrySpoolStats(
        directoryPath: '/telemetry',
        segmentCount: 0,
        totalBytes: 0,
      );

  final List<String> lines = [];
  RouterTelemetrySpoolStats stats;
  String? nextError;
  int flushCount = 0;
  int disposeCount = 0;

  @override
  Future<void> appendLine(String jsonlLine) async {
    final error = nextError;
    if (error != null) {
      nextError = null;
      stats = RouterTelemetrySpoolStats(
        directoryPath: stats.directoryPath,
        segmentCount: stats.segmentCount,
        totalBytes: stats.totalBytes,
        currentSegmentPath: stats.currentSegmentPath,
        lastError: error,
      );
      return;
    }
    lines.add(jsonlLine);
    stats = RouterTelemetrySpoolStats(
      directoryPath: stats.directoryPath,
      segmentCount: stats.segmentCount > 0 ? stats.segmentCount : 1,
      totalBytes: stats.totalBytes + utf8.encode(jsonlLine).length,
    );
  }

  @override
  Future<RouterTelemetrySpoolStats> readStats() async => stats;

  @override
  Future<void> flush() async {
    flushCount += 1;
  }

  @override
  Future<void> dispose() async {
    disposeCount += 1;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RouterTelemetryService', () {
    late _FakeSpeech speech;
    late _FakeSink sink;
    late List<bool> persisted;
    late RouterTelemetryService service;
    final fixedClock = DateTime.utc(2026, 12, 23, 10, 30);

    setUp(() {
      speech = _FakeSpeech();
      sink = _FakeSink();
      persisted = [];
      service = RouterTelemetryService(
        speech: speech,
        sink: sink,
        onEnabledChanged: (enabled) async => persisted.add(enabled),
        clock: () => fixedClock,
      );
      addTearDown(() async {
        await service.shutdown();
        service.dispose();
        await speech.controller.close();
      });
    });

    Future<void> deliver(String line) async {
      speech.controller.add(line);
      await pumpEventQueue();
      await service.flush();
    }

    test('restores disabled state and timestamps persisted JSONL', () async {
      await service.restore(enabled: false);
      expect(service.enabled, isFalse);
      expect(speech.calls, isEmpty);
      expect(service.stats?.directoryPath, '/telemetry');

      await service.setEnabled(true);
      expect(service.enabled, isTrue);
      expect(persisted, [true]);
      expect(speech.calls, hasLength(1));
      expect(speech.calls.single.enabled, isTrue);
      expect(speech.calls.single.includePhonemes, isFalse);
      expect(service.lastError, isNull);

      await deliver(
        '{"v":1,"kind":"trace","text":"Xin chào","norm":"Xin chào",'
        '"min_conf":0.9,"decisions":[]}',
      );
      expect(sink.lines, hasLength(1));
      final decoded = jsonDecode(sink.lines.single) as Map<String, dynamic>;
      expect(decoded['ts'], '2026-12-23T10:30:00.000Z');
      expect(decoded['v'], 1);
      expect(decoded['text'], 'Xin chào');
      expect(decoded['min_conf'], 0.9);
      expect(service.segmentCount, 1);
      expect(service.totalBytes, utf8.encode(sink.lines.single).length);

      await deliver('not-json');
      await deliver('[1,2,3]');
      expect(sink.lines, hasLength(1));

      await deliver('{"v":1,"kind":"trace","text":"Câu 2"}');
      expect(sink.lines, hasLength(2));
      final second = jsonDecode(sink.lines.last) as Map<String, dynamic>;
      expect(second['ts'], '2026-12-23T10:30:00.000Z');
      expect(second['text'], 'Câu 2');
    });

    test('restores enabled setting without persisting and streams records', () async {
      await service.restore(enabled: true);
      expect(service.enabled, isTrue);
      expect(persisted, isEmpty);
      expect(speech.calls.single.enabled, isTrue);
      expect(
        speech.events,
        containsAllInOrder(['subscribe', 'enable:true']),
      );

      await deliver('{"v":1,"kind":"trace"}');
      expect(sink.lines, hasLength(1));
    });

    test('disable turns off Rust before cancelling and stops persisting', () async {
      await service.restore(enabled: true);
      speech.events.clear();
      speech.calls.clear();

      await service.setEnabled(false);
      expect(service.enabled, isFalse);
      expect(speech.calls.map((call) => call.enabled).toList(), [false]);
      expect(persisted, [false]);
      expect(
        speech.events,
        containsAllInOrder(['enable:false', 'cancel']),
      );

      await deliver('{"v":1}');
      expect(sink.lines, isEmpty);
    });

    test('surfaces sink errors, keeps capture active, and clears after recovery', () async {
      await service.restore(enabled: true);
      sink.nextError = 'disk full';
      await deliver('{"v":1,"kind":"trace"}');
      expect(sink.lines, isEmpty);
      expect(service.enabled, isTrue);
      expect(service.lastError, contains('disk full'));

      await deliver('{"v":1,"kind":"trace","text":"ok"}');
      expect(sink.lines, hasLength(1));
      expect(service.lastError, isNull);
    });

    test('reports enable failure, stays disabled, and retries cleanly', () async {
      speech.enableError = StateError('bridge failed');
      await service.restore(enabled: false);
      await service.setEnabled(true);
      expect(service.enabled, isFalse);
      expect(service.lastError, contains('bridge failed'));
      expect(persisted, isEmpty);
      expect(speech.events, containsAllInOrder(['subscribe', 'enable:true']));

      speech.enableError = null;
      await service.setEnabled(true);
      expect(service.enabled, isTrue);
      expect(service.lastError, isNull);
      expect(persisted, [true]);
    });

    test('flushes pending appends on app lifecycle pause and detach', () async {
      await service.restore(enabled: false);
      final before = sink.flushCount;
      service.didChangeAppLifecycleState(AppLifecycleState.paused);
      await pumpEventQueue();
      expect(sink.flushCount, greaterThan(before));

      final afterPause = sink.flushCount;
      service.didChangeAppLifecycleState(AppLifecycleState.detached);
      await pumpEventQueue();
      expect(sink.flushCount, greaterThan(afterPause));

      final afterDetach = sink.flushCount;
      service.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await pumpEventQueue();
      expect(sink.flushCount, afterDetach);
    });
  });
}
