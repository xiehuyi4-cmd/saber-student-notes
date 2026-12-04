import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/student_ai/student_ai_dialog.dart';
import 'package:saber/data/student_ai/study_engine.dart';

class FakeVisionEngine extends StudyEngine {
  FakeVisionEngine({this.bad = false}) { hasVision = true; }
  final bool bad;
  var scanned = 0;
  var generated = 0;
  @override
  Stream<String> generate({required String prompt, required int maxTokens, Uint8List? image}) async* {
    if (image != null) {
      scanned++;
      yield bad ? '\uFFFD\uFFFD\uFFFD' : '题目 ${scanned}：1 + 1 = 2';
    } else {
      generated++;
      yield '知识点和解析：1 + 1 = 2';
    }
  }
  @override
  Future<void> dispose() async {}
}

void main() {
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
    await tester.pumpAndSettle();
    expect(captured, [0, 1]);
    expect(model.scanned, 2);
    expect(model.generated, greaterThanOrEqualTo(1));
    expect(find.textContaining('已扫描并生成结果'), findsOneWidget);
    expect(find.textContaining('知识点和解析'), findsOneWidget);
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
    await tester.pumpAndSettle();
    expect(model.scanned, 1);
    expect(model.generated, 0);
    expect(find.textContaining('扫描未完成'), findsOneWidget);
  });
}
