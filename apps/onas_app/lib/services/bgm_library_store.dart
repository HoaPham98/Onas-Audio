import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/bgm_track.dart';

/// Mockable storage contract for copying and deleting user-imported offline
/// background music files under private application storage.
abstract class BgmLibraryStore {
  /// Opens a system file picker filtered to `.ogg` and `.mp3` files.
  /// Returns `null` when cancelled.
  Future<String?> pickAudioFilePath();

  /// Copies [sourcePath] into private app storage and returns the created
  /// [BgmTrack] metadata. Throws [ArgumentError] for unsupported extensions
  /// and [FileSystemException] if the file cannot be read or copied.
  Future<BgmTrack> importFromPath(String sourcePath, {String? titleOverride});

  /// Deletes the stored file at [filePath] if it exists.
  Future<void> deleteFile(String filePath);
}

/// Default [BgmLibraryStore] persisting copied files under
/// `<app_support_dir>/bgm/`.
class LocalBgmLibraryStore implements BgmLibraryStore {
  LocalBgmLibraryStore({
    this._storageDirProvider,
    this._filePicker,
  });

  final Future<Directory> Function()? _storageDirProvider;
  final Future<String?> Function()? _filePicker;
  int _seq = 0;

  Future<Directory> _ensureBgmDir() async {
    final provider = _storageDirProvider;
    final base = provider != null
        ? await provider()
        : await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'bgm'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  @override
  Future<String?> pickAudioFilePath() async {
    final customPicker = _filePicker;
    if (customPicker != null) {
      return customPicker();
    }
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const <String>['ogg', 'mp3'],
      allowMultiple: false,
      dialogTitle: 'Chọn file nhạc nền (.ogg hoặc .mp3)',
    );
    if (result == null || result.files.isEmpty) return null;
    return result.files.single.path;
  }

  @override
  Future<BgmTrack> importFromPath(
    String sourcePath, {
    String? titleOverride,
  }) async {
    final trimmed = sourcePath.trim();
    if (!isSupportedBgmPath(trimmed)) {
      throw ArgumentError.value(
        sourcePath,
        'sourcePath',
        'Chỉ hỗ trợ file nhạc nền .ogg hoặc .mp3.',
      );
    }

    final srcFile = File(trimmed);
    if (!await srcFile.exists()) {
      throw FileSystemException('Không tìm thấy file nhạc nền.', trimmed);
    }

    final ext = p.extension(trimmed).toLowerCase();
    final id = 'bgm_${DateTime.now().microsecondsSinceEpoch}_${_seq++}';
    final dir = await _ensureBgmDir();
    final destPath = p.join(dir.path, '$id$ext');
    await srcFile.copy(destPath);

    final baseTitle = (titleOverride ?? p.basenameWithoutExtension(trimmed))
        .trim();
    final title = baseTitle.isEmpty ? id : baseTitle;
    final formatLabel = ext == '.ogg' ? 'OGG' : 'MP3';

    return BgmTrack(
      id: id,
      title: title,
      filePath: destPath,
      subtitle: formatLabel,
    );
  }

  @override
  Future<void> deleteFile(String filePath) async {
    final file = File(filePath);
    if (await file.exists()) {
      await file.delete();
    }
  }
}
