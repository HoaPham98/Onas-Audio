import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/audiobook_repository.dart';
import '../models/bgm_track.dart';
import '../services/background_music_service.dart';
import '../services/bgm_library_store.dart';
import 'player_controller.dart';

/// Coordinates global offline user-imported background music (BGM) state,
/// local storage import/delete, persistence, and playback-lifecycle
/// synchronization with [PlayerController].
class BackgroundMusicController extends ChangeNotifier {
  BackgroundMusicController({
    required this._playerController,
    BackgroundMusicService? service,
    BgmLibraryStore? store,
    this._repository,
    List<BgmTrack> initialTracks = const <BgmTrack>[],
    bool initialEnabled = false,
    String? initialTrackId,
    double initialVolume = 0.2,
  }) : _service = service ?? SoLoudBackgroundMusicService(),
       _store = store ?? LocalBgmLibraryStore(),
       _tracks = List<BgmTrack>.from(initialTracks),
       _enabled = initialEnabled,
       _volume = initialVolume.clamp(0.0, 1.0).toDouble() {
    _selectedTrackId = findBgmTrackById(initialTrackId, tracks: _tracks)?.id;
    if (_selectedTrackId == null) {
      _enabled = false;
    }
    _playerController.addListener(_onPlayerChanged);
    _syncPlayback();
  }

  final PlayerController _playerController;
  final BackgroundMusicService _service;
  final BgmLibraryStore _store;
  final AudiobookRepository? _repository;
  final List<BgmTrack> _tracks;

  bool _enabled;
  String? _selectedTrackId;
  double _volume;
  String? _lastError;
  bool _isImporting = false;
  bool _syncingActive = false;
  int _syncGen = 0;
  bool _disposed = false;

  List<BgmTrack> get tracks => List<BgmTrack>.unmodifiable(_tracks);
  bool get hasTracks => _tracks.isNotEmpty;
  bool get enabled => _enabled && selectedTrack != null;
  String? get selectedTrackId => _selectedTrackId;
  BgmTrack? get selectedTrack =>
      findBgmTrackById(_selectedTrackId, tracks: _tracks);
  double get volume => _volume;
  String? get lastError => _lastError;
  bool get isImporting => _isImporting;
  bool get isPlaying => _service.isPlaying;

  /// Opens the system file picker for `.ogg` or `.mp3` files and imports the
  /// chosen track into private app storage. Returns the imported [BgmTrack],
  /// or `null` if cancelled or failed.
  Future<BgmTrack?> importTrackFromPicker() async {
    if (_disposed || _isImporting) return null;
    String? pickedPath;
    try {
      pickedPath = await _store.pickAudioFilePath();
    } catch (e) {
      _lastError = 'Không thể mở trình chọn file nhạc nền.';
      debugPrint('[BackgroundMusicController] pickAudioFilePath failed: $e');
      notifyListeners();
      return null;
    }
    if (pickedPath == null || pickedPath.trim().isEmpty) return null;
    return importTrackFromPath(pickedPath);
  }

  /// Copies a local `.ogg` or `.mp3` file at [sourcePath] into private app
  /// storage, appends it to the global BGM library, and persists it.
  Future<BgmTrack?> importTrackFromPath(
    String sourcePath, {
    String? titleOverride,
  }) async {
    if (_disposed) return null;
    if (!isSupportedBgmPath(sourcePath)) {
      _lastError = 'Chỉ hỗ trợ file nhạc nền .ogg hoặc .mp3.';
      notifyListeners();
      return null;
    }
    _isImporting = true;
    _lastError = null;
    notifyListeners();
    try {
      final track = await _store.importFromPath(
        sourcePath,
        titleOverride: titleOverride,
      );
      if (_disposed) return null;
      _tracks.add(track);
      _isImporting = false;
      notifyListeners();
      unawaited(_repository?.saveBgmLibrary(_tracks));
      return track;
    } catch (e) {
      if (_disposed) return null;
      _isImporting = false;
      _lastError = 'Không thể nhập file nhạc nền. Vui lòng kiểm tra file.';
      debugPrint('[BackgroundMusicController] importFromPath failed: $e');
      notifyListeners();
      return null;
    }
  }

