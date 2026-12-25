import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter_soloud/flutter_soloud.dart' as soloud;

Future<void>? _soLoudInitInFlight;

/// Guards concurrent `SoLoud.instance.init()` calls shared between narration
/// (`SoLoudPlayerBackend`) and background music (`SoLoudBackgroundMusicService`).
Future<void> ensureSoLoudInitialized(soloud.SoLoud engine) async {
  if (engine.isInitialized) return;
  final inflight = _soLoudInitInFlight;
  if (inflight != null) {
    await inflight;
    if (engine.isInitialized) return;
  }
  final future = engine.init(lowLatency: false);
  _soLoudInitInFlight = future;
  try {
    await future;
  } finally {
    if (identical(_soLoudInitInFlight, future)) {
      _soLoudInitInFlight = null;
    }
  }
}

/// Metadata attached to each file queued in [AudioPlayerBackend].
class PlaybackSegmentTag {
  const PlaybackSegmentTag({
    required this.segmentId,
    this.bookId,
    this.chapterId,
    this.utteranceIndex,
    this.firstSentenceOrder,
    this.lastSentenceOrder,
    this.isArchive = false,
  });

  final String segmentId;
  final String? bookId;
  final String? chapterId;
  final int? utteranceIndex;
  final int? firstSentenceOrder;
  final int? lastSentenceOrder;
  final bool isArchive;
}

/// Specification for a live chunked `s16le` PCM stream played directly via SoLoud.
class PcmAudioStreamSpec {
  const PcmAudioStreamSpec({
    required this.pcmStream,
    required this.sampleRate,
    this.channels = 1,
    this.onCancel,
    this.onError,
    this.onStreamComplete,
  });

  final Stream<Uint8List> pcmStream;
  final int sampleRate;
  final int channels;
  final VoidCallback? onCancel;
  final void Function(Object error)? onError;
  final void Function(int totalPcmBytes)? onStreamComplete;
}

/// Audio queue entry backed by a local filesystem path or a live PCM stream.
class AudioQueueItem {
  const AudioQueueItem({
    this.filePath = '',
    required this.tag,
    this.pcmStream,
  });

  final String filePath;
  final PlaybackSegmentTag tag;
  final PcmAudioStreamSpec? pcmStream;

  bool get isPcmStream => pcmStream != null;
}

/// Real-time playback state and intra-segment clock snapshot.
class PlaybackPositionSnapshot {
  const PlaybackPositionSnapshot({
    required this.segmentIndex,
    required this.segmentTag,
    required this.positionMs,
    required this.durationMs,
    required this.isPlaying,
    required this.isCompleted,
  });

  final int? segmentIndex;
  final PlaybackSegmentTag? segmentTag;
  final int positionMs;
  final int durationMs;
  final bool isPlaying;
  final bool isCompleted;

  static const empty = PlaybackPositionSnapshot(
    segmentIndex: null,
    segmentTag: null,
    positionMs: 0,
    durationMs: 0,
    isPlaying: false,
    isCompleted: false,
  );
}

/// Mockable contract for cross-platform, 100% file-based audio playback.
abstract class AudioPlayerBackend {
  Stream<PlaybackPositionSnapshot> get positionStream;

  PlaybackPositionSnapshot get currentSnapshot;

  Future<void> setQueue(
    List<AudioQueueItem> items, {
    int initialIndex = 0,
    int initialPositionMs = 0,
    bool autoPlay = true,
  });

  Future<void> appendQueueItem(AudioQueueItem item);

  Future<void> play();

  Future<void> pause();

  Future<void> stop();

  Future<void> seek({int? segmentIndex, required int positionMs});

  Future<void> setSpeed(double speed);

  Future<void> dispose();
}
