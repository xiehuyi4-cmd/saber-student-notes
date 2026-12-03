import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/student_ai/study_model_download.dart';

void main() {
  test('model marker is invalidated when the file changes', () async {
    final dir = await Directory.systemTemp.createTemp('study-model-');
    addTearDown(() => dir.delete(recursive: true));
    final model = File('${dir.path}/model.gguf');
    const original = 'valid model';
    await model.writeAsString(original);
    final digest = sha256.convert(utf8.encode(original)).toString();
    Future<bool> check() => StudyModelDownload.verified(
      model, expectedSize: original.length, expectedHash: digest,
    );

    expect(await check(), isTrue);
    expect(await File('${model.path}.verified').exists(), isTrue);
    expect(await check(), isTrue);
    await model.writeAsString('wrong model');
    await model.setLastModified(DateTime.now().add(const Duration(seconds: 2)));
    expect(await check(), isFalse);
    await model.writeAsString('bad');
    expect(await check(), isFalse);
  });
}
