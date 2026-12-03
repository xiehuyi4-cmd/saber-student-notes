import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:saber/data/student_ai/vision_model_download.dart';

void main() {
  test('resumes a partial file and verifies the finished bytes', () async {
    final dir = await Directory.systemTemp.createTemp('vision-download-');
    addTearDown(() => dir.delete(recursive: true));
    final target = File('${dir.path}/model.gguf');
    final bytes = utf8.encode('correct-model-data');
    await File('${target.path}.part').writeAsBytes(bytes.sublist(0, 7));
    final client = MockClient((request) async {
      expect(request.headers['Range'], 'bytes=7-');
      return http.Response.bytes(bytes.sublist(7), 206, headers: {'content-range': 'bytes 7-${bytes.length - 1}/${bytes.length}'});
    });
    addTearDown(client.close);
    await VisionModelDownload.downloadOne(
      client: client, target: target, url: Uri.parse('https://example.org/model'),
      size: bytes.length, hash: sha256.convert(bytes).toString(), onBytes: (_) {},
    );
    expect(await target.readAsBytes(), bytes);
    expect(File('${target.path}.verified').existsSync(), isTrue);
  });

  test('rejects corrupt data without replacing the previous file', () async {
    final dir = await Directory.systemTemp.createTemp('vision-corrupt-');
    addTearDown(() => dir.delete(recursive: true));
    final target = File('${dir.path}/model.gguf');
    await target.writeAsString('previous');
    final client = MockClient((_) async => http.Response('corrupt', 200));
    addTearDown(client.close);
    await expectLater(VisionModelDownload.downloadOne(
      client: client, target: target, url: Uri.parse('https://example.org/model'),
      size: 7, hash: sha256.convert(utf8.encode('correct')).toString(), onBytes: (_) {},
    ), throwsFormatException);
    expect(await target.readAsString(), 'previous');
  });

  test('restarts safely when the server ignores the range header', () async {
    final dir = await Directory.systemTemp.createTemp('vision-restart-');
    addTearDown(() => dir.delete(recursive: true));
    final target = File('${dir.path}/model.gguf');
    final bytes = utf8.encode('complete-model');
    await File('${target.path}.part').writeAsString('old');
    final client = MockClient((request) async {
      expect(request.headers['Range'], 'bytes=3-');
      return http.Response.bytes(bytes, 200);
    });
    addTearDown(client.close);
    await VisionModelDownload.downloadOne(
      client: client, target: target, url: Uri.parse('https://example.org/model'),
      size: bytes.length, hash: sha256.convert(bytes).toString(), onBytes: (_) {},
    );
    expect(await target.readAsBytes(), bytes);
  });
}
