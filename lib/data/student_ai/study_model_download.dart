import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/student_ai/resumable_model_file.dart';
import 'package:saber/data/student_ai/background_model_download.dart';

/// Optional official Qwen2.5 1.5B Q4 model, kept separately from the app.
class StudyModelDownload {
  static const size = 1117320736;
  static const hash = '6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e';
  static final uri = Uri.parse('https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf');
  static http.Client? _client;
  static var cancelled = false;
  static int _generation = 0;
  static void cancel() { cancelled = true; _generation++; _client?.close(); if (Platform.isAndroid) BackgroundModelDownload.pause(); }
  static void detach() { cancelled = true; _generation++; _client?.close(); }

  static Future<bool> isDownloaded() async {
    final dir = await getApplicationSupportDirectory();
    final target = File('${dir.path}/qwen2.5-1.5b-instruct-q4_k_m.gguf');
    if (Platform.isAndroid) await BackgroundModelDownload.promote(target, size, hash);
    return verified(target);
  }

  /// The marker is only an optimisation: a changed file is hashed again.
  static Future<bool> verified(File file, {int expectedSize = size, String expectedHash = hash}) async {
    if (!file.existsSync()) return false;
    final stat = file.statSync();
    if (stat.size != expectedSize) return false;
    final marker = File('${file.path}.verified');
    final signature = '$expectedHash:${stat.size}:${stat.modified.microsecondsSinceEpoch}';
    try {
      if (marker.existsSync() && await marker.readAsString() == signature) {
        return true;
      }
      if (!await _valid(file, expectedSize: expectedSize, expectedHash: expectedHash)) return false;
      // Check that the file did not change while being hashed.
      final after = file.statSync();
      if (after.size != stat.size || after.modified != stat.modified) return false;
      await marker.writeAsString(signature, flush: true);
      return true;
    } on FileSystemException {
      return false;
    }
  }

  static Future<String> download(void Function(double) progress) async {
    cancelled = false;
    final generation = ++_generation;
    final dir = await getApplicationSupportDirectory();
    final target = File('${dir.path}/qwen2.5-1.5b-instruct-q4_k_m.gguf');
    final available = await verified(target);
    if (cancelled) throw StateError('下载已暂停');
    if (available) return target.path;
    final temp = File('${target.path}.part');
    final partialLength = temp.existsSync() ? temp.lengthSync() : 0;
    final partialVerified = partialLength == size && await verified(temp);
    final remaining = partialVerified ? 0 : (partialLength < size ? size - partialLength : size);
    if (remaining > 0 && Platform.isAndroid) {
      const channel = MethodChannel('org.saberstudent.notes/storage');
      final free = await channel.invokeMethod<int>('availableBytes');
      if (free != null && free < remaining + 200 * 1024 * 1024) {
        throw const FileSystemException('存储空间不足：请先释放足够空间再下载文字模型');
      }
    }
    if (cancelled) throw StateError('下载已暂停');
    if (Platform.isAndroid) {
      await BackgroundModelDownload.run(
        items: [(target: target, url: uri, size: size, hash: hash)],
        progress: progress, shouldStop: () => cancelled || generation != _generation,
      );
      return target.path;
    }
    final client = http.Client();
    _client = client;
    try {
      await downloadModelFile(client: client, target: target, url: uri, size: size,
        verify: verified, onBytes: (count) => progress(count / size));
      return target.path;
    } finally {
      _client = null;
      client.close();
    }
  }

  static Future<bool> _valid(File file, {int expectedSize = size, String expectedHash = hash}) async =>
      await file.length() == expectedSize && (await sha256.bind(file.openRead()).first).toString() == expectedHash;
}
