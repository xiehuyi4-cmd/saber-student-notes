import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart' as pdf;
import 'package:saber/components/canvas/canvas_gesture_detector.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/save_indicator.dart';
import 'package:saber/components/settings/update_manager.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/note_progress_store.dart';
import 'package:saber/data/prefs.dart';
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
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('editor-compare')));
      await Future<void>.delayed(const Duration(milliseconds: 350));
    });
    await tester.pump();
    final pane = find.byKey(const ValueKey('reference-zoom'));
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
    await tester.tap(find.byKey(const ValueKey('editor-page-bookmark')));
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
