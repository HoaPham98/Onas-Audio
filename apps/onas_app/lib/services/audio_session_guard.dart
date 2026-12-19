import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';

import '../controllers/player_controller.dart';

/// Centralizes `audio_session` interruption (`pause` / speech-friendly `duck`)
/// and noisy route-change (`becomingNoisy`) handling across all audio backends.
class AudioSessionGuard {
  AudioSessionGuard({
    required bool Function() isPlaying,
    required VoidCallback onPause,
    required VoidCallback onResume,
    required Stream<AudioInterruptionEvent> interruptionStream,
    required Stream<void> becomingNoisyStream,
    Listenable? playbackListenable,
    Future<bool> Function(bool active)? onSetActive,
  }) : _isPlaying = isPlaying,
       _onPause = onPause,
       _onResume = onResume,
       _playbackListenable = playbackListenable,
       _onSetActive = onSetActive {
    _interruptionSub = interruptionStream.listen(_handleInterruption);
    _noisySub = becomingNoisyStream.listen((_) => _handleBecomingNoisy());
    _playbackListenable?.addListener(_handlePlaybackStateChanged);
    _syncAudioFocus();
  }

  /// Binds [AudioSessionGuard] to a live [AudioSession] and [PlayerController].
  factory AudioSessionGuard.bind({
    required AudioSession session,
    required PlayerController controller,
  }) {
    return AudioSessionGuard(
      isPlaying: () => controller.isPlaying,
      onPause: () {
        if (controller.isPlaying) {
          controller.togglePlayPause();
        }
      },
      onResume: () {
        if (!controller.isPlaying) {
          controller.togglePlayPause();
        }
      },
      interruptionStream: session.interruptionEventStream,
      becomingNoisyStream: session.becomingNoisyEventStream,
      playbackListenable: controller,
      onSetActive: (active) => session.setActive(active),
    );
  }

  final bool Function() _isPlaying;
  final VoidCallback _onPause;
  final VoidCallback _onResume;
  final Listenable? _playbackListenable;
  final Future<bool> Function(bool active)? _onSetActive;

  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;
  StreamSubscription<void>? _noisySub;
  bool _pausedByInterruption = false;
  bool _applyingSessionAction = false;
  bool _lastActive = false;
  bool _disposed = false;

  bool get pausedByInterruption => _pausedByInterruption;

  void _handleBecomingNoisy() {
    if (_disposed) return;
    _pausedByInterruption = false;
    if (_isPlaying()) {
      _runSessionAction(_onPause);
    }
  }

  void _handleInterruption(AudioInterruptionEvent event) {
    if (_disposed) return;
    if (event.begin) {
      switch (event.type) {
        case AudioInterruptionType.pause:
        case AudioInterruptionType.duck:
          if (_isPlaying()) {
            _pausedByInterruption = true;
            _runSessionAction(_onPause);
          }
          break;
        case AudioInterruptionType.unknown:
          _pausedByInterruption = false;
          if (_isPlaying()) {
            _runSessionAction(_onPause);
          }
          break;
      }
      return;
    }

    final canResume =
        (event.type == AudioInterruptionType.pause ||
            event.type == AudioInterruptionType.duck) &&
        _pausedByInterruption;
    _pausedByInterruption = false;
    if (canResume && !_isPlaying()) {
      _runSessionAction(_onResume);
    }
  }

  void _handlePlaybackStateChanged() {
    if (_disposed) return;
    if (!_applyingSessionAction && _pausedByInterruption) {
      // Any manual play/pause/stop/chapter change while paused by an interruption
      // cancels automatic resume when the interruption later ends.
      _pausedByInterruption = false;
    }
    _syncAudioFocus();
  }

  void _syncAudioFocus() {
    if (_disposed) return;
    final shouldBeActive = _isPlaying();
    if (shouldBeActive == _lastActive) return;
    // Keep focus active while paused by a transient interruption so the OS
    // still delivers the interruption-end event.
    if (!shouldBeActive && _pausedByInterruption) return;
    _lastActive = shouldBeActive;
    final setActive = _onSetActive;
    if (setActive != null) {
      unawaited(
        setActive(shouldBeActive).catchError((Object e) {
          debugPrint('[AudioSessionGuard] setActive($shouldBeActive) failed: $e');
          return false;
        }),
      );
    }
  }

  void _runSessionAction(VoidCallback action) {
    _applyingSessionAction = true;
    try {
      action();
    } finally {
      _applyingSessionAction = false;
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _pausedByInterruption = false;
    _playbackListenable?.removeListener(_handlePlaybackStateChanged);
    if (_lastActive) {
      _lastActive = false;
      final setActive = _onSetActive;
      if (setActive != null) {
        try {
          await setActive(false);
        } catch (e) {
          debugPrint('[AudioSessionGuard] setActive(false) on dispose failed: $e');
        }
      }
    }
    await _interruptionSub?.cancel();
    await _noisySub?.cancel();
  }
}