  /// Deletes an imported track by [trackId] and removes its stored copy. If the
  /// deleted track was active, BGM stops, unloads, and disables cleanly.
  Future<void> deleteTrack(String trackId) async {
    if (_disposed) return;
    final index = _tracks.indexWhere((t) => t.id == trackId);
    if (index < 0) return;
    final removed = _tracks.removeAt(index);
    final wasSelected = _selectedTrackId == trackId;
    if (wasSelected) {
      _selectedTrackId = null;
      _enabled = false;
      _syncGen++;
      _syncingActive = false;
    }
    _lastError = null;
    notifyListeners();

    if (wasSelected) {
      unawaited(_repository?.saveBgmEnabled(false));
      unawaited(_repository?.saveBgmTrackId(null));
      try {
        await _service.fadeOutAndPause();
        await _service.stopAndUnload();
      } catch (e) {
        debugPrint('[BackgroundMusicController] stop on delete failed: $e');
      }
    }
    unawaited(_repository?.saveBgmLibrary(_tracks));
    try {
      await _store.deleteFile(removed.filePath);
    } catch (e) {
      debugPrint('[BackgroundMusicController] deleteFile failed: $e');
    }
  }

  /// Selects an imported [trackId] and enables BGM, or passes `null` to turn off.
  Future<void> selectTrack(String? trackId) async {
    if (_disposed) return;
    _lastError = null;

    if (trackId == null) {
      final changed = _enabled || _selectedTrackId != null;
      _enabled = false;
      _selectedTrackId = null;
      if (changed) notifyListeners();
      unawaited(_repository?.saveBgmEnabled(false));
      unawaited(_repository?.saveBgmTrackId(null));
      _syncGen++;
      _syncingActive = false;
      try {
        await _service.fadeOutAndPause();
        await _service.stopAndUnload();
      } catch (e) {
        debugPrint('[BackgroundMusicController] stop failed: $e');
      }
      return;
    }

    final track = findBgmTrackById(trackId, tracks: _tracks);
    if (track == null) return;

    _selectedTrackId = track.id;
    _enabled = true;
    notifyListeners();
    unawaited(_repository?.saveBgmEnabled(true));
    unawaited(_repository?.saveBgmTrackId(track.id));
    await _syncPlayback(forceTrackSwitch: true);
  }

  /// Toggles BGM off (without clearing selection) or on with the active/first track.
  Future<void> setEnabled(bool enabled) async {
    if (_disposed) return;
    if (!enabled) {
      if (!_enabled) return;
      _enabled = false;
      notifyListeners();
      unawaited(_repository?.saveBgmEnabled(false));
      await _syncPlayback();
      return;
    }

    if (_tracks.isEmpty) return;
    _selectedTrackId ??= _tracks.first.id;
    _enabled = true;
    _lastError = null;
    notifyListeners();
    unawaited(_repository?.saveBgmEnabled(true));
    unawaited(_repository?.saveBgmTrackId(_selectedTrackId));
    await _syncPlayback();
  }

  /// Updates BGM loudness (`0.0–1.0`) immediately and persists globally.
  void setVolume(double value) {
    if (_disposed) return;
    final clamped = value.clamp(0.0, 1.0).toDouble();
    if ((_volume - clamped).abs() < 1e-4) return;
    _volume = clamped;
    notifyListeners();
    unawaited(_service.setVolume(clamped));
    unawaited(_repository?.saveBgmVolume(clamped));
  }

  void _onPlayerChanged() {
    if (_disposed) return;
    unawaited(_syncPlayback());
  }

  Future<void> _syncPlayback({bool forceTrackSwitch = false}) async {
    if (_disposed) return;
    final track = selectedTrack;
    final shouldPlay = _playerController.isPlaying && _enabled && track != null;

    if (!forceTrackSwitch && shouldPlay == _syncingActive) return;
    _syncingActive = shouldPlay;
    final gen = ++_syncGen;

    if (shouldPlay) {
      try {
        await _service.playOrResume(track: track, volume: _volume);
        if (_disposed || gen != _syncGen) return;
        if (_lastError != null) {
          _lastError = null;
          notifyListeners();
        }
      } catch (e) {
        if (_disposed || gen != _syncGen) return;
        _syncingActive = false;
        _lastError = 'Không thể phát nhạc nền "${track.title}".';
        debugPrint('[BackgroundMusicController] playOrResume failed: $e');
        notifyListeners();
      }
      return;
    }

    try {
      await _service.fadeOutAndPause();
    } catch (e) {
      debugPrint('[BackgroundMusicController] fadeOutAndPause failed: $e');
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _syncGen++;
    _playerController.removeListener(_onPlayerChanged);
    unawaited(_service.dispose());
    super.dispose();
  }
}
