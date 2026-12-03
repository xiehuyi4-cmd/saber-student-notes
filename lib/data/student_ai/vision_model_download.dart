import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/student_ai/study_model_download.dart';

/// Official Qwen3-VL-2B GGUF and its matched projector; both are Apache-2.0.
class VisionModelDownload {
  static const _revision = '52d6c8ffea26cc873ac5ad116f8631268d7eb503';
  static const _items = [
    ('Qwen3VL-2B-Instruct-Q4_K_M.gguf', 1107409952, '089d75c52f4b7ffc56ba998ffc50aae89fcafc755f9e7208aacca281dca6c2ae'),
    ('mmproj-Qwen3VL-2B-Instruct-Q8_0.gguf', 445053216, 'f9a68fabba69c3b81e153367b2c7521030b0fa8bb0de400c9599c8e6725f9c82'),
  ];
  http.Client? _client;

  void cancel() => _client?.close();

  Future<String> preferred() async {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/student-model-choice');
    return file.existsSync() ? await file.readAsString() : 'vision';
  }

  Future<void> setPreferred(String value) async {
    if (!const {'vision', 'text', 'custom'}.contains(value)) throw ArgumentError.value(value);
    final dir = await getApplicationSupportDirectory();
    await File('${dir.path}/student-model-choice').writeAsString(value, flush: true);
  }

  Future<({String model, String projector})?> cached() async {
    final dir = await getApplicationSupportDirectory();
    final paths = <String>[];
    for (final (name, size, hash) in _items) {
      final file = File('${dir.path}/$name');
      if (!await StudyModelDownload.verified(file, expectedSize: size, expectedHash: hash)) return null;
      paths.add(file.path);
    }
    return (model: paths[0], projector: paths[1]);
  }

  Future<({String model, String projector})> download(void Function(double) progress) async {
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
    final client = http.Client();
    _client = client;
    final paths = <String>[];
    final total = _items.fold<int>(0, (sum, item) => sum + item.$2);
    var completed = 0;
    try {
      for (final (name, size, hash) in _items) {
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

  /// Download one verified file, retaining a partial file after interruption.
  static Future<void> downloadOne({
    required http.Client client, required File target, required Uri url,
    required int size, required String hash, required void Function(int) onBytes,
  }) async {
    final partial = File('${target.path}.part');
    var existing = partial.existsSync() ? partial.lengthSync() : 0;
    final complete = existing == size &&
        await StudyModelDownload.verified(partial, expectedSize: size, expectedHash: hash);
    if (!complete) {
      if (existing >= size) existing = 0;
      final request = http.Request('GET', url);
      if (existing > 0) request.headers['Range'] = 'bytes=$existing-';
      final response = await client.send(request).timeout(const Duration(seconds: 45));
      if (response.statusCode == 200) {
        existing = 0;
      } else if (response.statusCode != 206 ||
          !(response.headers['content-range'] ?? '').startsWith('bytes $existing-')) {
        throw HttpException('模型下载服务器返回 HTTP ${response.statusCode}');
      }
      final output = partial.openWrite(mode: existing == 0 ? FileMode.write : FileMode.append);
      var received = existing;
      var lastPercent = -1;
      try {
        await output.addStream(response.stream.timeout(const Duration(minutes: 2)).map((chunk) {
          received += chunk.length;
          if (received > size) throw const FormatException('模型文件大小异常');
          final percent = received * 100 ~/ size;
          if (percent != lastPercent) { lastPercent = percent; onBytes(received); }
          return chunk;
        }));
      } finally {
        await output.close();
      }
      if (!await StudyModelDownload.verified(partial, expectedSize: size, expectedHash: hash)) {
        throw const FormatException('模型完整性校验失败，下次重试将重新下载');
      }
    }
    if (target.existsSync()) await target.delete();
    await partial.rename(target.path);
    final oldMarker = File('${partial.path}.verified');
    final newMarker = File('${target.path}.verified');
    if (newMarker.existsSync()) await newMarker.delete();
    if (oldMarker.existsSync()) await oldMarker.rename(newMarker.path);
  }
}
