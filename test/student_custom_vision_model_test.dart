import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/student_ai/custom_vision_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('a local model pair persists and invalid import cannot replace it', () async {
    final dir = await Directory.systemTemp.createTemp('custom-vision-');
    addTearDown(() => dir.delete(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    final model = File('${dir.path}/source-model.gguf');
    final proj = File('${dir.path}/source-proj.gguf');
    await model.writeAsString('GGUF model');
    await proj.writeAsString('GGUF projector');
    final saved = await CustomVisionModel.importPair(model.path, proj.path, (_) {});
    final restored = await CustomVisionModel.load(saved.id);
    expect(restored, isNotNull);
    expect(await File(restored!.model).readAsString(), 'GGUF model');
    expect(await File(restored.projector).readAsString(), 'GGUF projector');
    await proj.writeAsString('bad file');
    await expectLater(CustomVisionModel.importPair(model.path, proj.path, (_) {}), throwsFormatException);
    expect(await File(restored.model).readAsString(), 'GGUF model');
  });
}
