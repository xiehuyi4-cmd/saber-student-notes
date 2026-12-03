import 'dart:io';

import 'package:http/http.dart' as http;

/// Keep partial bytes for a later retry; replace a target only after verification.
Future<void> downloadModelFile({
  required http.Client client, required File target, required Uri url,
  required int size, required Future<bool> Function(File) verify,
  required void Function(int) onBytes,
}) async {
  final partial = File('${target.path}.part');
  var existing = partial.existsSync() ? partial.lengthSync() : 0;
  final complete = existing == size && await verify(partial);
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
    if (!await verify(partial)) throw const FormatException('模型完整性校验失败，下次重试将重新下载');
  }
  if (target.existsSync()) await target.delete();
  await partial.rename(target.path);
  final oldMarker = File('${partial.path}.verified');
  final newMarker = File('${target.path}.verified');
  if (newMarker.existsSync()) await newMarker.delete();
  if (oldMarker.existsSync()) await oldMarker.rename(newMarker.path);
}
