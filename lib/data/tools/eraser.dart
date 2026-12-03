import 'dart:ui';

import 'package:saber/components/canvas/_stroke.dart';

import 'package:saber/data/tools/_tool.dart';
import 'package:sbn/tool_id.dart';

double square(double x) => x * x;
double sqrDistanceBetween(Offset p1, Offset p2) =>
    square(p1.dx - p2.dx) + square(p1.dy - p2.dy);

/// Squared distance from point [p] to the line segment [a]-[b].
///
/// Unlike [sqrDistanceBetween] on polygon vertices, this also covers
/// positions between sampled vertices (e.g. inside a wide stroke or
/// on a shape's outline between two sampled points).
double sqrDistanceToSegment(Offset p, Offset a, Offset b) {
  final dx = b.dx - a.dx;
  final dy = b.dy - a.dy;
  final lengthSquared = dx * dx + dy * dy;
  if (lengthSquared == 0) return sqrDistanceBetween(p, a);
  final t =
      (((p.dx - a.dx) * dx + (p.dy - a.dy) * dy) / lengthSquared).clamp(
        0.0,
        1.0,
      );
  return sqrDistanceBetween(p, Offset(a.dx + t * dx, a.dy + t * dy));
}

class Eraser extends Tool {
  final double size;
  late final double sqrSize = square(size);

  List<Stroke> _erased = [];

  new({this.size = 10});

  @override
  ToolId get toolId => .eraser;

  /// Returns any [strokes] that are close to the given [eraserPos].
  List<Stroke> checkForOverlappingStrokes(
    Offset eraserPos,
    List<Stroke> strokes,
  ) {
    final List<Stroke> overlapping = [];
    for (int i = 0; i < strokes.length; i++) {
      final stroke = strokes[i];
      if (_shouldStrokeBeErased(eraserPos, stroke, size)) {
        overlapping.add(stroke);
        _erased.add(stroke);
      }
    }
    return overlapping;
  }

  /// Returns the strokes that have been erased during this drag.
  List<Stroke> onDragEnd() {
    final List<Stroke> erased = _erased;
    _erased = [];
    return erased;
  }

  static bool _shouldStrokeBeErased(
    Offset eraserPos,
    Stroke stroke,
    double eraserSize,
  ) {
    if (stroke.length <= 3) {
      if (stroke.lowQualityPath.contains(eraserPos)) return true;
    }

    final polygon = stroke.lowQualityPolygon;
    if (polygon.isEmpty) return false;

    // The eraser hits a stroke when it overlaps the stroke's ink,
    // so measure the distance to the stroke's polyline segments
    // (not just its vertices) and account for the stroke's width.
    // Vertex-only checks missed the inside of wide strokes and
    // shape outlines between sampled vertices.
    final sqrHitRadius = square(eraserSize + stroke.options.size / 2);

    /// skip checking every few vertices for performance;
    /// segments span the skipped vertices so the polyline stays covered
    final int step =
        switch (polygon.length) {
              < 100 => 0,
              < 1000 => 1,
              _ => 2,
            } +
            1;

    for (int i = 0; i < polygon.length; i += step) {
      final Offset a = polygon[i];
      final Offset b = polygon[(i + step).clamp(0, polygon.length - 1)];
      if (sqrDistanceToSegment(eraserPos, a, b) <= sqrHitRadius) return true;
    }

    // Closed outlines (rectangle, circle) also have a segment
    // connecting the last vertex back to the first one.
    if (stroke.isPolygonClosed && polygon.length > 1) {
      if (sqrDistanceToSegment(eraserPos, polygon.last, polygon.first) <=
          sqrHitRadius) {
        return true;
      }
    }
    return false;
  }
}
