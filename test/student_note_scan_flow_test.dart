import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/student_ai/student_ai_dialog.dart';
import 'package:saber/components/student_ai/study_note_picker.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/student_ai/study_engine.dart';
import 'package:saber/data/student_ai/study_note_save.dart';
import 'package:saber/pages/editor/editor.dart';

import 'utils/test_mock_channel_handlers.dart';

class FakeVisionEngine extends StudyEngine {
  new({this.bad = false}) { hasVision = true; }
  final bool bad;
  var scanned = 0;
  var generated = 0;
  @override
  Stream<String> generate({required String prompt, required int maxTokens, Uint8List? image}) async* {
    if (image != null) {
      scanned++;
      yield bad ? '\uFFFD\uFFFD\uFFFD' : '题目 $scanned：1 + 1 = 2';
    } else {
      generated++;
      yield '知识点和解析：1 + 1 = 2';
    }
  }
  @override
  Future<void> dispose() async {}
}

/// Alternates real async time (file I/O, image decoding) with frame pumps.
/// pumpAndSettle cannot be used here: it never lets real I/O finish, and the
/// note picker intentionally keeps a progress bar visible while dialogs open.
Future<void> pumpUntil(WidgetTester tester, Finder finder, {int maxTries = 200}) async {
  for (var i = 0; i < maxTries; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) return;
  }
  final texts = [
    for (final e in find.byType(Text).evaluate()) (e.widget as Text).data ?? (e.widget as Text).textSpan?.toPlainText(),
    for (final e in find.byType(SelectableText).evaluate()) (e.widget as SelectableText).data,
  ];
  fail('Timed out waiting for $finder. Visible text: $texts');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupMockPathProvider();
  setupMockPrinting();
  FlavorConfig.setup();
  setUpAll(() => FileManager.init(shouldWatchRootDirectory: false));

  testWidgets('saved note picker opens scanning actions', (tester) async {
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFUlEQVR4nGP8//8/AzbAhFV00EoAAFbUAw037MyjAAAAAElFTkSuQmCC');
    final path = await tester.runAsync(() => saveStudyNote(input: '测试题', result: '测试解答', sourceImage: png));
    addTearDown(() async => FileManager.deleteFile('$path${Editor.extension}', alsoUpload: false));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: StudyNotePicker())));
    await pumpUntil(tester, find.text(path!));
    expect(find.text(path), findsOneWidget);
    await tester.tap(find.text(path));
    await pumpUntil(tester, find.text('第 1 页'));
    expect(find.text('第 1 页'), findsOneWidget);
    await tester.tap(find.text('第 1 页'));
    await pumpUntil(tester, find.textContaining('扫描本页错题'));
    expect(find.textContaining('扫描本页错题'), findsOneWidget);
    expect(find.textContaining('扫描整本并总结知识点'), findsOneWidget);
    // Captured images schedule a 5 second delayed unload; let it fire.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });
  testWidgets('scans both pages and summarizes without pasting', (tester) async {
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFUlEQVR4nGP8//8/AzbAhFV00EoAAFbUAw037MyjAAAAAElFTkSuQmCC');
    final model = FakeVisionEngine();
    final captured = <int>[];
    await tester.pumpWidget(MaterialApp(home: StudentAiDialog(
      sourceImage: png, sourceReference: '/力学', pageCount: 2,
      capturePage: (i) async { captured.add(i); return png; },
      testEngine: model, skipModelRestore: true,
    )));
    final scan = find.text('扫描整本并总结知识点（2 页）');
    await tester.ensureVisible(scan);
    await tester.tap(scan);
    await pumpUntil(tester, find.textContaining('已扫描并生成结果'));
    expect(captured, [0, 1]);
    expect(model.scanned, 2);
    expect(model.generated, greaterThanOrEqualTo(1));
    expect(find.textContaining('已扫描并生成结果'), findsOneWidget);
    // Shown in both the output field and the formula preview.
    expect(find.textContaining('知识点和解析'), findsWidgets);
  });

  testWidgets('failed image recognition cannot silently generate an answer', (tester) async {
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFUlEQVR4nGP8//8/AzbAhFV00EoAAFbUAw037MyjAAAAAElFTkSuQmCC');
    final model = FakeVisionEngine(bad: true);
    await tester.pumpWidget(MaterialApp(home: StudentAiDialog(
      sourceImage: png, testEngine: model, skipModelRestore: true,
    )));
    final scan = find.text('扫描本页并整理错题');
    await tester.ensureVisible(scan);
    await tester.tap(scan);
    await pumpUntil(tester, find.textContaining('扫描未完成'));
    expect(model.scanned, 1);
    expect(model.generated, 0);
    expect(find.textContaining('扫描未完成'), findsOneWidget);
  });
}
