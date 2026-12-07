import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/files/file_tree.dart';
import 'package:saber/components/home/grid_folders.dart';
import 'package:saber/components/home/home_layout_button.dart';
import 'package:saber/components/home/move_note_button.dart';
import 'package:saber/components/home/preview_card.dart';
import 'package:saber/components/student_ai/handwriting_recognition_dialog.dart';
import 'package:saber/components/toolbar/selection_bar.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/student_ai/study_ai_client.dart';
import 'package:saber/data/student_ai/study_ai_config.dart';
import 'package:saber/data/student_ai/study_prompts.dart';
import 'package:saber/data/student_folder_style.dart';
import 'package:saber/data/tools/hold_to_shape.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:saber/pages/home/browse.dart';
import 'package:sbn/tool_id.dart';

import 'utils/test_mock_channel_handlers.dart';

/// Valid 1x1 white PNG for deterministic widget tests without blocking on Skia.
final _kTinyPng = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53, 0xDE, 0x00, 0x00, 0x00,
  0x0C, 0x49, 0x44, 0x41, 0x54, 0x08, 0xD7, 0x63, 0xF8, 0xFF, 0xFF, 0x3F,
  0x00, 0x05, 0xFE, 0x02, 0xFE, 0xDC, 0xCC, 0x59, 0xE7, 0x00, 0x00, 0x00,
  0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

class _FakeRecognitionClient extends StudyAiClient {
  new(this.chunks);

  final List<String> chunks;

  @override
  Stream<String> generate({
    required StudyAiConfig config,
    required StudyTask task,
    String text = '',
    List<Uint8List> images = const [],
  }) async* {
    for (final chunk in chunks) {
      yield chunk;
    }
  }
}

