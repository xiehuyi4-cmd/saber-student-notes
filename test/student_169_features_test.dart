import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart' as pdf;
import 'package:saber/components/canvas/canvas_gesture_detector.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/save_indicator.dart';
import 'package:saber/components/editor/student_scratchpad.dart';
import 'package:saber/components/settings/update_manager.dart';
import 'package:saber/components/toolbar/stylus_calibration_dialog.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/editor/paper_guides.dart';
import 'package:saber/data/editor/studio.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/note_progress_store.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/student_ai/study_review_store.dart';
import 'package:saber/data/student_scratchpad_store.dart';
import 'package:saber/data/tools/eraser.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/stylus_calibration.dart';
import 'package:saber/data/version.dart' as version;
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

import 'utils/test_editor.dart';
import 'utils/test_mock_channel_handlers.dart';

class _Page extends Fake implements pdf.PdfPage {
  new(this.isLoaded);
  @override
  final bool isLoaded;
}

class _Document extends Fake implements pdf.PdfDocument {
  final requests = <int>[];
  final sheets = <pdf.PdfPage>[_Page(true), _Page(false), _Page(false)];
  @override
  List<pdf.PdfPage> get pages => sheets;

  @override
  Future<void> reloadPages({List<int>? pageNumbersToReload}) async {
    for (final number in pageNumbersToReload!) {
      requests.add(number);
      sheets[number - 1] = _Page(true);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupMockPathProvider();
  setupMockPrinting();
  setupMockWindowManager();
  FlavorConfig.setup();
  late Directory root;
  late String previous;
  setUpAll(() async {
    await FileManager.init(shouldWatchRootDirectory: false);
    previous = FileManager.documentsDirectory;
    root = Directory.systemTemp.createTempSync('saber169_');
    FileManager.documentsDirectory = root.path;
  });
  tearDownAll(() {
    FileManager.documentsDirectory = previous;
    root.deleteSync(recursive: true);
  });

  setUp(() {
    stows.noteProgressJson.value = '{}';
    stows.openDocumentTabs.value = [];
    stows.recentFiles.value = [];
    stows.pinnedNotes.value = [];
    stows.noteBookmarks.value = [];
  });

  test('Android and About use the same student build and ignore unrelated numbers', () async {
    final yaml = await File('pubspec.yaml').readAsLines();
    expect(yaml, contains('version: ${version.buildName}+${version.buildNumber}'));
    final dart = await File('lib/data/version.dart').readAsString();
    expect(await UpdateManager.getNewestVersion('// 2026\n$dart'), version.buildNumber);
    expect(await UpdateManager.getNewestVersion('503 Service Unavailable'), isNull);
    expect(await UpdateManager.getNewestVersion('const int buildNumber = 0;'), isNull);
  });

  test('cold PDF resume loads only the requested sheet and returns its replacement', () async {
    final document = _Document();
    final placeholder = document.pages[1];
    final loaded = await PdfEditorImage.resolvePage(document, 1);
    expect(loaded, isNot(same(placeholder)));
    expect(loaded.isLoaded, isTrue);
    expect(await PdfEditorImage.resolvePage(document, 1), same(loaded));
    expect(document.requests, [2]);
    expect(document.pages[2].isLoaded, isFalse);
  });

  test('source page retains folders and rejects ambiguous or non-note references', () {
    expect(StudyReviewStore.sourcePage('/力学/平衡 · 第 3 页'), (path: '/力学/平衡', index: 2));
    for (final ref in ['平衡 · 第 3 页', '/平衡 · 第 0 页', '/力学 · 第 1、3 页',
      '外部图片 · a.jpg', '/../平衡 · 第 2 页', '/力学/平衡 · 多页摘录']) {
      expect(StudyReviewStore.sourcePage(ref), isNull);
    }
  });

  test('page metadata and drafts survive a save without sharing state', () {
    final p = PageStudio();
    final anchor = p.ensureAnchor();
    p.links.add(PageStudio.id());
    p.layers.add(InkLayer('推导', locked: true, visible: false));
    p.recordings[PageStudio.id()] = '第一讲';
    p.margin = ScratchpadData(pages: [[ScratchpadStroke(colorValue: 1,
      strokeWidth: 3, points: [const Offset(-132, 2500)])]]);
    final saved = PageStudio.decode(p.encode());
    expect(saved.anchor, anchor);
    expect(saved.links, p.links);
    expect(saved.recordings, p.recordings);
    expect(saved.layers.last.locked, isTrue);
    expect(saved.layers.last.visible, isFalse);
    expect(saved.margin!.pages.first.first.points.single, const Offset(-132, 2500));
    expect(PageStudio.decode(null).empty, isTrue);
    final history = EditorHistory();
    history.metadataChanged();
    final acknowledge = history.captureSavePoint();
    history.metadataChanged();
    acknowledge();
    expect(history.isCurrentStateSaved, isFalse);
  });

  test('partial eraser splits sparse strokes and keeps layer and recording cues', () {
    final page = EditorPage();
    final pen = Pen.fountainPen();
    pen.onDragStart(const Offset(100, 120), page, 0, 0.2);
    pen.onDragUpdate(const Offset(340, 120), 0.6);
    final line = pen.onDragEnd()!;
    line.layerIndex = 1;
    line.audioMs = 250;
    line.audioId = 'sample';
    final result = Eraser.cut(line, const Offset(210, 120), 9)!;
    expect(result, hasLength(2));
    expect(result.first.lastSample.dx, lessThan(210));
    expect(result.last.pointVectors.first.x, greaterThan(210));
    expect(result.last.audioMs, 250);
    expect(result.last.layerIndex, 1);
    expect(line.length, 2);
    expect(Eraser.cut(line, const Offset(400, 200), 5), isNull);
    page.dispose();
  });

  test('binary round trip retains notes, region, hidden layer, margin and audio timing', () async {
    final book = EditorCoreInfo(filePath: '/studio');
    final page = EditorPage();
    book.pages.add(page);
    final id = PageStudio.id();
    page.studio
      ..excerpt = '/课程/力学 · 第 4 页'
      ..region = '0.1,0.2,0.8,0.6'
      ..excerptImage = 5
      ..active = 1
      ..margin = ScratchpadData(pages: [[], []], currentPage: 1);
    page.studio.recordings[id] = '测试';
    page.studio.layers.add(InkLayer('标注', visible: false));
    final pen = Pen.fountainPen();
    pen.onDragStart(const Offset(10, 10), page, 0, 0.3);
    pen.onDragUpdate(const Offset(20, 40), 0.64);
    page.insertStroke(pen.onDragEnd()!
      ..layerIndex = 1
      ..audioId = id
      ..audioMs = 3800
      ..predictedTip = const Offset(22, 42));
    final restored = await EditorCoreInfo.loadFromFileContents(
        bsonBytes: book.saveToBinary(currentPageIndex: 0).$1, path: '/studio', onlyFirstPage: false);
    final loaded = restored.pages.first;
    expect(loaded.strokes.single.audioMs, 3800);
    expect(loaded.strokes.single.audioId, id);
    expect(loaded.strokes.single.predictedTip, isNull);
    expect(loaded.editableInk, isEmpty);
    expect(loaded.studio.margin!.currentPage, 1);
    expect(loaded.studio.region, page.studio.region);
    expect(loaded.studio.excerptImage, 5);
    expect(loaded.studio.recordings, page.studio.recordings);
    loaded.studio.layers.last.visible = true;
    expect(loaded.editableInk.single.layerIndex, 1);
    book.dispose();
    restored.dispose();
  });

  test('prediction is bounded and disappears at a corner or a pause', () {
    final tip = InkPrediction()..start(Offset.zero, Duration.zero);
    tip.update(const Offset(10, 0), const Duration(milliseconds: 6));
    tip.update(const Offset(20, 0), const Duration(milliseconds: 12));
    expect(tip.tip!.dx, inInclusiveRange(20, 26));
    tip.update(const Offset(20, 10), const Duration(milliseconds: 18));
    expect(tip.tip, isNull);
    tip.update(const Offset(20, 50), const Duration(milliseconds: 100));
    expect(tip.tip, isNull);
  });

  test('stylus calibration rejects fixed pressure and ignores outliers', () {
    expect(StylusCalibration.measure(List.filled(100, 1.0)), isNull);
    expect(StylusCalibration.parse('NaN,0.8'), isNull);
    expect(StylusCalibration.parse('0.8,0.1'), isNull);
    final sample = StylusCalibration.measure([
      0.001, ...List.filled(35, 0.15), ...List.filled(35, 0.35),
      ...List.filled(35, 0.55), 1.0, double.nan,
    ])!;
    expect(sample.light, 0.15);
    expect(sample.firm, 0.55);
    final saved = StylusCalibration.parse(sample.encode())!;
    expect(saved.apply(0.55), greaterThan(0.55));
    for (var i = 0; i < 100; i++) {
      expect(saved.apply(i / 100), lessThan(saved.apply((i + 1) / 100)));
    }
  });

  testWidgets('calibration ignores fingers and constant-pressure pens', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: StylusCalibrationDialog())));
    final pad = find.byKey(const ValueKey('calibration-pad'));
    await tester.drag(pad, const Offset(40, 0));
    await tester.pump();
    expect(find.text('已采集 0 笔'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      final stylus = await tester.startGesture(tester.getCenter(pad), kind: PointerDeviceKind.stylus);
      for (var j = 0; j < 12; j++) {
        await stylus.moveBy(const Offset(2, 1));
      }
      await stylus.up();
    }
    await tester.pump();
    expect(find.text('已采集 3 笔'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '应用校准')).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  test('tablet paper fills the window without changing document coordinates', () {
    final pages = [EditorPage(), EditorPage()];
    addTearDown(() {
      for (final p in pages) {
        p.dispose();
      }
    });
    for (final edge in [true, false]) {
      final w = CanvasGestureDetector.fittedWidth(1440, edge);
      expect(w, closeTo(edge ? 1440 : 1353.6, 0.001));
      final top = CanvasGestureDetector.getTopOfPage(
        pageIndex: 1, screenWidth: 1440, pages: pages, seamless: edge,
      );
      expect(top, closeTo(w * 1.4 + (edge ? 0 : 10), 0.001));
      expect(CanvasGestureDetector.getPageIndex(
        scrollY: top, pages: pages, screenWidth: 1440, seamless: edge,
      ), 1);
    }
    expect(pages.first.size, EditorPage.defaultSize);
  });

  test('fine dots and metric grid settings survive a notebook round trip', () {
    final note = EditorCoreInfo(filePath: '/grid');
    addTearDown(note.dispose);
    note.guides = const PaperGuides(
      diameter: 1.3, pitch: 38, strength: 17, metric: true, major: true,
    );
    final (raw, _) = note.toJson();
    final copy = EditorCoreInfo.fromJson(raw, filePath: '/grid', onlyFirstPage: false);
    addTearDown(copy.dispose);
    expect(copy.guides.toJson(), note.guides.toJson());
    expect(copy.guides.cell(210), 5);
    expect(copy.guides.spacing(60), 38);
    expect(PaperGuides.parse(null).spacing(36), 36);
    expect(PaperGuides.parse({'pitch': -1, 'dot': 9}).diameter, 4);
  });

  testWidgets('focus pans with one finger, stops for ink, resumes after lift', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    stows.lastSingleFingerPanLock.value = false;
    stows.hideWritingBar.value = true;
    await tester.pumpWidget(TranslationProvider(child: MaterialApp(home: Editor(path: '/pan175'))));
    await tester.pumpAndSettle();
    final state = tester.state<EditorState>(find.byType(Editor));
    addTearDown(state.cancelAutosaveAndMarkSaved);
    await tester.tap(find.byKey(const ValueKey('focus-enter')));
    await tester.pumpAndSettle();
    expect(stows.hoverTip.value, isFalse);
    Future<void> swipe() async {
      final touch = await tester.startGesture(const Offset(360, 600), pointer: 41);
      await touch.moveBy(const Offset(0, -40));
      await tester.pump(const Duration(milliseconds: 70));
      await touch.moveBy(const Offset(0, -95));
      await tester.pump(const Duration(milliseconds: 180));
      await touch.up();
      await tester.pumpAndSettle();
    }
    await swipe();
    expect(state.scrollY, lessThan(-65));
    final initial = state.scrollY;
    final stylus = await tester.startGesture(const Offset(380, 350),
        kind: PointerDeviceKind.stylus, pointer: 23);
    await stylus.moveBy(const Offset(50, 0));
    final palm = await tester.startGesture(const Offset(790, 520), pointer: 24);
    await palm.moveBy(const Offset(10, -130));
    await stylus.moveBy(const Offset(30, 20));
    await stylus.up();
    await palm.moveBy(const Offset(0, -120));
    await palm.up();
    await tester.pump(const Duration(milliseconds: 410));
    expect(state.scrollY, closeTo(initial, 0.2));
    await swipe();
    expect(state.scrollY, lessThan(initial - 65));
    expect(state.coreInfo.pages.first.strokes, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('focus separates a planted palm from stylus ink and restores the editor', (tester) async {
    tester.view.physicalSize = const Size(1120, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    stows.focusMagnifier.value = false;
    stows.editorFingerDrawing.value = true;
    await tester.pumpWidget(TranslationProvider(child: MaterialApp(home: Editor(path: '/ink'))));
    await tester.pumpAndSettle();
    final state = tester.state<EditorState>(find.byType(Editor));
    addTearDown(state.cancelAutosaveAndMarkSaved);
    final focus = find.byKey(const ValueKey('focus-enter'));
    await tester.tap(focus);
    await tester.pumpAndSettle();
    expect(focus, findsNothing);
    expect(find.byKey(const ValueKey('focus-tools')), findsOneWidget);
    await tester.tap(find.byTooltip('书写选项'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('随笔放大镜'));
    await tester.pumpAndSettle();
    final palm = await tester.startGesture(const Offset(710, 490), pointer: 21);
    await palm.moveBy(const Offset(45, 30));
    await tester.pump();
    expect(state.coreInfo.pages.first.strokes, isEmpty);
    final pen = await tester.startGesture(const Offset(310, 350),
      kind: PointerDeviceKind.stylus, pointer: 22);
    await pen.moveBy(const Offset(50, 0));
    await tester.pump();
    expect(find.byKey(const ValueKey('focus-lens')), findsOneWidget);
    await palm.moveBy(const Offset(55, -40));
    await palm.up();
    await pen.moveBy(const Offset(70, 0));
    await pen.up();
    await tester.pump(const Duration(milliseconds: 720));
    await tester.pumpAndSettle();
    expect(state.coreInfo.pages.first.strokes, hasLength(1));
    expect(state.scrollY, closeTo(0, 0.1));
    expect(find.byKey(const ValueKey('focus-lens')), findsNothing);
    expect(find.byKey(const ValueKey('focus-tools')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('focus-reveal')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('撤销'));
    await tester.pump();
    expect(state.coreInfo.pages.first.strokes, isEmpty);
    await tester.tap(find.byTooltip('重做'));
    await tester.pump();
    expect(state.coreInfo.pages.first.strokes, hasLength(1));
    await tester.tap(find.byTooltip('退出专注书写'));
    await tester.pumpAndSettle();
    expect(focus, findsOneWidget);
    expect(tester.takeException(), isNull);
    stows.focusMagnifier.value = false;
  });

  testWidgets('a deliberate pen hold opens the wheel and leaves no extra dots', (tester) async {
    tester.view.physicalSize = const Size(1120, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(TranslationProvider(child: MaterialApp(home: Editor(path: '/wheel'))));
    await tester.pumpAndSettle();
    final state = tester.state<EditorState>(find.byType(Editor));
    addTearDown(state.cancelAutosaveAndMarkSaved);
    await tester.tap(find.byKey(const ValueKey('focus-enter')));
    await tester.pumpAndSettle();
    final stylus = await tester.startGesture(const Offset(500, 410), kind: PointerDeviceKind.stylus);
    await tester.pump(const Duration(milliseconds: 580));
    await tester.pump();
    expect(find.text('留白'), findsOneWidget);
    await stylus.up();
    await tester.pumpAndSettle();
    expect(find.text('留白'), findsNothing);
    expect(state.coreInfo.pages.first.strokes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('focus keeps scratch controls outside the Android system bars', (tester) async {
    tester.view.physicalSize = const Size(1080, 720);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 26, bottom: 20);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    await tester.pumpWidget(TranslationProvider(child: MaterialApp(home: Editor(path: '/insets'))));
    await tester.pumpAndSettle();
    final state = tester.state<EditorState>(find.byType(Editor));
    addTearDown(state.cancelAutosaveAndMarkSaved);
    await tester.tap(find.byKey(const ValueKey('focus-enter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('书写选项'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('页边草稿'));
    await tester.pumpAndSettle();
    final pad = find.byType(StudentScratchpadPanel);
    final bounds = tester.getRect(pad);
    expect(bounds.top, greaterThanOrEqualTo(26));
    expect(bounds.bottom, lessThanOrEqualTo(700));
    expect(tester.widget<StudentScratchpadPanel>(pad).penOnly, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('enlarged writing maps ink to paper, advances and survives pinch zoom', (tester) async {
    tester.view.physicalSize = const Size(1080, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    stows.lastZoomLock.value = false;
    await tester.pumpWidget(TranslationProvider(child: MaterialApp(home: Editor(path: '/strip'))));
    await tester.pumpAndSettle();
    final state = tester.state<EditorState>(find.byType(Editor));
    addTearDown(state.cancelAutosaveAndMarkSaved);
    await tester.tap(find.byKey(const ValueKey('focus-enter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('书写选项'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('放大书写'));
    await tester.pumpAndSettle();
    final pad = find.byKey(const ValueKey('writing-pad'));
    final frame = find.byKey(const ValueKey('writing-target'));
    await tester.tap(find.byTooltip('右侧抬笔自动续写'));
    await tester.pumpAndSettle();
    final start = tester.getCenter(frame);
    await tester.drag(pad, const Offset(60, 0));
    final page = state.coreInfo.pages.first;
    expect(page.strokes, isEmpty);
    final pen = await tester.startGesture(tester.getCenter(pad), kind: PointerDeviceKind.stylus);
    await pen.moveBy(const Offset(160, 0));
    await pen.moveBy(const Offset(310, 0));
    await pen.up();
    await tester.pump(const Duration(milliseconds: 760));
    await tester.pumpAndSettle();
    final pt = page.strokes.single.pointVectors.first;
    final at = page.renderBox!.localToGlobal(Offset(pt.x, pt.y));
    expect((at - start).distance, lessThan(6));
    expect(tester.getCenter(frame).dx, greaterThan(start.dx));
    await tester.tap(find.byTooltip('换行'));
    await tester.pump();
    expect(tester.getCenter(frame).dy, greaterThan(start.dy));
    await tester.tap(find.byTooltip('关闭放大书写'));
    await tester.pumpAndSettle();
    double paperWidth() => (page.renderBox!.localToGlobal(const Offset(100, 0)) -
        page.renderBox!.localToGlobal(Offset.zero)).distance;
    final before = paperWidth();
    final one = await tester.startGesture(const Offset(420, 320), pointer: 31);
    final two = await tester.startGesture(const Offset(600, 320), pointer: 32);
    for (var i = 0; i < 5; i++) {
      await one.moveBy(const Offset(-12, 0));
      await two.moveBy(const Offset(12, 0));
      await tester.pump(const Duration(milliseconds: 30));
    }
    await one.up();
    await two.up();
    await tester.pump();
    expect(paperWidth(), greaterThan(before));
    final again = await tester.startGesture(const Offset(450, 350), kind: PointerDeviceKind.stylus);
    await again.moveBy(const Offset(30, 0));
    await again.up();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    expect(page.strokes, hasLength(2));
    expect(tester.takeException(), isNull);
  });

  test('overlapping save acknowledges only its own history snapshot', () {
    final history = EditorHistory();
    history.recordChange(const HistoricAdd(strokes: [], images: []));
    final finish = history.captureSavePoint();
    history.recordChange(const HistoricDelete(strokes: [], images: []));
    finish();
    expect(history.isCurrentStateSaved, isFalse);
    history.undo();
    expect(history.isCurrentStateSaved, isTrue);
    final finishBeforeUndo = history.captureSavePoint();
    history.undo();
    finishBeforeUndo();
    expect(history.isCurrentStateSaved, isFalse);
  });

  test('open, migrate format, move folder and delete preserve the right metadata', () async {
    const path = '/math/a';
    const next = '/calculus/a';
    await FileManager.writeFile('$path.sbn', [1], awaitWrite: true);
    await FileManager.writeFile('/other.sbn2', [2], awaitWrite: true);
    FileManager.markNoteOpened(path);
    expect((await FileManager.getRecentlyAccessed()).first, path);
    NoteProgressStore.registerOpenTab(path);
    NoteProgressStore.record(filePath: path, pageIndex: 5, totalPages: 9);
    stows.pinnedNotes.value = [path];
    stows.noteBookmarks.value = ['$path|5', '$path-b|1'];
    await FileManager.writeFile('$path.sbn2', [1], awaitWrite: true);
    await FileManager.writeFile('$path.sbn2.p', [2], awaitWrite: true);
    await FileManager.renameDirectory('/math', 'calculus');
    expect(stows.pinnedNotes.value, [next]);
    expect(stows.openDocumentTabs.value, [next]);
    expect(stows.noteBookmarks.value, ['$next|5', '$path-b|1']);
    expect(NoteProgressStore.of(next)?.displayPage, 6);
    await FileManager.deleteFile('$next.sbn2.p');
    expect(stows.pinnedNotes.value, [next]);
    await FileManager.deleteFile('$next.sbn2');
    expect(stows.noteBookmarks.value, ['$path-b|1']);
    expect(stows.openDocumentTabs.value, isEmpty);
    expect(stows.pinnedNotes.value, isEmpty);
    expect(NoteProgressStore.of(next), isNull);
  });

  test('failed replacement leaves the legacy document and no staged files', () async {
    await FileManager.writeFile('/original.sbn', [7], awaitWrite: true);
    final blocker = Directory('${root.path}/original.sbn2')..createSync();
    await expectLater(
      FileManager.writeFile('/original.sbn2', [8], awaitWrite: true),
      throwsA(isA<FileSystemException>()),
    );
    expect(await FileManager.readFile('/original.sbn'), [7]);
    expect(root.listSync().where((file) => file.path.endsWith('.saber-writing')), isEmpty);
    blocker.deleteSync();
  });

  test('a page jump and page lookup agree at phone and tablet widths', () {
    final pages = List.generate(80, (_) => EditorPage());
    final transform = TransformationController();
    for (final width in [320.0, 1100.0]) {
      CanvasGestureDetector.scrollToPage(
        pageIndex: 63, pages: pages, screenWidth: width,
        transformationController: transform,
      );
      expect(EditorState.getPageIndexFromScrollPosition(
        scrollY: -transform.value.getTranslation().y,
        screenWidth: width, pages: pages,
      ), 63);
    }
    transform.dispose();
    for (final page in pages) {
      page.dispose();
    }
  });

  testWidgets('tablet freezes the selected page, swaps, resizes and closes without changing ink', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(TranslationProvider(child: MaterialApp(home: Editor(path: '/compare'))));
    await tester.pumpAndSettle();
    final state = tester.state<EditorState>(find.byType(Editor));
    addTearDown(state.cancelAutosaveAndMarkSaved);
    state.drawTestStroke();
    await tester.pump();
    // The menu future starts on the first tap. Give the actual page
    // rasterizer real time and pump the route animation separately.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('editor-more')));
    });
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('editor-compare')));
    });
    final pane = find.byKey(const ValueKey('reference-zoom'));
    for (var i = 0; i < 30 && pane.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 30));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    }
    await tester.pumpAndSettle();
    expect(pane, findsOneWidget);
    final original = tester.getRect(pane);
    expect(original.left, lessThan(100));
    await tester.drag(find.byKey(const ValueKey('reference-divider')), const Offset(80, 0));
    await tester.pump();
    expect(tester.getRect(pane).width, closeTo(original.width + 80, 1));
    await tester.tap(find.byTooltip('左右互换'));
    await tester.pump();
    expect(tester.getRect(pane).left, greaterThan(400));
    await tester.tap(find.byKey(const ValueKey('editor-quick-undo')));
    await tester.pump();
    expect(state.coreInfo.pages.first.strokes, isEmpty);
    await tester.tap(find.byKey(const ValueKey('editor-quick-redo')));
    await tester.pump();
    await tester.tap(find.byTooltip('关闭对照'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(pane, findsNothing);
    expect(state.coreInfo.pages.first.strokes, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  test('only the trailing writing sheet is excluded from document progress', () {
    final book = EditorCoreInfo(filePath: '/count');
    addTearDown(book.dispose);
    expect(book.readablePageCount, 1);
    book.pages.add(EditorPage());
    expect(book.readablePageCount, 1);
    book.pages.addAll([EditorPage(), EditorPage()]);
    expect(book.readablePageCount, 2);
  });

  testWidgets('bookmarks follow page insertion, undo and persisted drag order', (tester) async {
    const path = '/new';
    await tester.pumpWidget(TranslationProvider(child: MaterialApp(home: Editor(path: path))));
    await tester.pumpAndSettle();
    final state = tester.state<EditorState>(find.byType(Editor));
    addTearDown(state.cancelAutosaveAndMarkSaved);
    state.drawTestStroke();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('editor-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('editor-page-bookmark')));
    await tester.pumpAndSettle();
    expect(stows.noteBookmarks.value, ['$path|0']);
    state.insertPageAfter(0);
    state.movePage(0, 1);
    expect(stows.noteBookmarks.value, ['$path|1']);
    expect(state.coreInfo.pages[1].strokes.first.pageIndex, 1);
    state.undo();
    expect(stows.noteBookmarks.value, ['$path|0']);
    state.redo();
    expect(stows.noteBookmarks.value, ['$path|1']);
    await tester.pump();
    await tester.runAsync(() async {
      await state.saveToFile();
      expect(state.savingState.value, SavingState.saved);
      final loaded = await EditorCoreInfo.loadFromFilePath(path);
      expect(loaded.pages[1].strokes, hasLength(1));
      loaded.dispose();
    });
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
