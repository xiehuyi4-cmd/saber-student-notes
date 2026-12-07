import 'dart:math' as math;
import 'dart:ui';

import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/tools/eraser.dart';

/// Detects Goodnotes-style scribble-to-erase gestures drawn with a regular pen
/// and returns the existing page strokes covered by the scribble.
///
/// Strictly guards against false positives on Chinese characters, math symbols,
/// and blank-space writing by requiring:
/// 1. At least 3 meaningful back-and-forth direction reversals (> 120°);
/// 2. Compact high path density relative to bounding-box diagonal;
/// 3. Actual overlap with at least one existing stroke on the page.
abstract final class ScribbleEraser {
  static const minPoints = 10;
  static const minReversals = 3;
  static const minPathLength = 75.0;
  static const minDiagonal = 18.0;
  static const maxDiagonal = 520.0;
  static const minDensityRatio = 2.85;
  static const reversalCosThreshold = -0.50; // > 120 degrees

  /// Returns `true` if [stroke] geometrically qualifies as an intentional
  /// back-and-forth scribble gesture (independent of page overlap).
  static bool isScribbleGesture(Stroke stroke) {
    if (stroke.toolId != .fountainPen &&
        stroke.toolId != .ballpointPen &&
        stroke.toolId != .pencil) {
      return false;
    }
    return isScribblePoints(
      stroke.pointVectors,
      strokeSize: stroke.options.size,
    );
  }

  /// Pure point-level geometry check for unit testing and gesture detection.
  static bool isScribblePoints(
    List<PointVector> points, {
    double strokeSize = 5.0,
  }) {
    if (points.length < minPoints) return false;

    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;
    var totalLen = 0.0;

    for (var i = 0; i < points.length; i++) {
      final pt = points[i];
      if (!pt.isFinite) continue;
      if (pt.x < minX) minX = pt.x;
      if (pt.y < minY) minY = pt.y;
      if (pt.x > maxX) maxX = pt.x;
      if (pt.y > maxY) maxY = pt.y;
      if (i > 0 && points[i - 1].isFinite) {
        final dx = pt.x - points[i - 1].x;
        final dy = pt.y - points[i - 1].y;
        totalLen += math.sqrt(dx * dx + dy * dy);
      }
    }

    if (!minX.isFinite || totalLen < minPathLength) return false;

    final width = maxX - minX;
    final height = maxY - minY;
    final diagonal = math.sqrt(width * width + height * height);
    if (diagonal < minDiagonal || diagonal > maxDiagonal) return false;

    if (totalLen / diagonal < minDensityRatio) return false;

    final minSegmentLen = math.max(strokeSize * 1.6, 9.0);
    final reversals = countDirectionReversals(
      points,
      minSegmentLength: minSegmentLen,
    );
    return reversals >= minReversals;
  }

  /// Counts back-and-forth sweep reversals along [points] after filtering out
  /// sub-segment stylus micro-jitter. Handles both sharp V-turns and smooth
  /// rounded U-turns.
  static int countDirectionReversals(
    List<PointVector> points, {
    double minSegmentLength = 9.0,
  }) {
    if (points.length < 4) return 0;

    final anchors = <Offset>[];
    for (final pt in points) {
      if (!pt.isFinite) continue;
      final offset = Offset(pt.x, pt.y);
      if (anchors.isEmpty ||
          (offset - anchors.last).distance >= minSegmentLength) {
        anchors.add(offset);
      }
    }
    if (anchors.length < 4) return 0;

    Offset? referenceDir;
    var reversals = 0;

    for (var i = 1; i < anchors.length; i++) {
      final delta = anchors[i] - anchors[i - 1];
      final dist = delta.distance;
      if (dist < minSegmentLength * 0.6) continue;
      final dir = Offset(delta.dx / dist, delta.dy / dist);

      if (referenceDir == null) {
        referenceDir = dir;
        continue;
      }

      final dot = referenceDir.dx * dir.dx + referenceDir.dy * dir.dy;
      if (dot < reversalCosThreshold) {
        reversals++;
        referenceDir = dir;
      } else if (dot > 0.75) {
        // Gently track slight drift along the current sweep direction.
        final blended = Offset(
          referenceDir.dx * 0.7 + dir.dx * 0.3,
          referenceDir.dy * 0.7 + dir.dy * 0.3,
        );
        final len = blended.distance;
        if (len > 0.001) {
          referenceDir = Offset(blended.dx / len, blended.dy / len);
        }
      }
    }

    return reversals;
  }

