import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/student_ai/background_model_download.dart';
import 'package:saber/data/student_ai/resumable_model_file.dart';
import 'package:saber/data/student_ai/study_model_download.dart';

/// Official Qwen3-VL-2B GGUF and its matched projector; both are Apache-2.0.
class VisionModelDownload {
  static const _revision = '52d6c8ffea26cc873ac5ad116f8631268d7eb503';
  static const _items = [
    ('Qwen3VL-2B-Instruct-Q4_K_M.gguf', 1107409952, '089d75c52f4b7ffc56ba998ffc50aae89fcafc755f9e7208aacca281dca6c2ae'),
    ('mmproj-Qwen3VL-2B-Instruct-Q8_0.gguf', 445053216, 'f9a68fabba69c3b81e153367b2c7521030b0fa8bb0de400c9599c8e6725f9c82'),
  ];
  http.Client? _client;
  var cancelled = false;

  void cancel() { cancelled = true; _client?.close(); if (Platform.isAndroid) BackgroundModelDownload.pause(); }
  void detach() { cancelled = true; _client?.close(); }

  Future<String> preferred() async {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/student-model-choice');
    return file.existsSync() ? await file.readAsString() : 'vision';
  }

  Future<void> setPreferred(String value) async {
    if (!const {'vision', 'text', 'custom'}.contains(value) &&
        !RegExp(r'^custom_vision:\d+$').hasMatch(value)) throw ArgumentError.value(value);
    final dir = await getApplicationSupportDirectory();
    await File('${dir.path}/student-model-choice').writeAsString(value, flush: true);
  }

  Future<({String model, String projector})?> cached() async {
    final dir = await getApplicationSupportDirectory();
    final paths = <String>[];
    for (final (name, size, hash) in _items) {
      final file = File('${dir.path}/$name');
      if (Platform.isAndroid) await BackgroundModelDownload.promote(file, size, hash);
      if (!await StudyModelDownload.verified(file, expectedSize: size, expectedHash: hash)) return null;
      paths.add(file.path);
    }
    return (model: paths[0], projector: paths[1]);
  }

  Future<({String model, String projector})> download(void Function(double) progress) async {
    cancelled = false;
    final dir = await getApplicationSupportDirectory();
    var remaining = 0;
    for (final (name, size, hash) in _items) {
      final target = File('${dir.path}/$name');
      if (await StudyModelDownload.verified(target, expectedSize: size, expectedHash: hash)) continue;
      final part = File('${target.path}.part');
      final length = part.existsSync() ? part.lengthSync() : 0;
      if (length == size && await StudyModelDownload.verified(part, expectedSize: size, expectedHash: hash)) continue;
      remaining += length < size ? size - length : size;
    }
    if (remaining > 0 && Platform.isAndroid) {
      const channel = MethodChannel('org.saberstudent.notes/storage');
      final free = await channel.invokeMethod<int>('availableBytes');
      if (free != null && free < remaining + 200 * 1024 * 1024) {
        throw const FileSystemException('存储空间不足：请先释放足够空间再下载图文模型');
      }
    }
    if (cancelled) throw StateError('下载已暂停');
    if (Platform.isAndroid) {
      await BackgroundModelDownload.run(
        items: [for (final (name, size, hash) in _items) (
          target: File('${dir.path}/$name'),
          url: Uri.parse('https://huggingface.co/Qwen/Qwen3-VL-2B-Instruct-GGUF/resolve/$_revision/$name'),
          size: size, hash: hash,
        )], progress: progress, shouldStop: () => cancelled,
      );
      return (model: '${dir.path}/${_items[0].$1}', projector: '${dir.path}/${_items[1].$1}');
    }
    final client = http.Client();
    _client = client;
    final paths = <String>[];
    final total = _items.fold<int>(0, (sum, item) => sum + item.$2);
    var completed = 0;
    try {
      for (final (name, size, hash) in _items) {
        if (cancelled) throw StateError('下载已暂停');
        final target = File('${dir.path}/$name');
        if (!await StudyModelDownload.verified(target, expectedSize: size, expectedHash: hash)) {
          final url = Uri.parse('https://huggingface.co/Qwen/Qwen3-VL-2B-Instruct-GGUF/resolve/$_revision/$name');
          await downloadOne(client: client, target: target, url: url, size: size, hash: hash,
            onBytes: (received) => progress((completed + received) / total));
        }
        paths.add(target.path);
        completed += size;
        progress(completed / total);
      }
      return (model: paths[0], projector: paths[1]);
    } finally {
      _client = null;
      client.close();
    }
  }

  /// Exposed for retry and integrity regression tests.
  static Future<void> downloadOne({
    required http.Client client, required File target, required Uri url,
    required int size, required String hash, required void Function(int) onBytes,
  }) => downloadModelFile(
    client: client, target: target, url: url, size: size, onBytes: onBytes,
    verify: (file) => StudyModelDownload.verified(file, expectedSize: size, expectedHash: hash),
  );
}
