import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/editor/editor.dart';

class TrashNoteItem {
  const new({
    required this.id,
    required this.originalPath,
    required this.extension,
    required this.deletedAt,
    required this.files,
  });

  final String id;
  final String originalPath;
  final String extension;
  final DateTime deletedAt;
  final List<String> files;

  String get displayName =>
      originalPath.substring(originalPath.lastIndexOf('/') + 1);

  Map<String, dynamic> toJson() => {
    'id': id,
    'originalPath': originalPath,
    'extension': extension,
    'deletedAt': deletedAt.toIso8601String(),
    'files': files,
  };

  factory fromJson(Map<String, dynamic> json) => TrashNoteItem(
    id: (json['id'] as String?) ?? '',
    originalPath: (json['originalPath'] as String?) ?? '/未命名',
    extension: (json['extension'] as String?) ?? Editor.extension,
    deletedAt:
        DateTime.tryParse((json['deletedAt'] as String?) ?? '') ??
        DateTime.now(),
    files: [
      for (final item in (json['files'] as List<dynamic>? ?? const []))
        item.toString(),
    ],
  );
}

/// Local Recycle Bin stored in Application Support (isolated from Saber's
/// documents folder and sync directory so deleted notes never pollute sync).
abstract class StudentTrash {
  static var _seq = 0;

  static Future<Directory> trashDirectory() async {
    Directory root;
    try {
      root = await getApplicationSupportDirectory();
    } catch (_) {
      root = Directory.systemTemp;
    }
    final dir = Directory(p.join(root.path, 'student_trash'));
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Moves a Saber note (and all its numbered assets + `.p` thumbnail) into
  /// the local Recycle Bin, then removes it from Saber's documents directory.
  static Future<TrashNoteItem?> moveToTrash(String notePath) async {
    final normalized = notePath.startsWith('/') ? notePath : '/$notePath';
    final ext = FileManager.doesFileExist(normalized + Editor.extensionOldJson)
        ? Editor.extensionOldJson
        : Editor.extension;
    final mainFile = FileManager.getFile(normalized + ext);
    if (!mainFile.existsSync()) return null;

    final now = DateTime.now();
    final id = '${now.microsecondsSinceEpoch}_${_seq++}';
    final root = await trashDirectory();
    final itemDir = Directory(p.join(root.path, id));
    await itemDir.create(recursive: true);

    final copiedNames = <String>[];

    Future<void> copyIfExists(File src, String storedName) async {
      if (!src.existsSync()) return;
      final bytes = await src.readAsBytes();
      await File(p.join(itemDir.path, storedName)).writeAsBytes(bytes, flush: true);
      copiedNames.add(storedName);
    }

    await copyIfExists(mainFile, 'main$ext');
    await copyIfExists(FileManager.getFile('$normalized$ext.p'), 'main$ext.p');
    for (var assetIdx = 0; true; assetIdx++) {
      final assetFile = FileManager.getFile('$normalized$ext.$assetIdx');
      if (!assetFile.existsSync()) break;
      await copyIfExists(assetFile, 'main$ext.$assetIdx');
    }

    final item = TrashNoteItem(
      id: id,
      originalPath: normalized,
      extension: ext,
      deletedAt: now,
      files: copiedNames,
    );
    await File(
      p.join(itemDir.path, 'meta.json'),
    ).writeAsString(jsonEncode(item.toJson()), flush: true);

    // Delete original note & its assets from active workspace.
    await FileManager.deleteFile(normalized + ext);
    final preview = FileManager.getFile('$normalized$ext.p');
    if (preview.existsSync()) {
      try {
        await preview.delete();
      } catch (_) {
        // Best-effort preview cleanup.
      }
    }

    // Remove from pinned notes if pinned.
    if (stows.pinnedNotes.value.contains(normalized)) {
      stows.pinnedNotes.value = [
        for (final pinned in stows.pinnedNotes.value)
          if (pinned != normalized) pinned,
      ];
    }

    return item;
  }

  static Future<List<TrashNoteItem>> listItems() async {
    final root = await trashDirectory();
    if (!root.existsSync()) return const [];
    final items = <TrashNoteItem>[];
    for (final entity in root.listSync(followLinks: false)) {
      if (entity is! Directory) continue;
      final metaFile = File(p.join(entity.path, 'meta.json'));
      if (!metaFile.existsSync()) continue;
      try {
        final json =
            jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>;
        items.add(TrashNoteItem.fromJson(json));
      } catch (_) {
        // Ignore corrupted trash entry.
      }
    }
    items.sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
    return items;
  }

  /// Restores a trashed note back to its original path (or suffixed unique
  /// path if a note with the same name was created in the meantime).
  static Future<String?> restoreItem(String id) async {
    final root = await trashDirectory();
    final itemDir = Directory(p.join(root.path, id));
    final metaFile = File(p.join(itemDir.path, 'meta.json'));
    if (!metaFile.existsSync()) return null;

    final item = TrashNoteItem.fromJson(
      jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>,
    );
    final targetPath = await FileManager.suffixFilePathToMakeItUnique(
      item.originalPath,
      intendedExtension: item.extension,
    );

    final mainSrc = File(p.join(itemDir.path, 'main${item.extension}'));
    if (!mainSrc.existsSync()) return null;
    await FileManager.writeFile(
      targetPath + item.extension,
      await mainSrc.readAsBytes(),
      awaitWrite: true,
    );

    for (final fileName in item.files) {
      if (fileName == 'main${item.extension}') continue;
      final src = File(p.join(itemDir.path, fileName));
      if (!src.existsSync()) continue;
      final suffix = fileName.substring('main${item.extension}'.length);
      await FileManager.writeFile(
        '$targetPath${item.extension}$suffix',
        await src.readAsBytes(),
        awaitWrite: true,
      );
    }

    await itemDir.delete(recursive: true);
    return targetPath;
  }

  static Future<void> deletePermanently(String id) async {
    final root = await trashDirectory();
    final itemDir = Directory(p.join(root.path, id));
    if (itemDir.existsSync()) {
      await itemDir.delete(recursive: true);
    }
  }

  static Future<void> emptyTrash() async {
    final root = await trashDirectory();
    if (!root.existsSync()) return;
    for (final entity in root.listSync(followLinks: false)) {
      await entity.delete(recursive: true);
    }
  }
}