  /// Evaluates [candidateScribble] against [existingStrokes] on the same page.
  ///
  /// Returns the list of overlapped existing strokes to erase, or an empty
  /// list if the gesture is not a scribble or does not meaningfully cover any
  /// existing ink.
  static List<Stroke> findStrokesToErase(
    Stroke candidateScribble,
    List<Stroke> existingStrokes,
  ) {
    if (existingStrokes.isEmpty) return const [];
    if (!isScribbleGesture(candidateScribble)) return const [];

    final scribbleSamples = _samplePoints(
      candidateScribble.pointVectors,
      step: 8.0,
    );
    if (scribbleSamples.isEmpty) return const [];

    final scribbleBounds = _boundsOf(scribbleSamples);
    final baseHitRadius = math.max(candidateScribble.options.size * 1.4, 10.0);
    final expandedScribbleBounds = scribbleBounds.inflate(baseHitRadius);

    final matched = <Stroke>[];
    for (final existing in existingStrokes) {
      if (identical(existing, candidateScribble)) continue;
      if (existing.isEmpty) continue;

      final existingPath = existing.lowQualityPath;
      final existingBounds = existingPath.getBounds();
      final hitRadius =
          baseHitRadius +
          (existing.isPolygonClosed ? existing.options.size / 2 : 0.0);

      if (!expandedScribbleBounds.overlaps(
        existingBounds.inflate(hitRadius),
      )) {
        continue;
      }

      final polygon = existing.lowQualityPolygon;
      if (polygon.isEmpty) continue;

      final sqrHitRadius = square(hitRadius);
      var hitCount = 0;
      for (final sample in scribbleSamples) {
        if (!existingBounds.inflate(hitRadius).contains(sample)) continue;
        if (_pointHitsStroke(
          sample,
          existing,
          existingPath,
          polygon,
          sqrHitRadius,
        )) {
          hitCount++;
          if (hitCount >= 2) break;
        }
      }

      // Require >= 2 hits or full center coverage so a stray 1-pixel graze on
      // an unrelated neighbor stroke does not erase it.
      if (hitCount >= 2 ||
          (hitCount == 1 && scribbleBounds.contains(existingBounds.center))) {
        matched.add(existing);
      }
    }

    return matched;
  }

  static bool _pointHitsStroke(
    Offset pt,
    Stroke stroke,
    Path path,
    List<Offset> polygon,
    double sqrHitRadius,
  ) {
    if (!stroke.isPolygonClosed && path.contains(pt)) return true;
    for (var i = 0; i < polygon.length; i++) {
      final a = polygon[i];
      final b = polygon[(i + 1) % polygon.length];
      if (sqrDistanceToSegment(pt, a, b) <= sqrHitRadius) return true;
    }
    return false;
  }

  static List<Offset> _samplePoints(
    List<PointVector> points, {
    required double step,
  }) {
    final samples = <Offset>[];
    Offset? prev;
    for (final pt in points) {
      if (!pt.isFinite) continue;
      final curr = Offset(pt.x, pt.y);
      if (prev == null) {
        samples.add(curr);
        prev = curr;
        continue;
      }
      final dist = (curr - prev).distance;
      if (dist >= step) {
        final segments = (dist / step).ceil();
        for (var s = 1; s <= segments; s++) {
          final t = s / segments;
          samples.add(Offset.lerp(prev, curr, t)!);
        }
        prev = curr;
      }
    }
    if (points.isNotEmpty && points.last.isFinite) {
      final last = Offset(points.last.x, points.last.y);
      if (samples.isEmpty || (samples.last - last).distance > 1.0) {
        samples.add(last);
      }
    }
    return samples;
  }

  static Rect _boundsOf(List<Offset> pts) {
    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;
    for (final pt in pts) {
      if (pt.dx < minX) minX = pt.dx;
      if (pt.dy < minY) minY = pt.dy;
      if (pt.dx > maxX) maxX = pt.dx;
      if (pt.dy > maxY) maxY = pt.dy;
    }
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }
}
