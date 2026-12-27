import 'dart:math' as math;
import 'dart:ui';

import 'package:perfect_freehand/perfect_freehand.dart';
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
  // Split line segments at their intersections with a circular eraser. Even a
  // long straight line saved with only two vertices can be cut in the middle.
  static List<Stroke>? cut(Stroke stroke, Offset center, double radius) {
    if (stroke.isPolygonClosed || stroke.isEmpty) return null;
    final r = radius + stroke.options.size * 0.35;
    if (!stroke.lowQualityPath.getBounds().inflate(r).contains(center)) return null;
    final points = stroke.pointVectors;
    final result = <Stroke>[];
    final part = <PointVector>[];
    void finish() {
      if (part.length > 1) {
        result.add(stroke.copy()..replacePoints(List.of(part)));
      }
      part.clear();
    }
    if (points.length == 1) {
      return (stroke.lastSample - center).distance <= r ? [] : null;
    }
    var hit = false;
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1];
      final b = points[i];
      final start = Offset(a.x, a.y) - center;
      final d = Offset(b.x - a.x, b.y - a.y);
      final len = d.distanceSquared;
      if (len < 1e-9) continue;
      final dot = start.dx * d.dx + start.dy * d.dy;
      final det = dot * dot - len * (start.distanceSquared - r * r);
      final roots = [0.0, if (det > 0) ...[
        ((-dot - math.sqrt(det)) / len).clamp(0.0, 1.0),
        ((-dot + math.sqrt(det)) / len).clamp(0.0, 1.0),
      ], 1.0];
      PointVector sample(double t) => PointVector(a.x + d.dx * t, a.y + d.dy * t,
          lerpDouble(a.pressure, b.pressure, t));
      for (var j = 1; j < roots.length; j++) {
        final lo = roots[j - 1], hi = roots[j];
        if (hi <= lo) continue;
        if ((start + d * ((lo + hi) / 2)).distanceSquared < r * r) {
          hit = true;
          finish();
        } else {
          if (part.isEmpty) part.add(sample(lo));
          part.add(sample(hi));
        }
      }
    }
    if (!hit) return null;
    finish();
    return result;
  }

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
    final path = stroke.lowQualityPath;
    // Freehand polygons already describe the ink's outside edge. Outlined
    // shapes instead use their centre line and need half the pen width.
    final hitRadius = eraserSize +
        (stroke.isPolygonClosed ? stroke.options.size / 2 : 0);
    final bounds = path.getBounds().inflate(hitRadius);
    if (eraserPos.dx < bounds.left || eraserPos.dx > bounds.right ||
        eraserPos.dy < bounds.top || eraserPos.dy > bounds.bottom) {
      return false;
    }
    if (!stroke.isPolygonClosed && path.contains(eraserPos)) return true;

    final polygon = stroke.lowQualityPolygon;
    if (polygon.isEmpty) return false;
    final sqrHitRadius = square(hitRadius);
    for (int i = 0; i < polygon.length; i++) {
      final Offset a = polygon[i];
      final Offset b = polygon[(i + 1) % polygon.length];
      if (sqrDistanceToSegment(eraserPos, a, b) <= sqrHitRadius) return true;
    }
    return false;
  }
}
