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
import 'package:saber/data/student_ai/study_review_store.dart';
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
    'home note picker opens studio cropper then tablet clipper workspace',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final path = await tester.runAsync(
        () => saveStudyNote(
          input: '测试题',
          result: '测试解答',
          sourceImage: tinyPng,
          recordForReview: false,
        ),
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
      await pumpUntil(tester, find.textContaining('追加到错题本'));

      expect(find.textContaining('追加到错题本'), findsOneWidget);
      expect(find.text('AI 解析错题'), findsOneWidget);

      // Captured images schedule a 5 second delayed unload; let it fire.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
    },
  );

  testWidgets(
    'offline clipper appends multiple mistakes to one collection notebook without AI key',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      const targetPath = '/错题本/物理错题集';
      addTearDown(
        () async => FileManager.deleteFile(
          '$targetPath${Editor.extension}',
          alsoUpload: false,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: StudentAiDialog(
            sourceImage: tinyPng,
            sourceReference: '/力学 · 第 1 页',
            initialText: '第一题：受力分析漏掉摩擦力',
            initialConfig: const StudyAiConfig(),
          ),
        ),
      );
      await tester.tap(find.text('物理'));
      await tester.tap(find.text('计算失误'));
      await tester.pump();

      final saveBtn = find.text('追加到错题本（物理）');
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await pumpUntil(tester, find.textContaining('已追加到：$targetPath'));

      // Append a second mistake to the exact same collection notebook.
      await tester.tap(saveBtn);
      await pumpUntil(tester, find.textContaining('已追加到：$targetPath'));

      final core = await tester.runAsync(
        () => EditorCoreInfo.loadFromFilePath(targetPath),
      );
      try {
        // Two mistakes × (1 question image page + 1 separate answer page) = 4 content pages
        // (plus Saber's single trailing blank editor page added on load).
        final nonEmpty = core!.pages.where((p) => p.isNotEmpty).toList();
        expect(nonEmpty.length, 4);
        final page1Text = nonEmpty[0].quill.controller.document.toPlainText();
        final page2Text = nonEmpty[1].quill.controller.document.toPlainText();
        expect(page1Text, isNot(contains('受力分析漏掉摩擦力')));
        expect(page2Text, contains('学科：物理'));
        expect(page2Text, contains('计算失误'));
        expect(page2Text, contains('受力分析漏掉摩擦力'));
      } finally {
        core?.dispose();
      }
    },
  );

  testWidgets('review tab masks solution by default and updates mastery state', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final item = await tester.runAsync(
      () => StudyReviewStore.add(
        category: '错题本',
        subject: '数学',
        tags: const ['思路卡壳'],
        mastery: StudyMastery.needsReview,
        notePath: '/错题本/数学错题集',
        userNote: '隐藏的自注提示内容',
        aiResult: r'解法：利用 $a^2+b^2=c^2$',
        imageBytes: tinyPng,
      ),
    );
    addTearDown(() async => StudyReviewStore.deleteItem(item!.id));

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: StudyNotePicker())),
    );
    await tester.tap(find.text('复习错题本（二刷）'));
    await pumpUntil(tester, find.text('展开解析与自注（防剧透遮罩）'));

    // Answer must be hidden before tapping reveal.
    expect(find.textContaining('隐藏的自注提示内容'), findsNothing);

    await tester.tap(find.text('展开解析与自注（防剧透遮罩）').first);
    await tester.pump();
    expect(find.textContaining('隐藏的自注提示内容'), findsOneWidget);

    final masteredChip = find.text('已掌握').first;
    await tester.ensureVisible(masteredChip);
    await tester.tap(masteredChip);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();

    final reloaded = await tester.runAsync(() => StudyReviewStore.loadAll());
    final updated = reloaded!.firstWhere((e) => e.id == item!.id);
    expect(updated.mastery, StudyMastery.mastered);
  });

  testWidgets('BYOK multimodal client streams SSE response with image payload', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    Map<String, dynamic>? sentBody;
    String? sentAuth;
    final mockHttp = MockClient.streaming((request, bodyStream) async {
      sentAuth = request.headers['Authorization'];
      final raw = await bodyStream.bytesToString();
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
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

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