Stroke _makeLineStroke() {
  final page = EditorPage(size: const Size(1000, 1400));
  final stroke = Stroke(
    color: Colors.black,
    pressureEnabled: false,
    options: StrokeOptions(size: 5),
    pageIndex: 0,
    page: page,
    toolId: ToolId.fountainPen,
  );
  for (var i = 0; i < 10; i++) {
    stroke.addPoint(Offset(100 + i * 20.0, 200));
  }
  return stroke;
}

Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 25; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
    if (finder.evaluate().isNotEmpty) return;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupMockPathProvider();
  setupMockPrinting();
  setupMockWindowManager();
  FlavorConfig.setup();

  late Directory isolatedRoot;
  late String previousDocsDir;

  setUpAll(() async {
    await FileManager.init(shouldWatchRootDirectory: false);
    previousDocsDir = FileManager.documentsDirectory;
    isolatedRoot = Directory.systemTemp.createTempSync('saber_164_test_');
    FileManager.documentsDirectory = isolatedRoot.path;
  });

  tearDownAll(() {
    FileManager.documentsDirectory = previousDocsDir;
    if (isolatedRoot.existsSync()) {
      isolatedRoot.deleteSync(recursive: true);
    }
  });

  group('StudentFolderStyle path normalization & subject colors', () {
    test('normalizes leading/trailing/duplicate slashes and renames keys', () {
      expect(StudentFolderStyle.normalizeFolderPath(null), '');
      expect(StudentFolderStyle.normalizeFolderPath(''), '');
      expect(StudentFolderStyle.normalizeFolderPath('/'), '');
      expect(StudentFolderStyle.normalizeFolderPath('///'), '');
      expect(StudentFolderStyle.normalizeFolderPath('大学物理/'), '/大学物理');
      expect(
        StudentFolderStyle.normalizeFolderPath('/大学物理//静力学/'),
        '/大学物理/静力学',
      );
      expect(
        StudentFolderStyle.normalizeFolderPath(r'\电工电子\第一章'),
        '/电工电子/第一章',
      );
      expect(StudentFolderStyle.parentFolderOf('/电工电子/练习卷A'), '/电工电子');
      expect(StudentFolderStyle.parentFolderOf('/练习卷A'), '');
      expect(StudentFolderStyle.formatBreadcrumbLabel('/'), '全部笔记');
      expect(
        StudentFolderStyle.formatBreadcrumbLabel('/大学物理/力学'),
        '大学物理 / 力学',
      );

      stows.folderColorsJson.value = 'not-valid-json';
      expect(StudentFolderStyle.colorFor('/大学物理'), isNull);

      const sage = Color(0xFF0F766E);
      StudentFolderStyle.setColor('大学物理/', sage);
      expect(StudentFolderStyle.colorFor('/大学物理'), sage);

      StudentFolderStyle.renameFolderKey('/大学物理', '/高等物理');
      expect(StudentFolderStyle.colorFor('/大学物理'), isNull);
      expect(StudentFolderStyle.colorFor('/高等物理'), sage);

      stows.folderColorsJson.value = '{}';
    });

    test('PreviewCard.formatSubtitle supports optional unfiled label at root', () {
      final now = DateTime(2026, 12, 7, 18, 0);
      final modified = DateTime(2026, 12, 7, 14, 5);
      expect(
        PreviewCard.formatSubtitle('/练习卷A', modified, now: now),
        '今天 14:05',
      );
      expect(
        PreviewCard.formatSubtitle(
          '/练习卷A',
          modified,
          now: now,
          showUnfiledAtRoot: true,
        ),
        '未归类 · 今天 14:05',
      );
    });
  });

  group('MoveNoteDialog & purified FileTree', () {
    testWidgets(
      'MoveNoteDialog shows full readable folder names without GridFolders, selects/navigates cleanly, and guards same-folder moves',
      (tester) async {
        await tester.runAsync(() async {
          await FileManager.createFolder('/大学物理_164');
          await FileManager.createFolder('/大学物理_164/静力学');
          await FileManager.createFolder('/理论力学_164');
          await FileManager.writeFile(
            '/电工电子_164${Editor.extension}',
            Uint8List.fromList([1, 2, 3]),
            awaitWrite: true,
          );
          await FileManager.writeFile(
            '/大学物理_164/普通物理学第8版${Editor.extension}',
            Uint8List.fromList([1, 2, 3]),
            awaitWrite: true,
          );
        });
        addTearDown(() async {
          await tester.runAsync(() async {
            await FileManager.deleteFile('/电工电子_164${Editor.extension}');
            await FileManager.deleteDirectory('/大学物理_164');
            await FileManager.deleteDirectory('/理论力学_164');
          });
        });

        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          TranslationProvider(
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () => MoveNoteButton.openMoveDialog(
                      context,
                      filesToMove: const ['/电工电子_164'],
                      unselectNotes: () {},
                    ),
                    child: const Text('打开移动'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开移动'));
        await tester.pump();
        await _pumpUntilFound(tester, find.text('大学物理_164'));
        await tester.pumpAndSettle();

        // Must never reuse cramped GridFolders inside MoveNoteDialog.
        expect(find.byType(GridFolders), findsNothing);

        // Folder names must be visible with meaningful width.
        final physicsText = find.text('大学物理_164');
        expect(physicsText, findsOneWidget);
        expect(tester.getSize(physicsText).width, greaterThan(30));
        expect(find.text('理论力学_164'), findsOneWidget);

        // Moving to same parent directory (root) is disabled.
        final confirmBtnFinder = find.byKey(
          const ValueKey('move-dialog-confirm-btn'),
        );
        expect(
          tester.widget<FilledButton>(confirmBtnFinder).onPressed,
          isNull,
        );

        // Single tap selects target folder without leaving root.
        await tester.tap(physicsText);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        expect(
          tester.widget<FilledButton>(confirmBtnFinder).onPressed,
          isNotNull,
        );
        expect(
          find.byKey(const ValueKey('move-dialog-target-label')),
          findsOneWidget,
        );

        // Trailing chevron enters subfolder; root breadcrumb returns.
        await tester.tap(find.byKey(const ValueKey('move-enter-大学物理_164')));
        await tester.pump();
        await _pumpUntilFound(tester, find.text('静力学'));
        expect(find.text('静力学'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('move-breadcrumb-root')));
        await tester.pump();
        await _pumpUntilFound(tester, find.text('理论力学_164'));
        expect(find.text('理论力学_164'), findsOneWidget);

        // Verify zero overflow on narrow 360x640 screen.
        tester.view.physicalSize = const Size(360, 640);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'FileTree shows only subject folders without loose document names and works safely without GoRouter',
      (tester) async {
        await tester.runAsync(() async {
          await FileManager.createFolder('/电工测试_164');
          await FileManager.writeFile(
            '/电工测试_164/内部保密讲义${Editor.extension}',
            Uint8List.fromList([1, 2, 3]),
            awaitWrite: true,
          );
          await FileManager.writeFile(
            '/根目录散落资料_164${Editor.extension}',
            Uint8List.fromList([1, 2, 3]),
            awaitWrite: true,
          );
        });
        addTearDown(() async {
          await tester.runAsync(() async {
            await FileManager.deleteFile('/根目录散落资料_164${Editor.extension}');
            await FileManager.deleteDirectory('/电工测试_164');
          });
        });

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: SizedBox(width: 260, child: FileTree())),
          ),
        );
        await _pumpUntilFound(
          tester,
          find.byKey(const ValueKey('sidebar-folder-/电工测试_164')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('sidebar-folder-/电工测试_164')),
          findsOneWidget,
        );
        expect(find.text('电工测试_164'), findsOneWidget);
        expect(find.text('内部保密讲义'), findsNothing);
        expect(find.text('根目录散落资料_164'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('BrowsePage sections, compactList layout & didUpdateWidget', () {
    testWidgets(
      'BrowsePage separates folders & unfiled notes, switches to compactList, updates on path change, and stays overflow-free',
      (tester) async {
        final prevLayout = stows.homeLayout.value;
        BrowsePage.overrideChildren = DirectoryChildren(
          const ['大学物理', '理论力学'],
          const ['电工练习卷A', '力学巩固卷B'],
        );
        addTearDown(() {
          BrowsePage.overrideChildren = null;
          stows.homeLayout.value = prevLayout;
        });

        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          TranslationProvider(
            child: const MaterialApp(home: BrowsePage(path: null)),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('browse-folders-header')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('browse-new-folder-btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('browse-notes-header')),
          findsOneWidget,
        );
        expect(find.textContaining('未归类文档'), findsOneWidget);

        // Switch to compact list view.
        stows.homeLayout.value = HomeLayout.compactList;
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('notes-compact-list')),
          findsOneWidget,
        );

        // Update path via didUpdateWidget (simulating sidebar folder click).
        await tester.pumpWidget(
          TranslationProvider(
            child: const MaterialApp(home: BrowsePage(path: '/大学物理')),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('breadcrumb-root')), findsOneWidget);
        expect(find.text('全部笔记'), findsOneWidget);

        // Narrow 360dp width must stay overflow-free.
        tester.view.physicalSize = const Size(360, 640);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Goodnotes Hold-to-Shape & Nebo/MyScript Lasso Recognition', () {
    test(
      'HoldToShapeTracker snaps straight stroke on dwell, cancels on continued movement, and converts cleanly',
      () async {
        final stroke = _makeLineStroke();
        var notifications = 0;
        final tracker = HoldToShapeTracker(
          dwellDuration: const Duration(milliseconds: 50),
        );
        addTearDown(tracker.cancel);

        tracker.start(
          const Offset(100, 200),
          enabled: true,
          onStateChanged: () => notifications++,
        );
        for (var i = 1; i < 10; i++) {
          tracker.update(Offset(100 + i * 20.0, 200), stroke);
        }
        expect(tracker.snappedShape, isNull);

        await Future<void>.delayed(const Duration(milliseconds: 90));
        expect(tracker.snappedShape, isNotNull);
        expect(notifications, greaterThanOrEqualTo(1));

        final converted = convertDetectedShapeToStroke(
          stroke,
          tracker.snappedShape!,
        );
        expect(converted.length, greaterThanOrEqualTo(2));

        // Moving away beyond cancelMoveRadius releases the snap seamlessly.
        tracker.update(const Offset(340, 260), stroke);
        expect(tracker.snappedShape, isNull);
        expect(tracker.finish(), isNull);
      },
    );

    test('computeStrokesBounds and extractLatexFromRecognition handle formulas cleanly', () {
      final page = EditorPage(size: const Size(1000, 1400));
      final line = _makeLineStroke();
      final circle = CircleStroke(
        color: Colors.blue,
        pressureEnabled: false,
        options: StrokeOptions(size: 4),
        pageIndex: 0,
        page: page,
        toolId: ToolId.shapePen,
        center: const Offset(400, 400),
        radius: 50,
      );
      final rect = RectangleStroke(
        color: Colors.red,
        pressureEnabled: false,
        options: StrokeOptions(size: 4),
        pageIndex: 0,
        page: page,
        toolId: ToolId.shapePen,
        rect: const Rect.fromLTWH(20, 30, 60, 40),
      );
      final bounds = computeStrokesBounds([line, circle, rect]);
      expect(bounds, isNotNull);
      expect(bounds!.left, lessThanOrEqualTo(20));
      expect(bounds.right, greaterThanOrEqualTo(450));
      expect(bounds.bottom, greaterThanOrEqualTo(450));

      final extracted = extractLatexFromRecognition(
        r'质能方程 $E = mc^2$ 与积分 $$\int_0^\infty e^{-x}\,dx = 1$$',
      );
      expect(extracted, contains('E = mc^2'));
      expect(extracted, contains(r'\int_0^\infty e^{-x}\,dx = 1'));
    });

    testWidgets(
      'SelectionBar exposes recognize button, stroke rasterizer outputs valid PNG, and HandwritingRecognitionDialog streams LaTeX',
      (tester) async {
        var tapped = false;
        await tester.pumpWidget(
          TranslationProvider(
            child: MaterialApp(
              home: Scaffold(
                body: SelectionBar(
                  duplicateSelection: () {},
                  deleteSelection: () {},
                  recognizeSelection: () => tapped = true,
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const ValueKey('selection-recognize-btn')));
        await tester.pump();
        expect(tapped, isTrue);

        // Verify real vector-to-PNG stroke rasterizer returns a valid PNG header.
        final strokes = [_makeLineStroke()];
        final rasterized = await tester.runAsync(
          () => renderSelectedStrokesToPng(strokes),
        );
        expect(rasterized, isNotNull);
        expect(rasterized!.length, greaterThan(8));
        expect(rasterized.sublist(0, 4), const [0x89, 0x50, 0x4E, 0x47]);

        // Unconfigured vision state shows clear setup CTA.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: HandwritingRecognitionDialog(
                key: const ValueKey('ocr-unconfigured'),
                strokes: strokes,
                configOverride: const StudyAiConfig(),
                strokeRendererOverride: (_) async => _kTinyPng,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('handwriting-configure-vision-btn')),
          findsOneWidget,
        );

        // Configured multimodal mock streams text + LaTeX cleanly.
        final fakeClient = _FakeRecognitionClient(const [
          '牛顿第二定律：\n',
          r'$$\vec{F} = m\vec{a}$$',
        ]);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: HandwritingRecognitionDialog(
                key: const ValueKey('ocr-configured'),
                strokes: strokes,
                clientOverride: fakeClient,
                configOverride: const StudyAiConfig(
                  baseUrl: 'https://api.example.com/v1',
                  apiKey: 'sk-test-key',
                  model: 'qwen-vl-max',
                  supportsVision: true,
                ),
                strokeRendererOverride: (_) async => _kTinyPng,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('牛顿第二定律'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('handwriting-replace-checkbox')),
          findsOneWidget,
        );
        expect(find.text('复制纯文本'), findsOneWidget);
        expect(find.text('复制 LaTeX'), findsOneWidget);
        expect(find.text('转为印刷体贴回'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
