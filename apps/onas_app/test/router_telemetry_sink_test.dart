import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/services/router_telemetry_sink.dart';
import 'package:path/path.dart' as p;

void main() {
  group('LocalJsonlSegmentSink', () {
    late Directory temp;
    late Directory support;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('onas_telemetry_sink_');
      support = Directory(p.join(temp.path, 'support'))..createSync();
    });

    tearDown(() async {
      if (await temp.exists()) {
        await temp.delete(recursive: true);
      }
    });

    test('writes canonical lines to UTC-dated segments under support dir', () async {
      final clock = DateTime.utc(2026, 12, 23, 10, 30);
      final sink = LocalJsonlSegmentSink(
        supportDirProvider: () async => support,
        externalDirProvider: () async => null,
        clock: () => clock,
        isAndroidOverride: false,
      );
      const line = '{"v":1}';
      await sink.appendLine(line);

      final stats = await sink.readStats();
      expect(stats.directoryPath, p.join(support.path, 'telemetry'));
      expect(stats.segmentCount, 1);
      expect(stats.totalBytes, utf8.encode('$line\n').length);
      expect(stats.lastError, isNull);
      final segment = File(
        p.join(
          stats.directoryPath,
          'router-telemetry-20261223-01.jsonl',
        ),
      );
      expect(segment.existsSync(), isTrue);
      expect(segment.readAsStringSync(), '$line\n');
      await sink.dispose();
    });

    test('prefers Android external dir and falls back to support dir', () async {
      final external = Directory(p.join(temp.path, 'ext'));
      final clock = DateTime.utc(2026, 12, 23, 10);

      final preferred = LocalJsonlSegmentSink(
        supportDirProvider: () async => support,
        externalDirProvider: () async => external,
        clock: () => clock,
        isAndroidOverride: true,
      );
      await preferred.appendLine('{"a":1}');
      expect(
        (await preferred.readStats()).directoryPath,
        p.join(external.path, 'telemetry'),
      );

      final missingExternal = LocalJsonlSegmentSink(
        supportDirProvider: () async => support,
        externalDirProvider: () async => null,
        clock: () => clock,
        isAndroidOverride: true,
      );
      await missingExternal.appendLine('{"a":2}');
      expect(
        (await missingExternal.readStats()).directoryPath,
        p.join(support.path, 'telemetry'),
      );

      final failingExternal = LocalJsonlSegmentSink(
        supportDirProvider: () async => support,
        externalDirProvider: () async => throw StateError('no external'),
        clock: () => clock,
        isAndroidOverride: true,
      );
      await failingExternal.appendLine('{"a":3}');
      final stats = await failingExternal.readStats();
      expect(stats.directoryPath, p.join(support.path, 'telemetry'));
      expect(stats.lastError, isNull);
    });

    test('rotates to a new segment when the size limit would be exceeded', () async {
      final clock = DateTime.utc(2026, 12, 23, 10);
      final sink = LocalJsonlSegmentSink(
        supportDirProvider: () async => support,
        externalDirProvider: () async => null,
        clock: () => clock,
        maxSegmentBytes: 20,
        isAndroidOverride: false,
      );
      const line = '{"a":1}';
      await sink.appendLine(line);
      await sink.appendLine(line);
      await sink.appendLine(line);

      final stats = await sink.readStats();
      expect(stats.segmentCount, 2);
      expect(stats.totalBytes, utf8.encode('$line\n').length * 3);
      expect(
        p.basename(stats.currentSegmentPath!),
        'router-telemetry-20261223-02.jsonl',
      );
      final first = File(
        p.join(stats.directoryPath, 'router-telemetry-20261223-01.jsonl'),
      );
      final second = File(
        p.join(stats.directoryPath, 'router-telemetry-20261223-02.jsonl'),
      );
      expect(first.readAsStringSync(), '$line\n$line\n');
      expect(second.readAsStringSync(), '$line\n');
    });

    test('rotates to a new day segment when the UTC date changes', () async {
      var clock = DateTime.utc(2026, 12, 23, 23, 59);
      final sink = LocalJsonlSegmentSink(
        supportDirProvider: () async => support,
        externalDirProvider: () async => null,
        clock: () => clock,
        isAndroidOverride: false,
      );
      await sink.appendLine('{"a":1}');
      clock = DateTime.utc(2026, 12, 24, 0, 1);
      await sink.appendLine('{"a":2}');

      final stats = await sink.readStats();
      expect(stats.segmentCount, 2);
      expect(
        p.basename(stats.currentSegmentPath!),
        'router-telemetry-20261224-01.jsonl',
      );
      expect(
        File(
          p.join(stats.directoryPath, 'router-telemetry-20261223-01.jsonl'),
        ).readAsStringSync(),
        '{"a":1}\n',
      );
      expect(
        File(
          p.join(stats.directoryPath, 'router-telemetry-20261224-01.jsonl'),
        ).readAsStringSync(),
        '{"a":2}\n',
      );
    });

    test('continues the newest current-day segment after restart', () async {
      final clock = DateTime.utc(2026, 12, 23, 10);
      final firstSink = LocalJsonlSegmentSink(
        supportDirProvider: () async => support,
        externalDirProvider: () async => null,
        clock: () => clock,
        isAndroidOverride: false,
      );
      await firstSink.appendLine('{"a":1}');
      await firstSink.dispose();

      final secondSink = LocalJsonlSegmentSink(
        supportDirProvider: () async => support,
        externalDirProvider: () async => null,
        clock: () => clock,
        isAndroidOverride: false,
      );
      await secondSink.appendLine('{"a":2}');
      final stats = await secondSink.readStats();
      expect(stats.segmentCount, 1);
      expect(
        File(
          p.join(stats.directoryPath, 'router-telemetry-20261223-01.jsonl'),
        ).readAsStringSync(),
        '{"a":1}\n{"a":2}\n',
      );

      final fullSink = LocalJsonlSegmentSink(
        supportDirProvider: () async => support,
        externalDirProvider: () async => null,
        clock: () => clock,
        maxSegmentBytes: 9,
        isAndroidOverride: false,
      );
      await fullSink.appendLine('{"a":3}');
      final afterFull = await fullSink.readStats();
      expect(afterFull.segmentCount, 2);
      expect(
        p.basename(afterFull.currentSegmentPath!),
        'router-telemetry-20261223-02.jsonl',
      );
      expect(
        File(
          p.join(afterFull.directoryPath, 'router-telemetry-20261223-01.jsonl'),
        ).readAsStringSync(),
        '{"a":1}\n{"a":2}\n',
      );
      expect(
        File(
          p.join(afterFull.directoryPath, 'router-telemetry-20261223-02.jsonl'),
        ).readAsStringSync(),
        '{"a":3}\n',
      );
    });

    test('records a storage error and clears it after a successful retry', () async {
      final clock = DateTime.utc(2026, 12, 23, 10);
      var fail = true;
      final sink = LocalJsonlSegmentSink(
        supportDirProvider: () async {
          if (fail) throw StateError('storage unavailable');
          return support;
        },
        externalDirProvider: () async => null,
        clock: () => clock,
        isAndroidOverride: false,
      );

      await sink.appendLine('{"a":1}');
      final failed = await sink.readStats();
      expect(failed.lastError, contains('storage unavailable'));
      expect(failed.segmentCount, 0);

      fail = false;
      await sink.appendLine('{"a":2}');
      final retried = await sink.readStats();
      expect(retried.lastError, isNull);
      expect(retried.segmentCount, 1);
      expect(retried.totalBytes, utf8.encode('{"a":2}\n').length);
      expect(
        File(
          p.join(retried.directoryPath, 'router-telemetry-20261223-01.jsonl'),
        ).readAsStringSync(),
        '{"a":2}\n',
      );
    });
  });
}
