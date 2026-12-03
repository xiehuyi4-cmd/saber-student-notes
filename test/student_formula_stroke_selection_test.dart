import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/student_ai/formula_stroke_selection.dart';
import 'package:saber/data/student_ai/recognition_quality.dart';

void main() {
  test('formula selection keeps only strokes mostly inside the region', () {
    final inside = [[1.0, 1.0], [2.0, 2.0], [3.0, 3.0]];
    final outside = [[1.0, 1.0], [20.0, 20.0], [30.0, 30.0]];
    expect(selectFormulaStrokes([inside, outside, []], const Rect.fromLTWH(0, 0, 10, 10)), [inside]);
  });
  test('filters obvious corrupt recognition while allowing normal math', () {
    expect(hasObviousRecognitionCorruption('x² + 1 = 2'), isFalse);
    expect(hasObviousRecognitionCorruption('求 x？'), isFalse);
    expect(hasObviousRecognitionCorruption('x\uFFFD1'), isTrue);
    expect(hasObviousRecognitionCorruption('▽▽▽'), isTrue);
  });
}
