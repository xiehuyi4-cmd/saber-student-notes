import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:sbn/tool_id.dart';

void main() {
  test('completed strokes stay smoothed at low zoom', () {
    final page = EditorPage();
    addTearDown(page.dispose);
    final stroke = Stroke(
      color: Colors.black, pressureEnabled: false,
      options: StrokeOptions(size: 5, isComplete: true),
      pageIndex: 0, page: page, toolId: ToolId.ballpointPen,
    );
    for (var i = 0; i < 30; i++) {
      stroke.addPoint(Offset(i * 4, (i.isEven ? 2 : -2).toDouble()), 0.5);
    }
    final polygon = stroke.lowQualityPolygon;
    expect(polygon.length, greaterThan(3));
    final smoothed = Stroke.smoothPathFromPolygon(polygon).computeMetrics().first.length;
    final straight = (Path()..addPolygon(polygon, true)).computeMetrics().first.length;
    final rendered = stroke.lowQualityDisplayPath.computeMetrics().first.length;
    final eraserPath = stroke.lowQualityPath.computeMetrics().first.length;
    expect(rendered, closeTo(smoothed, 0.01));
    expect((rendered - straight).abs(), greaterThan(0.01));
    expect(eraserPath, closeTo(straight, 0.01));
  });
}
