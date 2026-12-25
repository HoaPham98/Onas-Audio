import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Supported user-imported background music audio file extensions.
const Set<String> kSupportedBgmExtensions = <String>{'.ogg', '.mp3'};

/// Metadata for a user-imported offline background music track stored in
/// private application storage and played via SoLoud.
@immutable
class BgmTrack {
  const BgmTrack({
    required this.id,
    required this.title,
    required this.filePath,
    this.subtitle,
  });

  final String id;
  final String title;
  final String filePath;
  final String? subtitle;

  /// Returns `true` when [filePath] uses a supported `.ogg` or `.mp3` extension.
  bool get hasSupportedFormat => isSupportedBgmPath(filePath);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'filePath': filePath,
    if (subtitle != null) 'subtitle': subtitle,
  };

  static BgmTrack? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final title = raw['title'];
    final filePath = raw['filePath'];
    if (id is! String ||
        id.isEmpty ||
        title is! String ||
        title.isEmpty ||
        filePath is! String ||
        filePath.isEmpty ||
        !isSupportedBgmPath(filePath)) {
      return null;
    }
    final subtitle = raw['subtitle'];
    return BgmTrack(
      id: id,
      title: title,
      filePath: filePath,
      subtitle: subtitle is String && subtitle.isNotEmpty ? subtitle : null,
    );
  }
}

/// Checks whether [filePath] ends with a supported BGM format (`.ogg` or `.mp3`).
bool isSupportedBgmPath(String filePath) {
  final lower = filePath.trim().toLowerCase();
  return kSupportedBgmExtensions.any(lower.endsWith);
}

/// Serializes imported [tracks] to JSON for Drift `AppSettings` storage.
String encodeBgmLibrary(List<BgmTrack> tracks) =>
    jsonEncode(tracks.map((t) => t.toJson()).toList());

/// Parses persisted JSON [raw] into a list of valid [BgmTrack] entries.
List<BgmTrack> decodeBgmLibrary(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const <BgmTrack>[];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const <BgmTrack>[];
    final result = <BgmTrack>[];
    for (final item in decoded) {
      final track = BgmTrack.fromJson(item);
      if (track != null) result.add(track);
    }
    return result;
  } catch (_) {
    return const <BgmTrack>[];
  }
}

/// Looks up a [BgmTrack] by [id] in [tracks], returning `null` when absent.
BgmTrack? findBgmTrackById(String? id, {required List<BgmTrack> tracks}) {
  if (id == null || id.isEmpty) return null;
  for (final track in tracks) {
    if (track.id == id) return track;
  }
  return null;
}
