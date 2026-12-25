import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_soloud/flutter_soloud.dart' as soloud;

import '../models/bgm_track.dart';
import 'audio_player_backend.dart';

/// Default fade durations for smooth background music transitions.
const Duration kBgmFadeInDuration = Duration(milliseconds: 400);
const Duration kBgmFadeOutDuration = Duration(milliseconds: 350);

/// Mockable contract for looping offline background music mixed alongside
/// audiobook narration.
abstract class BackgroundMusicService {
  String? get loadedTrackId;
  bool get isPlaying;

  /// Ensures [track] is loaded and playing in a loop, fading to [volume].
  Future<void> playOrResume({
    required BgmTrack track,
    required double volume,
    Duration fadeDuration = kBgmFadeInDuration,
  });

  /// Fades down over [fadeDuration] and pauses the active BGM handle unless
  /// superseded by a newer transition.
  Future<void> fadeOutAndPause({Duration fadeDuration = kBgmFadeOutDuration});

  /// Immediately stops the active BGM handle and releases its loaded source.
  Future<void> stopAndUnload();

  /// Sets active BGM loudness (`0.0–1.0`) without affecting narration volume.
  Future<void> setVolume(double volume);

  /// Stops and disposes owned BGM handles/sources without shutting down the
  /// shared audio engine.
  Future<void> dispose();
}

/// [BackgroundMusicService] powered by the shared `SoLoud.instance` mixer.
///
/// Uses `LoadMode.disk` for local `.ogg` and `.mp3` files so compressed BGM
/// loops stream without decompressing entire tracks into RAM, and never
/// attaches `pitchShiftFilter` so narration speed (`0.8x–2.0x`) never distorts
/// BGM.
class SoLoudBackgroundMusicService implements BackgroundMusicService {
  SoLoudBackgroundMusicService({soloud.SoLoud? engine})
    : _injectedEngine = engine;

  final soloud.SoLoud? _injectedEngine;

  soloud.SoLoud get _soloud => _injectedEngine ?? soloud.SoLoud.instance;

  soloud.AudioSource? _source;
  soloud.SoundHandle? _handle;
  String? _loadedTrackId;
  bool _isPlaying = false;
  bool _disposed = false;
  int _transitionGen = 0;

  @override
  String? get loadedTrackId => _loadedTrackId;

  @override
  bool get isPlaying => _isPlaying;

  Future<void> _ensureInitialized() => ensureSoLoudInitialized(_soloud);

  bool _hasValidHandle() {
    final handle = _handle;
    return handle != null &&
        _soloud.isInitialized &&
        _soloud.getIsValidVoiceHandle(handle);
  }

  @override
  Future<void> playOrResume({
    required BgmTrack track,
    required double volume,
    Duration fadeDuration = kBgmFadeInDuration,
  }) async {
    if (_disposed) return;
    if (!track.hasSupportedFormat) {
      throw ArgumentError.value(
        track.filePath,
        'track.filePath',
        'Unsupported BGM format; expected .ogg or .mp3',
      );
    }
    final targetVolume = volume.clamp(0.0, 1.0).toDouble();
    final gen = ++_transitionGen;

    await _ensureInitialized();
    if (_disposed || gen != _transitionGen) return;

    // Switching tracks disposes the previous AudioSource cleanly.
    if (_loadedTrackId != track.id) {
      await _releaseCurrentSource();
      if (_disposed || gen != _transitionGen) return;

      final source = await _soloud.loadFile(
        track.filePath,
        mode: soloud.LoadMode.disk,
      );
      if (_disposed || gen != _transitionGen) {
        try {
          if (_soloud.isInitialized) {
            await _soloud.disposeSource(source);
          }
        } catch (_) {}
        return;
      }
      _source = source;
      _loadedTrackId = track.id;
    }

    final source = _source;
    if (source == null) return;

    if (!_hasValidHandle()) {
      final handle = _soloud.play(
        source,
        volume: 0.0,
        paused: true,
        looping: true,
      );
      _handle = handle;
      _soloud.setLooping(handle, true);
    }

    final handle = _handle!;
    _soloud.setPause(handle, false);
    _isPlaying = true;
    if (fadeDuration > Duration.zero) {
      _soloud.fadeVolume(handle, targetVolume, fadeDuration);
    } else {
      _soloud.setVolume(handle, targetVolume);
    }
  }

  @override
  Future<void> fadeOutAndPause({
    Duration fadeDuration = kBgmFadeOutDuration,
  }) async {
    if (_disposed || !_soloud.isInitialized) return;
    final gen = ++_transitionGen;
    final handle = _handle;
    if (handle == null || !_soloud.getIsValidVoiceHandle(handle)) {
      _isPlaying = false;
      return;
    }

    if (fadeDuration > Duration.zero) {
      _soloud.fadeVolume(handle, 0.0, fadeDuration);
      await Future<void>.delayed(fadeDuration);
      if (_disposed || gen != _transitionGen) return;
    }

    if (_hasValidHandle()) {
      _soloud.setVolume(_handle!, 0.0);
      _soloud.setPause(_handle!, true);
    }
    _isPlaying = false;
  }

  @override
  Future<void> stopAndUnload() async {
    if (_disposed) return;
    _transitionGen++;
    await _releaseCurrentSource();
  }

  @override
  Future<void> setVolume(double volume) async {
    if (_disposed || !_hasValidHandle()) return;
    final clamped = volume.clamp(0.0, 1.0).toDouble();
    _soloud.setVolume(_handle!, clamped);
  }

  Future<void> _releaseCurrentSource() async {
    final handle = _handle;
    _handle = null;
    _isPlaying = false;
    if (handle != null && _soloud.isInitialized) {
      try {
        if (_soloud.getIsValidVoiceHandle(handle)) {
          await _soloud.stop(handle);
        }
      } catch (e) {
        debugPrint('[SoLoudBgm] stop handle failed: $e');
      }
    }
    final source = _source;
    _source = null;
    _loadedTrackId = null;
    if (source != null && _soloud.isInitialized) {
      try {
        await _soloud.disposeSource(source);
      } catch (e) {
        debugPrint('[SoLoudBgm] disposeSource failed: $e');
      }
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _transitionGen++;
    await _releaseCurrentSource();
  }
}
