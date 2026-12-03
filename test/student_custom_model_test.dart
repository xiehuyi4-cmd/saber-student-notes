import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/student_ai/study_custom_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('imports a durable model and restores the previous one on failed load', () async {
    final dir = await Directory.systemTemp.createTemp('custom-gguf-');
    addTearDown(() => dir.delete(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    final source = File('${dir.path}/source.gguf');
    await source.writeAsString('GGUF old');
    final saved = await StudyCustomModel.importModel(source.path);
    await StudyCustomModel.confirmImport();
    expect(await File(saved).readAsString(), 'GGUF old');
    await source.writeAsString('GGUF new');
    await StudyCustomModel.importModel(source.path);
    await StudyCustomModel.rollbackImport();
    expect(await File(saved).readAsString(), 'GGUF old');
    await source.writeAsString('bad file');
    await expectLater(StudyCustomModel.importModel(source.path), throwsFormatException);
    expect(await File(saved).readAsString(), 'GGUF old');
  });
}
