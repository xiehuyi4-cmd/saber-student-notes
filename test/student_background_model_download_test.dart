import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/student_ai/background_model_download.dart';

void main() {
  test('only a complete hash-verified background model becomes usable', () async {
    final dir = await Directory.systemTemp.createTemp('background-model-');
    addTearDown(() => dir.delete(recursive: true));
    final target = File('${dir.path}/model.gguf');
    final staged = File('${target.path}.background');
    const content = 'correct model';
    final hash = sha256.convert(utf8.encode(content)).toString();
    await staged.writeAsString('bad');
    expect(await BackgroundModelDownload.promote(target, content.length, hash), isFalse);
    expect(target.existsSync(), isFalse);
    await staged.writeAsString(content);
    expect(await BackgroundModelDownload.promote(target, content.length, hash), isTrue);
    expect(await target.readAsString(), content);
    await staged.writeAsString('bad');
    expect(await BackgroundModelDownload.promote(target, content.length, hash), isTrue);
    expect(await target.readAsString(), content);
  });
}
