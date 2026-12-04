import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/student_ai/student_ai_dialog.dart';
import 'package:saber/components/student_ai/study_note_picker.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/student_ai/study_ai_client.dart';
import 'package:saber/data/student_ai/study_ai_config.dart';
import 'package:saber/data/student_ai/study_note_save.dart';
import 'package:saber/pages/editor/editor.dart';

import 'utils/test_mock_channel_handlers.dart';

Future<void> pumpUntil(
  WidgetTester tester,
  Finder finder, {
  int maxTries = 200,
}) async {
  for (var i = 0; i < maxTries; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) return;
  }
  final texts = [
    for (final e in find.byType(Text).evaluate())
      (e.widget as Text).data ?? (e.widget as Text).textSpan?.toPlainText(),
    for (final e in find.byType(SelectableText).evaluate())
      (e.widget as SelectableText).data,
  ];
  fail('Timed out waiting for $finder. Visible text: $texts');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupMockPathProvider();
  setupMockPrinting();
  setupMockFlutterSecureStorage();
  FlavorConfig.setup();
  setUpAll(() => FileManager.init(shouldWatchRootDirectory: false));

  final tinyPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFUlEQVR4nGP8//8/AzbAhFV00EoAAFbUAw037MyjAAAAAElFTkSuQmCC',
  );

  testWidgets(
    'home note picker opens region crop then offline clipper and BYOK actions',
    (tester) async {
      final path = await tester.runAsync(
        () => saveStudyNote(input: '测试题', result: '测试解答', sourceImage: tinyPng),
      );
      addTearDown(
        () async => FileManager.deleteFile(
          '$path${Editor.extension}',
          alsoUpload: false,
        ),
      );

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: StudyNotePicker())),
      );
      await pumpUntil(tester, find.text(path!));
      expect(find.text('按日期范围批量整理'), findsOneWidget);
      await tester.tap(find.text(path));
      await pumpUntil(tester, find.text('第 1 页'));
      await tester.tap(find.text('第 1 页'));
      await pumpUntil(tester, find.text('使用整页'));
      await tester.tap(find.text('使用整页'));
      await pumpUntil(tester, find.textContaining('离线保存到错题本'));

      expect(find.textContaining('离线保存到错题本'), findsOneWidget);
      expect(find.text('AI 解析错题'), findsOneWidget);

      // Captured images schedule a 5 second delayed unload; let it fire.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
    },
  );

  testWidgets('offline mistake clipper saves without any AI API key', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: StudentAiDialog(
          sourceImage: tinyPng,
          sourceReference: '/高数 · 第 1 页',
          initialConfig: const StudyAiConfig(),
        ),
      ),
    );
    await tester.tap(find.text('物理'));
    await tester.tap(find.text('计算失误'));
    await tester.pump();

    final saveBtn = find.text('离线保存到错题本（物理）');
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await pumpUntil(tester, find.textContaining('已离线保存到：/错题本/物理/'));

    final savedText =
        (find
                    .textContaining('已离线保存到：')
                    .evaluate()
                    .first
                    .widget
                as SelectableText)
            .data!;
    final savedPath = savedText.replaceFirst('已离线保存到：', '');
    addTearDown(
      () async => FileManager.deleteFile(
        '$savedPath${Editor.extension}',
        alsoUpload: false,
      ),
    );

    final core = await tester.runAsync(
      () => EditorCoreInfo.loadFromFilePath(savedPath),
    );
    try {
      expect(core!.pages.length, greaterThanOrEqualTo(2));
      final body = core.pages
          .skip(1)
          .map((p) => p.quill.controller.document.toPlainText())
          .join();
      expect(body, contains('学科：物理'));
      expect(body, contains('计算失误'));
    } finally {
      core?.dispose();
    }
  });

  testWidgets('BYOK multimodal client streams SSE response with image payload', (
    tester,
  ) async {
    Map<String, dynamic>? sentBody;
    String? sentAuth;
    final mockHttp = MockClient.streaming((request, _) async {
      sentAuth = request.headers['Authorization'];
      final raw = await request.finalize().bytesToString();
      sentBody = jsonDecode(raw) as Map<String, dynamic>;
      final sse = [
        'data: ${jsonEncode({'choices': [{'delta': {'content': '错因：'}}]})}\n\n',
        'data: ${jsonEncode({'choices': [{'delta': {'content': r'公式 $x=1$ 推导漏项'}}]})}\n\n',
        'data: [DONE]\n\n',
      ].join();
      return http.StreamedResponse(
        Stream.value(utf8.encode(sse)),
        200,
        headers: {'content-type': 'text/event-stream'},
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        home: StudentAiDialog(
          sourceImage: tinyPng,
          testClient: StudyAiClient(httpClient: mockHttp),
          initialConfig: const StudyAiConfig(
            baseUrl: 'https://example.com/v1',
            apiKey: 'sk-test-123',
            model: 'qwen-vl-max',
            supportsVision: true,
          ),
        ),
      ),
    );

    final aiBtn = find.text('AI 解析错题');
    await tester.ensureVisible(aiBtn);
    await tester.tap(aiBtn);
    await pumpUntil(tester, find.textContaining('生成完成'));

    expect(sentAuth, 'Bearer sk-test-123');
    expect(sentBody?['model'], 'qwen-vl-max');
    final messages = sentBody?['messages'] as List<dynamic>;
    final content = (messages.first as Map<String, dynamic>)['content'] as List<dynamic>;
    expect(content.any((part) => (part as Map)['type'] == 'image_url'), isTrue);
    expect(find.textContaining('错因：'), findsWidgets);
  });

  testWidgets('text-only BYOK model refuses image-only request cleanly', (
    tester,
  ) async {
    final mockHttp = MockClient((_) async => throw AssertionError('Should not send'));
    await tester.pumpWidget(
      MaterialApp(
        home: StudentAiDialog(
          sourceImage: Uint8List.fromList(tinyPng),
          testClient: StudyAiClient(httpClient: mockHttp),
          initialConfig: const StudyAiConfig(
            baseUrl: 'https://api.deepseek.com/v1',
            apiKey: 'sk-text-only',
            model: 'deepseek-chat',
            supportsVision: false,
          ),
        ),
      ),
    );

    final aiBtn = find.text('AI 解析错题');
    await tester.ensureVisible(aiBtn);
    await tester.tap(aiBtn);
    await pumpUntil(tester, find.textContaining('未开启识图'));
    expect(find.textContaining('未开启识图'), findsOneWidget);
  });
}
