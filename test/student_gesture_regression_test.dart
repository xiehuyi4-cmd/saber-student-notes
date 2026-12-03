import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/canvas_gesture_detector.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/eraser.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

import 'utils/test_mock_channel_handlers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('pinching with eraser selected preserves existing handwriting', (
    tester,
  ) async {
    setupMockPathProvider();
    setupMockPrinting();
    setupMockWindowManager();
    FlavorConfig.setup();
    await tester.runAsync(FileManager.init);
    stows.editorFingerDrawing.value = true;

    await tester.pumpWidget(
      TranslationProvider(child: MaterialApp(home: Editor())),
    );
    await tester.pump(const Duration(seconds: 1));
    final editor = tester.state<EditorState>(find.byType(Editor));
    addTearDown(editor.cancelAutosaveAndMarkSaved);

    final canvas = find.byType(CanvasGestureDetector);
    final center = tester.getCenter(canvas);
    final start = center + const Offset(-80, -80);
    final draw = await tester.startGesture(start, kind: PointerDeviceKind.touch);
    await draw.moveBy(const Offset(100, 0));
    await tester.pump(const Duration(milliseconds: 30));
    await draw.up();
    await tester.pump(const Duration(milliseconds: 30));
    expect(editor.coreInfo.pages.first.strokes, hasLength(1));
    final original = editor.coreInfo.pages.first.strokes.single;

    editor.currentTool = Eraser();
    await tester.pump();
    final first = await tester.startGesture(
      start + const Offset(40, 0),
      pointer: 11,
      kind: PointerDeviceKind.touch,
    );
    await first.moveBy(const Offset(0, 12));
    await tester.pump(const Duration(milliseconds: 30));
    final second = await tester.startGesture(
      start + const Offset(140, 40),
      pointer: 12,
      kind: PointerDeviceKind.touch,
    );
    // The second finger may stay still briefly before the pinch moves.
    await tester.pump(const Duration(milliseconds: 120));
    await first.moveBy(const Offset(-40, -20));
    await second.moveBy(const Offset(40, 20));
    await tester.pump(const Duration(milliseconds: 30));
    await first.up();
    await second.up();
    await tester.pump(const Duration(milliseconds: 30));

    expect(tester.takeException(), isNull);
    expect(editor.coreInfo.pages.first.strokes, contains(original));

    // The accidental erasure must not consume the previous drawing's undo.
    editor.undo();
    await tester.pump();
    expect(editor.coreInfo.pages.first.strokes, isEmpty);
    editor.redo();
    await tester.pump();
    expect(editor.coreInfo.pages.first.strokes, contains(original));

    // A pinch that starts with one moving finger must not leave extra ink.
    editor.currentTool = Pen.currentPen;
    await tester.pump(const Duration(milliseconds: 30));
    final touch = await tester.startGesture(
      start + const Offset(0, 100),
      pointer: 21,
      kind: PointerDeviceKind.touch,
    );
    await touch.moveBy(const Offset(35, 0));
    await tester.pump(const Duration(milliseconds: 30));
    final other = await tester.startGesture(
      start + const Offset(140, 140),
      pointer: 22,
      kind: PointerDeviceKind.touch,
    );
    await tester.pump(const Duration(milliseconds: 120));
    await touch.moveBy(const Offset(-40, -20));
    await other.moveBy(const Offset(40, 20));
    await tester.pump(const Duration(milliseconds: 30));
    await touch.up();
    await other.up();
    await tester.pump(const Duration(milliseconds: 30));
    expect(tester.takeException(), isNull);
    expect(editor.coreInfo.pages.first.strokes, [original]);
  });
}
