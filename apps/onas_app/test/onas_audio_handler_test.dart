import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/controllers/library_controller.dart';
import 'package:onas_app/controllers/player_controller.dart';
import 'package:onas_app/models/audiobook_models.dart';
import 'package:onas_app/services/desktop_media_controls_bridge.dart';
import 'package:onas_app/services/onas_audio_handler.dart';

import 'support/sample_library.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('OnasAudioHandler', () {
    test('publishes audiobook MediaItem, FileProvider/file artUri, and routes OS commands', () async {
      final baseBook = buildSampleLibrary().first;
      final bookWithCover = Audiobook(
        id: baseBook.id,
        title: baseBook.title,
        author: baseBook.author,
        language: baseBook.language,
        coverColor: baseBook.coverColor,
        coverImagePath: '/data/user/0/com.onas.onas_app/files/covers/cover_1.png',
        chapters: baseBook.chapters,
      );
      final ctrl = PlayerController(initialBook: bookWithCover);
      var now = DateTime(2026, 12, 4, 9, 0, 0);

      final desktopHandler = OnasAudioHandler(
        ctrl,
        clock: () => now,
        isAndroid: () => false,
        fileExists: (path) => path == bookWithCover.coverImagePath,
      );

      final item = desktopHandler.mediaItem.value;
      expect(item, isNotNull);
      expect(item!.title, bookWithCover.chapters.first.title);
      expect(item.album, bookWithCover.title);
      expect(item.artist, bookWithCover.author);
      expect(
        item.artUri?.scheme,
        'file',
      );
      expect(desktopHandler.playbackState.value.androidCompactActionIndices, [0, 1, 2]);
      expect(
        desktopHandler.playbackState.value.controls.take(3).map((c) => c.action),
        [MediaAction.rewind, MediaAction.play, MediaAction.fastForward],
      );

      // Android resolves internal cover art to FileProvider content:// URI.
      final androidHandler = OnasAudioHandler(
        ctrl,
        clock: () => now,
        isAndroid: () => true,
        fileExists: (path) => path == bookWithCover.coverImagePath,
      );
      expect(
        androidHandler.mediaItem.value?.artUri?.toString(),
        'content://com.onas.onas_app.fileprovider/onas_covers/cover_1.png',
      );
      await androidHandler.dispose();

      // Missing cover file falls back cleanly to null artUri.
      final missingCoverHandler = OnasAudioHandler(
        ctrl,
        clock: () => now,
        isAndroid: () => true,
        fileExists: (_) => false,
      );
      expect(missingCoverHandler.mediaItem.value?.artUri, isNull);
      await missingCoverHandler.dispose();

      // OS command routing: play, fastForward, rewind, seek, setSpeed, skipToNext, pause, stop.
      await desktopHandler.play();
      expect(ctrl.isPlaying, isTrue);

      await desktopHandler.fastForward();
      expect(ctrl.positionInChapterSeconds, 15);

      await desktopHandler.rewind();
      expect(ctrl.positionInChapterSeconds, 0);

      await desktopHandler.seek(const Duration(seconds: 10));
      expect(ctrl.positionInChapterSeconds, 10);

      await desktopHandler.setSpeed(1.5);
      expect(ctrl.speed, 1.5);

      await desktopHandler.skipToNext();
      expect(ctrl.chapterIndex, 1);
      expect(
        desktopHandler.mediaItem.value?.title,
        bookWithCover.chapters[1].title,
      );

      await desktopHandler.skipToPrevious();
      expect(ctrl.chapterIndex, 0);

      await desktopHandler.stop();
      expect(ctrl.isPlaying, isFalse);
      expect(
        desktopHandler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );

      await desktopHandler.dispose();
      ctrl.dispose();
    });

    test('throttles PlaybackState broadcasts unless state changes or drift exceeds 1.5s', () async {
      final ctrl = PlayerController(initialBook: buildSampleLibrary().first);
      var now = DateTime(2026, 12, 4, 9, 0, 0);
      final handler = OnasAudioHandler(
        ctrl,
        clock: () => now,
        isAndroid: () => false,
        fileExists: (_) => false,
      );

      final emitted = <PlaybackState>[];
      final sub = handler.playbackState.listen(emitted.add);
      await Future<void>.delayed(Duration.zero);
      emitted.clear();

      // Play transition emits immediately.
      await handler.play();
      await Future<void>.delayed(Duration.zero);
      expect(emitted, hasLength(1));

      // Small timeline ticks (< 1.5s drift) do not flood playbackState.
      now = now.add(const Duration(milliseconds: 500));
      ctrl.seekToChapterPositionMs(500);
      await Future<void>.delayed(Duration.zero);
      expect(emitted, hasLength(1));

      // Large jump (> 1.5s drift) emits updated PlaybackState.
      ctrl.seekToChapterPositionMs(12000);
      await Future<void>.delayed(Duration.zero);
      expect(emitted, hasLength(2));
      expect(emitted.last.updatePosition, const Duration(seconds: 12));

      await sub.cancel();
      await handler.dispose();
      ctrl.dispose();
    });

    test('exposes Android Auto browse tree, playFromMediaId, and search', () async {
      final books = buildSampleLibrary();
      final library = LibraryController(initialBooks: books);
      final ctrl = PlayerController(initialBook: books.first);
      final handler = OnasAudioHandler(
        ctrl,
        libraryController: library,
        isAndroid: () => true,
        fileExists: (_) => false,
      );

      // Root returns browsable audiobooks.
      final rootChildren = await handler.getChildren(AudioService.browsableRootId);
      expect(rootChildren, hasLength(books.length));
      expect(rootChildren.first.id, 'book:${books.first.id}');
      expect(rootChildren.first.playable, isFalse);

      // Book returns playable chapters.
      final chapterChildren = await handler.getChildren('book:${books.first.id}');
      expect(chapterChildren, hasLength(books.first.chapters.length));
      expect(chapterChildren.first.id, 'chapter:${books.first.id}:0');
      expect(chapterChildren.first.playable, isTrue);

      // Recent returns active book/chapter.
      final recentChildren = await handler.getChildren(AudioService.recentRootId);
      expect(recentChildren, hasLength(1));
      expect(recentChildren.first.album, books.first.title);

      // playFromMediaId loads chapter directly and starts playback.
      final targetBook = books.length > 1 ? books[1] : books.first;
      final targetChapterIndex = targetBook.chapters.length > 1 ? 1 : 0;
      await handler.playFromMediaId('chapter:${targetBook.id}:$targetChapterIndex');
      expect(ctrl.activeBook?.id, targetBook.id);
      expect(ctrl.chapterIndex, targetChapterIndex);
      expect(ctrl.isPlaying, isTrue);

      // Search filters by title/author case-insensitively.
      final results = await handler.search(books.first.title.substring(0, 3).toLowerCase());
      expect(results.any((m) => m.id == 'book:${books.first.id}'), isTrue);

      await handler.dispose();
      ctrl.dispose();
      library.dispose();
    });
  });

  group('SmtcWindowsBridge', () {
    test('updates metadata, status, and routes Windows SMTC MethodChannel commands', () async {
      final calls = <MethodCall>[];
      const channel = MethodChannel(SmtcWindowsBridge.channelName);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return null;
          });

      final ctrl = PlayerController(initialBook: buildSampleLibrary().first);
      final bridge = SmtcWindowsBridge(
        ctrl,
        channel: channel,
        fileExists: (_) => false,
      );
      await Future<void>.delayed(Duration.zero);

      final metaCall = calls.lastWhere((c) => c.method == 'updateMetadata');
      expect((metaCall.arguments as Map)['title'], ctrl.activeChapter?.title);
      final statusCall = calls.lastWhere((c) => c.method == 'setPlaybackStatus');
      expect((statusCall.arguments as Map)['status'], 'paused');

      Future<void> sendNative(String method, Map<String, Object?> args) async {
        final data = const StandardMethodCodec().encodeMethodCall(
          MethodCall(method, args),
        );
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              SmtcWindowsBridge.channelName,
              data,
              (_) {},
            );
      }

      await sendNative('onButtonPressed', {'button': 'play'});
      expect(ctrl.isPlaying, isTrue);
      expect(
        (calls.lastWhere((c) => c.method == 'setPlaybackStatus').arguments
            as Map)['status'],
        'playing',
      );

      await sendNative('onButtonPressed', {'button': 'fast_forward'});
      expect(ctrl.positionInChapterSeconds, 15);

      await sendNative('onPlaybackPositionChangeRequested', {'positionMs': 8000});
      expect(ctrl.positionInChapterSeconds, 8);

      await sendNative('onButtonPressed', {'button': 'next'});
      expect(ctrl.chapterIndex, 1);

      await sendNative('onButtonPressed', {'button': 'stop'});
      expect(ctrl.isPlaying, isFalse);
      expect(
        (calls.lastWhere((c) => c.method == 'setPlaybackStatus').arguments
            as Map)['status'],
        'stopped',
      );

      await bridge.dispose();
      ctrl.dispose();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('converts local coverImagePath to a file:// URI for WinRT SMTC', () async {
      final calls = <MethodCall>[];
      const channel = MethodChannel(SmtcWindowsBridge.channelName);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return null;
          });

      final baseBook = buildSampleLibrary().first;
      final bookWithCover = Audiobook(
        id: baseBook.id,
        title: baseBook.title,
        author: baseBook.author,
        language: baseBook.language,
        coverColor: baseBook.coverColor,
        coverImagePath: r'C:\Users\test\covers\book.jpg',
        chapters: baseBook.chapters,
      );
      final ctrl = PlayerController(initialBook: bookWithCover);
      final bridge = SmtcWindowsBridge(
        ctrl,
        channel: channel,
        fileExists: (path) => path == r'C:\Users\test\covers\book.jpg',
      );
      await Future<void>.delayed(Duration.zero);

      final metaCall = calls.lastWhere((c) => c.method == 'updateMetadata');
      expect(
        (metaCall.arguments as Map)['thumbnailUri'],
        'file:///C:/Users/test/covers/book.jpg',
      );

      await bridge.dispose();
      ctrl.dispose();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });
  });
}
