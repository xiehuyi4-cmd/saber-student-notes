import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

typedef VisionPaths = ({String model, String projector, String id});

/// Keep each pair in a separate app-owned directory so replacing one cannot
/// damage the previously selected pair.
class CustomVisionModel {
  static Future<Directory> _root() async {
    final dir = await getApplicationSupportDirectory();
    return Directory('${dir.path}/student-vision-models');
  }

  static Future<VisionPaths?> load(String id) async {
    if (!RegExp(r'^\d+$').hasMatch(id)) return null;
    final root = await _root();
    final dir = Directory('${root.path}/$id');
    final model = File('${dir.path}/model.gguf');
    final projector = File('${dir.path}/projector.gguf');
    if (!model.existsSync() || !projector.existsSync()) return null;
    return (model: model.path, projector: projector.path, id: id);
  }

  static Future<VisionPaths> importPair(String modelPath, String projectorPath, void Function(double) progress) async {
    final sources = [File(modelPath), File(projectorPath)];
    final sizes = <int>[];
    for (final file in sources) {
      final length = file.lengthSync();
      if (length < 4) throw const FormatException('模型文件过小');
      final header = await file.openRead(0, 4).expand((bytes) => bytes).toList();
      if (header.length != 4 || header[0] != 71 || header[1] != 71 || header[2] != 85 || header[3] != 70) {
        throw const FormatException('请选择 GGUF 格式的模型和投影文件');
      }
      sizes.add(length);
    }
    final total = sizes[0] + sizes[1];
    if (Platform.isAndroid) {
      const channel = MethodChannel('org.saberstudent.notes/storage');
      final free = await channel.invokeMethod<int>('availableBytes');
      if (free != null && free < total + 200 * 1024 * 1024) {
        throw const FileSystemException('存储空间不足，无法保存图文模型和投影文件');
      }
    }
    final root = await _root();
    await root.create(recursive: true);
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final dir = Directory('${root.path}/$id');
    await dir.create();
    final targets = [File('${dir.path}/model.gguf'), File('${dir.path}/projector.gguf')];
    var completed = 0;
    try {
      for (var i = 0; i < sources.length; i++) {
        final expected = await sha256.bind(sources[i].openRead()).first;
        final out = targets[i].openWrite();
        var written = 0;
        try {
          await out.addStream(sources[i].openRead().map((bytes) {
            written += bytes.length;
            progress((completed + written) / total);
            return bytes;
          }));
        } finally {
          await out.close();
        }
        if (written != sizes[i] || await sha256.bind(targets[i].openRead()).first != expected) {
          throw const FileSystemException('模型文件复制校验失败');
        }
        completed += sizes[i];
      }
      return (model: targets[0].path, projector: targets[1].path, id: id);
    } catch (_) {
      for (final file in targets) { if (file.existsSync()) await file.delete(); }
      if (dir.existsSync()) await dir.delete();
      rethrow;
    }
  }
}
