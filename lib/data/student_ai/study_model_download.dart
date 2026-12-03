import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Optional official Qwen2.5 1.5B Q4 model, kept separately from the app.
class StudyModelDownload {
  static const size = 1117320736;
  static const hash = '6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e';
  static final uri = Uri.parse('https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf');

  static Future<bool> isDownloaded() async {
    final dir = await getApplicationSupportDirectory();
    final target = File('${dir.path}/qwen2.5-1.5b-instruct-q4_k_m.gguf');
    return verified(target);
  }

  /// The marker is only an optimisation: a changed file is hashed again.
  static Future<bool> verified(File file, {int expectedSize = size, String expectedHash = hash}) async {
    if (!await file.exists()) return false;
    final stat = await file.stat();
    if (stat.size != expectedSize) return false;
    final marker = File('${file.path}.verified');
    final signature = '$expectedHash:${stat.size}:${stat.modified.microsecondsSinceEpoch}';
    try {
      if (await marker.exists() && await marker.readAsString() == signature) {
        return true;
      }
      if (!await _valid(file, expectedSize: expectedSize, expectedHash: expectedHash)) return false;
      // Check that the file did not change while being hashed.
      final after = await file.stat();
      if (after.size != stat.size || after.modified != stat.modified) return false;
      await marker.writeAsString(signature, flush: true);
      return true;
    } on FileSystemException {
      return false;
    }
  }

  static Future<String> download(void Function(double) progress) async {
    final dir = await getApplicationSupportDirectory();
    final target = File('${dir.path}/qwen2.5-1.5b-instruct-q4_k_m.gguf');
    if (await verified(target)) return target.path;
    final temp = File('${target.path}.part');
    final client = http.Client();
    try {
      final response = await client.send(http.Request('GET', uri)).timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) throw HttpException('HTTP ${response.statusCode}');
      final output = temp.openWrite();
      var received = 0;
      var lastPercent = -1;
      try {
        await output.addStream(response.stream.timeout(const Duration(minutes: 2)).map((chunk) {
          received += chunk.length;
          if (received > size) throw const FormatException('模型文件大小异常');
          final percent = received * 100 ~/ size;
          if (percent != lastPercent) {
            lastPercent = percent;
            progress(received / size);
          }
          return chunk;
        }));
      } finally {
        await output.close();
      }
      if (!await _valid(temp)) throw const FormatException('模型完整性校验失败');
      if (target.existsSync()) await target.delete();
      await temp.rename(target.path);
      if (!await verified(target)) throw const FormatException('模型校验标记保存失败');
      return target.path;
    } finally {
      client.close();
      if (temp.existsSync()) await temp.delete();
    }
  }

  static Future<bool> _valid(File file, {int expectedSize = size, String expectedHash = hash}) async =>
      await file.length() == expectedSize && (await sha256.bind(file.openRead()).first).toString() == expectedHash;
}
