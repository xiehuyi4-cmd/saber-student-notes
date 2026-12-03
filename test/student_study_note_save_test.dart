import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/student_ai/study_note_save.dart';
import 'package:saber/pages/editor/editor.dart';

import 'utils/test_mock_channel_handlers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupMockPathProvider();
  FlavorConfig.setup();
  setUpAll(() => FileManager.init(shouldWatchRootDirectory: false));

  test('saved note reopens with source image and generated text', () async {
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFUlEQVR4nGP8//8/AzbAhFV00EoAAFbUAw037MyjAAAAAElFTkSuQmCC');
    final path = await saveStudyNote(input: '原题 x+1=2', result: '解得 x=1', sourceImage: png);
    final note = await EditorCoreInfo.loadFromFilePath(path);
    try {
      expect(note.pages.first.images.single, isA<PngEditorImage>());
      final text = note.pages.skip(1).map((page) => page.quill.controller.document.toPlainText()).join();
      expect(text, contains('原题 x+1=2'));
      expect(text, contains('解得 x=1'));
    } finally {
      note.dispose();
      await FileManager.deleteFile('$path${Editor.extension}', alsoUpload: false);
    }
  });
}
