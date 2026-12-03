import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class StudyCustomModel {
  static Future<File> get _target async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/student-custom.gguf');
  }

  static Future<String?> savedPath() async {
    final target = await _target;
    if (target.existsSync()) return target.path;
    final backup = File('${target.path}.previous');
    if (backup.existsSync()) {
      await backup.rename(target.path);
      return target.path;
    }
    return null;
  }

  /// Copy out of the file picker's temporary cache into app-owned storage.
  static Future<String> importModel(String sourcePath) async {
    final source = File(sourcePath);
    final target = await _target;
    if (source.absolute.path == target.absolute.path) return target.path;
    final length = source.lengthSync();
    if (length < 4) throw const FormatException('模型文件过小');
    final header = await source.openRead(0, 4).expand((b) => b).toList();
    if (header.length != 4 || header[0] != 71 || header[1] != 71 || header[2] != 85 || header[3] != 70) {
      throw const FormatException('文件不是 GGUF 模型');
    }
    if (Platform.isAndroid) {
      const channel = MethodChannel('org.saberstudent.notes/storage');
      final free = await channel.invokeMethod<int>('availableBytes');
      if (free != null && free < length + 200 * 1024 * 1024) {
        throw const FileSystemException('存储空间不足，无法保存所选模型');
      }
    }
    final temp = File('${target.path}.part');
    try {
      await savedPath(); // Recover an interrupted replacement before copying.
      await rollbackImport(); // Preserve the last confirmed model after a crash.
      final out = temp.openWrite();
      try {
        await out.addStream(source.openRead());
      } finally {
        await out.close();
      }
      if (temp.lengthSync() != length) throw const FileSystemException('模型复制不完整');
      final backup = File('${target.path}.previous');
      if (target.existsSync()) await target.rename(backup.path);
      try {
        await temp.rename(target.path);
      } catch (_) {
        if (backup.existsSync() && !target.existsSync()) await backup.rename(target.path);
        rethrow;
      }
      return target.path;
    } finally {
      if (temp.existsSync()) await temp.delete();
    }
  }

  static Future<void> confirmImport() async {
    final target = await _target;
    final backup = File('${target.path}.previous');
    if (backup.existsSync()) await backup.delete();
  }

  static Future<bool> rollbackImport() async {
    final target = await _target;
    final backup = File('${target.path}.previous');
    if (!backup.existsSync()) return false;
    if (target.existsSync()) await target.delete();
    await backup.rename(target.path);
    return true;
  }
}
