import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/canvas_gesture_detector.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlavorConfig.setup();

  testWidgets('first Android pen down owns ink even with a moving palm', (tester) async {
    final page = EditorPage();
    addTearDown(page.dispose);
    stows.editorFingerDrawing.value = true;
    stows.sideDouble.value = true;
    final buttons = <bool>[];
    final inverted = <bool>[];
    var started = 0;
    var rejected = 0;
    var finished = 0;
    var redo = 0;
    Widget paper(BuildContext context, int index) => const ColoredBox(
      color: Colors.white, child: SizedBox(width: 400, height: 600),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: CanvasGestureDetector(
        filePath: '/first-stylus',
        penPriority: true,
        showHud: false,
        isDrawGesture: (_) => true,
        onContactCountChanged: (_) {},
        onDrawStart: (_) => started++,
        onDrawUpdate: (_) {},
        onDrawEnd: (_) => finished++,
        onPalmRejected: () => rejected++,
        onHovering: () {},
        onHoveringEnd: () {},
        onStylusButtonChanged: buttons.add,
        onInverted: inverted.add,
        updatePointerData: (_, _) {},
        undo: () {},
        redo: () => redo++,
        pages: [page],
        initialPageIndex: null,
        pageBuilder: paper,
        isTextEditing: () => false,
        placeholderPageBuilder: paper,
      )),
    ));
    await tester.pump();
    final palm = await tester.startGesture(const Offset(180, 140));
    await palm.moveBy(const Offset(55, 0));
    await palm.moveBy(const Offset(55, 0));
    await tester.pump();
    expect(started, 1);
    Future<void> stroke(int buttons, {PointerDeviceKind kind = .stylus}) async {
      final pen = await tester.createGesture(kind: kind, buttons: buttons);
      await pen.down(const Offset(400, 250));
      await pen.moveBy(const Offset(38, 10));
      await pen.up();
    }
    await stroke(kSecondaryButton);
    await palm.up();
    expect(stows.editorFingerDrawing.value, isFalse);
    expect((started, rejected, finished), (2, 1, 1));
    await stroke(kSecondaryButton);
    expect(buttons, [true]);
    await stroke(kPrimaryButton);
    expect(buttons, [true, false]);
    await stroke(kPrimaryButton, kind: .invertedStylus);
    expect(inverted, [true, false]);
    stows.reviewGestures.value = false;
    stows.redoGesture.value = true;
    final fingers = [
      for (var i = 0; i < 3; i++)
        await tester.startGesture(Offset(160.0 + 80 * i, 180)),
    ];
    for (final finger in fingers) {
      await finger.up();
    }
    await tester.pump();
    expect(redo, 1);
    expect(tester.takeException(), isNull);
  });
}
