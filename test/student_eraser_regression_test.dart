import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/tools/eraser.dart';
import 'package:sbn/has_size.dart';
import 'package:sbn/tool_id.dart';

class _Page implements HasSize {
  @override
  Size get size => const Size(1000, 1000);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('eraser hits the inside of a wide handwritten stroke', () {
    final stroke = Stroke(
      color: Colors.black,
      pressureEnabled: false,
      options: StrokeOptions(size: 100, isComplete: true),
      pageIndex: 0,
      page: _Page(),
      toolId: ToolId.fountainPen,
    )..addPoints(const [
        Offset(100, 100),
        Offset(200, 100),
        Offset(300, 100),
        Offset(400, 100),
      ]);
    expect(
      Eraser().checkForOverlappingStrokes(const Offset(250, 100), [stroke]),
      contains(stroke),
    );
    final outsideInk = Offset(250, stroke.lowQualityPath.getBounds().bottom + 20);
    expect(
      Eraser().checkForOverlappingStrokes(outsideInk, [stroke]),
      isEmpty,
      reason: 'A wide stroke should not be erased outside the eraser radius',
    );
  });

  test('eraser hits between sampled vertices of a rectangle outline', () {
    final stroke = RectangleStroke(
      color: Colors.black,
      pressureEnabled: false,
      options: StrokeOptions(size: 5, isComplete: true),
      pageIndex: 0,
      page: _Page(),
      toolId: ToolId.shapePen,
      rect: const Rect.fromLTWH(100, 100, 400, 200),
    );
    expect(
      Eraser().checkForOverlappingStrokes(const Offset(125, 100), [stroke]),
      contains(stroke),
    );
    expect(
      Eraser().checkForOverlappingStrokes(const Offset(300, 200), [stroke]),
      isEmpty,
      reason: 'An unfilled shape should not be erased by touching its center',
    );
  });
}
