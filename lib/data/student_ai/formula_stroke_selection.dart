import 'package:material_ui/material_ui.dart';

/// Keep strokes whose points mostly fall within the selected page rectangle.
List<List<List<double>>> selectFormulaStrokes(
  Iterable<List<List<double>>> strokes,
  Rect bounds,
) => strokes.where((points) {
  if (points.isEmpty) return false;
  final inside = points.where((p) => p.length >= 2 && bounds.contains(Offset(p[0], p[1]))).length;
  return inside / points.length >= 0.7;
}).toList();
