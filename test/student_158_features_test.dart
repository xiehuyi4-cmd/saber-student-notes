import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/editor/student_scratchpad.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/components/toolbar/editor_page_manager.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/student_ai/study_exam_pdf.dart';
import 'package:saber/data/student_ai/study_review_store.dart';
import 'package:saber/data/student_batch_import.dart';
import 'package:saber/data/student_scratchpad_store.dart';
import 'package:saber/data/student_trash.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:sbn/tool_id.dart';

import 'utils/test_mock_channel_handlers.dart';

final _tinyPng = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFUlEQVR4nGP8//8/AzbAhFV00EoAAFbUAw037MyjAAAAAElFTkSuQmCC',
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupMockPathProvider();
  setupMockPrinting();
  setupMockWindowManager();
  FlavorConfig.setup();
  setUpAll(() => FileManager.init(shouldWatchRootDirectory: false));

  test('StudentTrash moves note+assets to trash, removes pin, and restores cleanly', () async {
    await StudentTrash.emptyTrash();
    const notePath = '/测试回收站/物理错题';
    final core = EditorCoreInfo(filePath: notePath)..pages = [EditorPage()];
    final (bson, _) = core.saveToBinary(currentPageIndex: 0);
    core.dispose();

    await FileManager.writeFile('$notePath${Editor.extension}', bson, awaitWrite: true);
    await FileManager.writeFile('$notePath${Editor.extension}.p', _tinyPng, awaitWrite: true);
    stows.pinnedNotes.value = [notePath];

    final trashed = await StudentTrash.moveToTrash(notePath);
    expect(trashed, isNotNull);
    expect(FileManager.doesFileExist('$notePath${Editor.extension}'), isFalse);
    expect(stows.pinnedNotes.value, isNot(contains(notePath)));

    final listed = await StudentTrash.listItems();
    expect(listed.any((item) => item.id == trashed!.id), isTrue);

    final restoredPath = await StudentTrash.restoreItem(trashed!.id);
    expect(restoredPath, notePath);
    expect(FileManager.doesFileExist('$notePath${Editor.extension}'), isTrue);
    expect(FileManager.doesFileExist('$notePath${Editor.extension}.p'), isTrue);

    await FileManager.deleteFile('$notePath${Editor.extension}', alsoUpload: false);
    await StudentTrash.emptyTrash();
  });

  test('StudentBatchImport writes cover thumbnail .sbn2.p when provided', () async {
    final result = await StudentBatchImport.importFiles(
      [
        BatchImportItem(
          name: '封面测试.pdf',
          readBytes: () async => Uint8List.fromList(utf8.encode('%PDF-1.4\n')),
        ),
      ],
      parentDir: '/封面目录',
      loadPdfPageSizes: (_) async => const [Size(600, 800)],
      renderCoverThumbnail: (_) async => _tinyPng,
    );
    addTearDown(() async {
      for (final p in result.importedPaths) {
        await FileManager.deleteFile('$p${Editor.extension}', alsoUpload: false);
      }
    });

    expect(result.importedCount, 1);
    final imported = result.importedPaths.single;
    expect(FileManager.doesFileExist('$imported${Editor.extension}.p'), isTrue);
  });

  test('Stroke, CircleStroke, and RectangleStroke scale proportionally and invert on undo', () {
    final page = EditorPage();
    final stroke = Stroke(
      color: Colors.black,
      pressureEnabled: false,
      options: StrokeOptions(size: 10),
      pageIndex: 0,
      page: page,
      toolId: ToolId.fountainPen,
    )
      ..addPoint(const Offset(10, 10))
      ..addPoint(const Offset(30, 10));
    final circle = CircleStroke(
      color: Colors.red,
      pressureEnabled: false,
      options: StrokeOptions(size: 4),
      pageIndex: 0,
      page: page,
      toolId: ToolId.shapePen,
      center: const Offset(20, 20),
      radius: 10,
    );
    final rect = RectangleStroke(
      color: Colors.blue,
      pressureEnabled: false,
      options: StrokeOptions(size: 4),
      pageIndex: 0,
      page: page,
      toolId: ToolId.shapePen,
      rect: const Rect.fromLTWH(10, 10, 20, 10),
    );

    const origin = Offset(20, 15);
    stroke.scale(origin, 2.0);
    circle.scale(origin, 2.0);
    rect.scale(origin, 2.0);
    expect(stroke.points.first.x, closeTo(0, 1e-6));
    expect(stroke.points.last.x, closeTo(40, 1e-6));
    expect(stroke.options.size, closeTo(20, 1e-6));
    expect(circle.radius, closeTo(20, 1e-6));
    expect(rect.rect.width, closeTo(40, 1e-6));

    final change = HistoricScale(
      pageIndex: 0,
      strokes: [stroke, circle, rect],
      images: const [],
      origin: origin,
      factor: 2.0,
    );
    final rev = change.reverse();
    expect(rev.factor, closeTo(0.5, 1e-6));
    stroke.scale(rev.origin, rev.factor);
    circle.scale(rev.origin, rev.factor);
    rect.scale(rev.origin, rev.factor);
    expect(stroke.points.first.x, closeTo(10, 1e-6));
    expect(circle.radius, closeTo(10, 1e-6));
    expect(rect.rect.width, closeTo(20, 1e-6));
  });

  test('StudyExamPdf generates valid PDF for both blank-exam and with-solution modes', () async {
    final item = await StudyReviewStore.add(
      category: '错题本',
      subject: '高数',
      tags: const ['洛必达法则'],
      mastery: StudyMastery.needsReview,
      notePath: '/错题本/高数错题集',
      userNote: '注意检查 0/0 型条件',
      aiResult: '先化简等价无穷小再求导',
      imageBytes: _tinyPng,
    );
    addTearDown(() => StudyReviewStore.deleteItem(item.id));

    final examOnly = await StudyExamPdf.generatePdf(
      items: [item],
      title: '高数错题练习卷',
      includeSolutions: false,
    );
    final withSolutions = await StudyExamPdf.generatePdf(
      items: [item],
      title: '高数错题复盘卷',
      includeSolutions: true,
    );
    expect(utf8.decode(examOnly.sublist(0, 5)), '%PDF-');
    expect(utf8.decode(withSolutions.sublist(0, 5)), '%PDF-');
    expect(examOnly.length, greaterThan(200));
    expect(withSolutions.length, greaterThan(200));
  });

  test('StudentScratchpadStore persists multi-page drafts and pattern', () async {
    final data = ScratchpadData(
      pages: [
        [
          ScratchpadStroke(
            colorValue: 0xFFD32F2F,
            strokeWidth: 3.6,
            points: const [Offset(10, 20), Offset(60, 80)],
          ),
        ],
        <ScratchpadStroke>[],
      ],
      currentPage: 1,
      pattern: ScratchpadPaperPattern.lined,
    );
    await StudentScratchpadStore.save(data);
    final loaded = await StudentScratchpadStore.load();
    expect(loaded.pages.length, 2);
    expect(loaded.pages.first.length, 1);
    expect(loaded.pages.first.first.colorValue, 0xFFD32F2F);
    expect(loaded.currentPage, 1);
    expect(loaded.pattern, ScratchpadPaperPattern.lined);
  });

  testWidgets('Editor scratchpad toggles side-dock, draws, minimizes to pill, and restores without breaking editor', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    stows.scratchpadLayout.value = 'auto';
    await tester.pumpWidget(
      TranslationProvider(child: MaterialApp(home: Editor())),
    );
    await tester.pump(const Duration(milliseconds: 600));
    final editor = tester.state<EditorState>(find.byType(Editor));
    addTearDown(editor.cancelAutosaveAndMarkSaved);

    // Open scratchpad via AppBar button.
    await tester.tap(find.byTooltip('打开草稿纸（分屏/浮窗）'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(StudentScratchpadPanel), findsOneWidget);

    // Draw a stroke on scratchpad without making main editor dirty.
    final padRect = tester.getRect(find.byType(StudentScratchpadPanel));
    final draw = await tester.startGesture(
      padRect.center,
      kind: PointerDeviceKind.stylus,
    );
    await draw.moveBy(const Offset(40, 20));
    await draw.up();
    await tester.pump(const Duration(milliseconds: 600));
    expect(editor.coreInfo.pages.first.strokes, isEmpty);

    // Minimize to edge pill and restore.
    await tester.tap(find.byTooltip('最小化成边缘气泡'));
    await tester.pump();
    expect(find.byKey(const ValueKey('scratchpad-restore-pill')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('scratchpad-restore-pill')));
    await tester.pump();
    expect(find.byType(StudentScratchpadPanel), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('EditorPageManager exposes jump input, 3 tabs, and toggles bookmarks', (
    tester,
  ) async {
    stows.noteBookmarks.value = [];
    final core = EditorCoreInfo(filePath: '/书签测试')
      ..pages = [EditorPage(), EditorPage(), EditorPage()];
    addTearDown(core.dispose);

    final controller = TransformationController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          home: Scaffold(
            body: EditorPageManager(
              coreInfo: core,
              currentPageIndex: 1,
              redrawAndSave: () {},
              insertPageAfter: (_) {},
              duplicatePage: (_) {},
              clearPage: (_) {},
              deletePage: (_) {},
              transformationController: controller,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('直达'), findsOneWidget);
    expect(find.text('页面'), findsOneWidget);
    expect(find.text('PDF目录'), findsOneWidget);
    expect(find.text('书签'), findsOneWidget);

    await tester.tap(find.text('书签'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('将当前第 2 页加入书签'));
    await tester.pump();
    expect(stows.noteBookmarks.value, contains('/书签测试|1'));
    stows.noteBookmarks.value = [];
  });

  test('SaberTheme uses minimalist light paper and dark graphite surfaces', () {
    expect(kSaberCardRadius, 12.0);
    final light = SaberTheme.createThemeFromSeed(
      const Color(0xFF335C81),
      Brightness.light,
      TargetPlatform.android,
    );
    final dark = SaberTheme.createThemeFromSeed(
      const Color(0xFF335C81),
      Brightness.dark,
      TargetPlatform.android,
    );
    expect(light.scaffoldBackgroundColor, SaberTheme.lightCanvas);
    expect(light.colorScheme.surface, SaberTheme.lightSurface);
    expect(dark.scaffoldBackgroundColor, SaberTheme.darkCanvas);
    expect(dark.colorScheme.surface, SaberTheme.darkSurface);
  });
}
