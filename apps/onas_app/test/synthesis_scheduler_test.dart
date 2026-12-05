import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:mockito/mockito.dart';
import 'package:onas_app/data/audio_cache_manager.dart';
import 'package:onas_app/data/onas_database.dart';
import 'package:onas_app/services/engine_telemetry_tracker.dart';
import 'package:onas_app/services/synthesis_scheduler.dart';
import 'package:onas_app/src/rust/api.dart' as rust_api;

import 'tts_controller_test.mocks.dart';

void main() {
  late Directory tempDir;
  late OnasDatabase db;
  late AudioCacheManager cache;
  late MockSpeechEngineService mockSpeech;
  late EngineTelemetryTracker telemetry;
  late SynthesisScheduler scheduler;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('onas_sched_test_');
    db = OnasDatabase.inMemory();
    cache = AudioCacheManager(db, cacheRootProvider: () async => tempDir);
    mockSpeech = MockSpeechEngineService();
    telemetry = EngineTelemetryTracker();
    scheduler = SynthesisScheduler(
      speechService: mockSpeech,
      cacheManager: cache,
      telemetryTracker: telemetry,
      assetRootResolver: () async => tempDir.path,
    );

    await db.into(db.books).insert(
      BooksCompanion.insert(
        id: 'b1',
        title: 'Book 1',
        author: 'Author',
        coverColor: 0xFF112233,
      ),
    );
    await db.into(db.chapters).insert(
      ChaptersCompanion.insert(
        id: 'c1',
        bookId: 'b1',
        orderIndex: 0,
        title: 'Ch 1',
      ),
    );
  });

  tearDown(() async {
    scheduler.dispose();
    telemetry.dispose();
    await db.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('executes concurrent synthesizeToWav calls strictly serially', () async {
    var inFlight = 0;
    var maxConcurrent = 0;
    final gates = <Completer<void>>[];

    when(
      mockSpeech.synthesizeToWav(
        text: anyNamed('text'),
        cacheWavPath: anyNamed('cacheWavPath'),
        trailingPauseMs: anyNamed('trailingPauseMs'),
      ),
    ).thenAnswer((inv) async {
      inFlight++;
      if (inFlight > maxConcurrent) maxConcurrent = inFlight;
      final gate = Completer<void>();
      gates.add(gate);
      await gate.future;
      inFlight--;
      final path = inv.namedArguments[#cacheWavPath] as String;
      await File(path).parent.create(recursive: true);
      await File(path).writeAsBytes(List<int>.filled(44, 1));
      return rust_api.WavCacheInfo(
        filePath: path,
        durationMs: BigInt.from(800),
        sizeBytes: BigInt.from(44),
      );
    });

    final f1 = scheduler.synthesizeToWav(
      ownerId: 'playback',
      priority: SynthesisPriority.high,
      text: 'One',
      cacheWavPath: '${tempDir.path}/one.wav',
    );
    final f2 = scheduler.synthesizeToWav(
      ownerId: 'prerender',
      priority: SynthesisPriority.low,
      text: 'Two',
      cacheWavPath: '${tempDir.path}/two.wav',
    );

    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(gates.length, 1);
    gates[0].complete();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(gates.length, 2);
    gates[1].complete();

    final r1 = await f1;
    final r2 = await f2;
    expect(r1?.filePath, contains('one.wav'));
    expect(r2?.filePath, contains('two.wav'));
    expect(maxConcurrent, 1);
  });

  test(
    'high priority preempts distinct low job with SynthesisPreemptedException',
    () async {
      final lowStarted = Completer<void>();
      final lowCancelled = Completer<void>();

      when(mockSpeech.cancelSynthesis()).thenAnswer((_) async {
        if (!lowCancelled.isCompleted) lowCancelled.complete();
      });

      when(
        mockSpeech.synthesizeToWav(
          text: anyNamed('text'),
          cacheWavPath: anyNamed('cacheWavPath'),
          trailingPauseMs: anyNamed('trailingPauseMs'),
        ),
      ).thenAnswer((inv) async {
        final text = inv.namedArguments[#text] as String;
        final path = inv.namedArguments[#cacheWavPath] as String;
        if (text == 'Low utt') {
          lowStarted.complete();
          await lowCancelled.future;
          return null;
        }
        await File(path).parent.create(recursive: true);
        await File(path).writeAsBytes(List<int>.filled(44, 2));
        return rust_api.WavCacheInfo(
          filePath: path,
          durationMs: BigInt.from(700),
          sizeBytes: BigInt.from(44),
        );
      });

      final lowFuture = scheduler.synthesizeToWav(
        ownerId: 'prerender',
        priority: SynthesisPriority.low,
        dedupeKey: 'c1::u0::v1::sig',
        text: 'Low utt',
        cacheWavPath: '${tempDir.path}/low.wav',
      );
      await lowStarted.future;

      final highFuture = scheduler.synthesizeToWav(
        ownerId: 'playback',
        priority: SynthesisPriority.high,
        dedupeKey: 'c1::u5::v1::sig',
        text: 'High utt',
        cacheWavPath: '${tempDir.path}/high.wav',
      );

      await expectLater(
        lowFuture,
        throwsA(isA<SynthesisPreemptedException>()),
      );
      final highRes = await highFuture;
      expect(highRes?.filePath, contains('high.wav'));
      verify(mockSpeech.cancelSynthesis()).called(1);
    },
  );

  test(
    'preserves completed WavCacheInfo if Rust finishes before cancel lands',
    () async {
      final lowStarted = Completer<void>();
      final allowLowFinish = Completer<void>();

      when(mockSpeech.cancelSynthesis()).thenAnswer((_) async {
        allowLowFinish.complete();
      });
      when(
        mockSpeech.synthesizeToWav(
          text: anyNamed('text'),
          cacheWavPath: anyNamed('cacheWavPath'),
          trailingPauseMs: anyNamed('trailingPauseMs'),
        ),
      ).thenAnswer((inv) async {
        final text = inv.namedArguments[#text] as String;
        final path = inv.namedArguments[#cacheWavPath] as String;
        if (text == 'Low race') {
          lowStarted.complete();
          await allowLowFinish.future;
        }
        await File(path).parent.create(recursive: true);
        await File(path).writeAsBytes(List<int>.filled(44, 3));
        return rust_api.WavCacheInfo(
          filePath: path,
          durationMs: BigInt.from(600),
          sizeBytes: BigInt.from(44),
        );
      });

      final lowFuture = scheduler.synthesizeToWav(
        ownerId: 'prerender',
        priority: SynthesisPriority.low,
        dedupeKey: 'c1::u0::v1::sig',
        text: 'Low race',
        cacheWavPath: '${tempDir.path}/race.wav',
      );
      await lowStarted.future;

      final highFuture = scheduler.synthesizeToWav(
        ownerId: 'playback',
        priority: SynthesisPriority.high,
        dedupeKey: 'c1::u1::v1::sig',
        text: 'High next',
        cacheWavPath: '${tempDir.path}/next.wav',
      );

      final lowRes = await lowFuture;
      final highRes = await highFuture;
      expect(lowRes?.filePath, contains('race.wav'));
      expect(highRes?.filePath, contains('next.wav'));
    },
  );

  test(
    'deduplicates matching in-flight utterance, promotes to high, and scopes cancelOwner',
    () async {
      final started = Completer<void>();
      final finish = Completer<void>();
      var synthCount = 0;

      when(
        mockSpeech.synthesizeToWav(
          text: anyNamed('text'),
          cacheWavPath: anyNamed('cacheWavPath'),
          trailingPauseMs: anyNamed('trailingPauseMs'),
        ),
      ).thenAnswer((inv) async {
        synthCount++;
        started.complete();
        await finish.future;
        final path = inv.namedArguments[#cacheWavPath] as String;
        await File(path).parent.create(recursive: true);
        await File(path).writeAsBytes(List<int>.filled(48, 4));
        return rust_api.WavCacheInfo(
          filePath: path,
          durationMs: BigInt.from(950),
          sizeBytes: BigInt.from(48),
        );
      });

      final lowReq = scheduler.getOrSynthesizeUtterance(
        ownerId: 'prerender',
        priority: SynthesisPriority.low,
        bookId: 'b1',
        chapterId: 'c1',
        utteranceId: 'c1_u_0',
        voiceId: 'v1',
        packingSignature: 'sig',
        speechText: 'Shared utterance.',
        trailingPauseMs: 0,
        pinned: true,
      );
      await started.future;

      // Live playback asks for the same utterance -> deduplicates & promotes.
      final highReq = scheduler.getOrSynthesizeUtterance(
        ownerId: 'playback',
        priority: SynthesisPriority.high,
        bookId: 'b1',
        chapterId: 'c1',
        utteranceId: 'c1_u_0',
        voiceId: 'v1',
        packingSignature: 'sig',
        speechText: 'Shared utterance.',
        trailingPauseMs: 0,
      );

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(scheduler.hasPendingHighWork, isTrue);

      // Cancelling 'playback' must NOT cancel 'prerender' co-owner.
      scheduler.cancelOwner('playback');
      await expectLater(highReq, throwsA(isA<SynthesisCancelledException>()));
      verifyNever(mockSpeech.cancelSynthesis());

      finish.complete();
      final cached = await lowReq;
      expect(cached, isNotNull);
      expect(cached!.pinned, isTrue);
      expect(synthCount, 1);

      // Second Cache-Through call hits cache immediately with 0 TTS calls.
      final secondHit = await scheduler.getOrSynthesizeUtterance(
        ownerId: 'playback',
        priority: SynthesisPriority.high,
        bookId: 'b1',
        chapterId: 'c1',
        utteranceId: 'c1_u_0',
        voiceId: 'v1',
        packingSignature: 'sig',
        speechText: 'Shared utterance.',
        trailingPauseMs: 0,
      );
      expect(secondHit?.filePath, cached.filePath);
      expect(synthCount, 1);
    },
  );
}
