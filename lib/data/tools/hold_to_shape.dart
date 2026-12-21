import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:one_dollar_unistroke_recognizer/one_dollar_unistroke_recognizer.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';

/// Geometric descriptor for a one-stroke vector arrow (e.g. force vectors in
/// mechanics or current arrows in circuit schematics).
class DetectedArrow {
  const new({
    required this.tail,
    required this.tip,
  });

  final Offset tail;
  final Offset tip;

  double get length => (tip - tail).distance;

  /// Builds the 5-vertex vector polyline `[tail, tip, leftWing, tip, rightWing]`
  /// for clean rendering and lossless `.sbn2` persistence.
  List<Offset> toPolyline({required double strokeSize}) {
    final vec = tip - tail;
    final len = vec.distance;
    if (len < 1.0) return [tail, tip];
    final angle = math.atan2(vec.dy, vec.dx);
    final headLen = (len * 0.22).clamp(
      math.max(strokeSize * 2.8, 13.0),
      math.max(strokeSize * 5.8, 28.0),
    );
    const wingAngle = 27.5 * math.pi / 180.0;
    final leftWing = Offset(
      tip.dx - headLen * math.cos(angle - wingAngle),
      tip.dy - headLen * math.sin(angle - wingAngle),
    );
    final rightWing = Offset(
      tip.dx - headLen * math.cos(angle + wingAngle),
      tip.dy - headLen * math.sin(angle + wingAngle),
    );
    return [tail, tip, leftWing, tip, rightWing];
  }
}

/// Snaps [end] relative to [start] onto clean engineering angles (`0°`, `45°`,
/// `90°`, `135°`, `180°` within `6°`, and `30°`/`60°` within `3.5°`).
Offset snapEngineeringEndpoint(Offset start, Offset end) {
  final vec = end - start;
  final len = vec.distance;
  if (len < 8.0) return end;
  final rawDeg = math.atan2(vec.dy, vec.dx) * 180.0 / math.pi;

  const primaryTargets = <double>[
    -180,
    -135,
    -90,
    -45,
    0,
    45,
    90,
    135,
    180,
  ];
  for (final target in primaryTargets) {
    if ((rawDeg - target).abs() <= 6.0) {
      final rad = target * math.pi / 180.0;
      return Offset(
        start.dx + len * math.cos(rad),
        start.dy + len * math.sin(rad),
      );
    }
  }

  const secondaryTargets = <double>[
    -150,
    -120,
    -60,
    -30,
    30,
    60,
    120,
    150,
  ];
  for (final target in secondaryTargets) {
    if ((rawDeg - target).abs() <= 3.5) {
      final rad = target * math.pi / 180.0;
      return Offset(
        start.dx + len * math.cos(rad),
        start.dy + len * math.sin(rad),
      );
    }
  }
  return end;
}

/// Converts [rawStroke] into a clean geometric stroke corresponding to
/// [detectedShape] (or [detectedArrow] when a one-stroke arrow was recognized),
/// preserving color, width, page info, and tool identity.
Stroke convertDetectedShapeToStroke(
  Stroke rawStroke,
  RecognizedUnistroke detectedShape, {
  DetectedArrow? detectedArrow,
}) {
  if (detectedArrow != null && detectedArrow.length >= 16.0) {
    final vertices = detectedArrow.toPolyline(
      strokeSize: rawStroke.options.size,
    );
    return Stroke(
      color: rawStroke.color,
      pressureEnabled: false,
      options: rawStroke.options.copyWith(
        isComplete: true,
        smoothing: 0,
        streamline: 0,
        thinning: 0,
        simulatePressure: false,
        start: StrokeEndOptions.start(taperEnabled: false),
        end: StrokeEndOptions.end(taperEnabled: false),
      ),
      pageIndex: rawStroke.pageIndex,
      page: rawStroke.page,
      toolId: rawStroke.toolId,
    )..addPoints(vertices);
  }

  switch (detectedShape.name) {
    case null:
      return rawStroke;
    case DefaultUnistrokeNames.line:
      if (rawStroke.length < 2) return rawStroke;
      final pts = rawStroke.pointVectors;
      final start = Offset(pts.first.x, pts.first.y);
      final snappedEnd = snapEngineeringEndpoint(
        start,
        Offset(pts.last.x, pts.last.y),
      );
      final avgPressure =
          pts.fold<double>(0.0, (acc, p) => acc + (p.pressure ?? 0.5)) /
          pts.length;
      rawStroke.replacePoints([
        PointVector(start.dx, start.dy, avgPressure),
        PointVector(snappedEnd.dx, snappedEnd.dy, avgPressure),
        PointVector(snappedEnd.dx, snappedEnd.dy, avgPressure),
      ]);
      rawStroke.options
        ..isComplete = true
        ..start.taperEnabled = false
        ..end.taperEnabled = false;
      rawStroke.markPolygonNeedsUpdating();
      return rawStroke;
    case DefaultUnistrokeNames.rectangle:
      final rect = detectedShape.convertToRect();
      if (rect.isEmpty || !rect.isFinite) return rawStroke;
      return RectangleStroke(
        color: rawStroke.color,
        pressureEnabled: rawStroke.pressureEnabled,
        options: rawStroke.options.copyWith(isComplete: true),
        pageIndex: rawStroke.pageIndex,
        page: rawStroke.page,
        toolId: rawStroke.toolId,
        rect: rect,
      );
    case DefaultUnistrokeNames.circle:
      final (center, radius) = detectedShape.convertToCircle();
      if (!center.isFinite || !radius.isFinite || radius <= 0) {
        return rawStroke;
      }
      return CircleStroke(
        color: rawStroke.color,
        pressureEnabled: rawStroke.pressureEnabled,
        options: rawStroke.options.copyWith(isComplete: true),
        pageIndex: rawStroke.pageIndex,
        page: rawStroke.page,
        toolId: rawStroke.toolId,
        center: center,
        radius: radius,
      );
    case DefaultUnistrokeNames.triangle:
    case DefaultUnistrokeNames.star:
      final polygon = detectedShape.convertToCanonicalPolygon();
      if (polygon.length < 3) return rawStroke;
      return Stroke(
        color: rawStroke.color,
        pressureEnabled: rawStroke.pressureEnabled,
        options: rawStroke.options.copyWith(
          isComplete: true,
          smoothing: 0,
          streamline: 0,
        ),
        pageIndex: rawStroke.pageIndex,
        page: rawStroke.page,
        toolId: rawStroke.toolId,
      )..addPoints(polygon);
  }
}

/// Tracks Goodnotes-style pen dwell at the end of a regular stroke to detect
/// and preview geometric shapes and engineering arrows without switching tools.
class HoldToShapeTracker {
  new({
    this.dwellDuration = const Duration(milliseconds: 420),
    this.dwellRadius = 8.0,
    this.cancelMoveRadius = 14.0,
    this.minPathLength = 24.0,
    this.minPoints = 6,
    this.minShapeScore = 0.72,
  });

  final Duration dwellDuration;
  final double dwellRadius;
  final double cancelMoveRadius;
  final double minPathLength;
  final int minPoints;
  final double minShapeScore;

  static const _minLineScore = 0.70;

  RecognizedUnistroke? snappedShape;
  DetectedArrow? snappedArrow;

  var _enabled = false;
  VoidCallback? _onStateChanged;
  Timer? _dwellTimer;
  Offset? _anchor;
  Offset? _lastPosition;
  var _pathLength = 0.0;
  Stroke? _currentStroke;

  void start(
    Offset position, {
    required bool enabled,
    required VoidCallback onStateChanged,
  }) {
    _dwellTimer?.cancel();
    _dwellTimer = null;
    final hadSnapped = snappedShape != null || snappedArrow != null;
    snappedShape = null;
    snappedArrow = null;
    _enabled = enabled;
    _onStateChanged = onStateChanged;
    _anchor = position;
    _lastPosition = position;
    _pathLength = 0.0;
    _currentStroke = null;
    if (hadSnapped) {
      onStateChanged();
    }
  }

  void update(Offset position, Stroke? currentStroke) {
    if (!_enabled || currentStroke == null) return;

    _currentStroke = currentStroke;
    if (_lastPosition != null) {
      _pathLength += (position - _lastPosition!).distance;
    }
    _lastPosition = position;

    if (snappedShape != null) {
      final anchor = _anchor;
      if (anchor != null && (position - anchor).distance > cancelMoveRadius) {
        snappedShape = null;
        snappedArrow = null;
        _anchor = position;
        _scheduleDwellTimer();
        _onStateChanged?.call();
      }
      return;
    }

    final anchor = _anchor;
    if (anchor == null || (position - anchor).distance > dwellRadius) {
      _anchor = position;
      _scheduleDwellTimer();
    } else if (_dwellTimer == null &&
        _pathLength >= minPathLength &&
        currentStroke.length >= minPoints) {
      _scheduleDwellTimer();
    }
  }

  RecognizedUnistroke? finish() {
    _dwellTimer?.cancel();
    _dwellTimer = null;
    final result = snappedShape;
    snappedShape = null;
    snappedArrow = null;
    _enabled = false;
    _onStateChanged = null;
    _anchor = null;
    _lastPosition = null;
    _pathLength = 0.0;
    _currentStroke = null;
    return result;
  }

  /// Finishes tracking and returns both the snapped shape and optional arrow.
  (RecognizedUnistroke?, DetectedArrow?) finishWithArrow() {
    final arrow = snappedArrow;
    final shape = finish();
    return (shape, arrow);
  }

  void cancel() {
    _dwellTimer?.cancel();
    _dwellTimer = null;
    final hadSnapped = snappedShape != null || snappedArrow != null;
    final callback = _onStateChanged;
    snappedShape = null;
    snappedArrow = null;
    _enabled = false;
    _onStateChanged = null;
    _anchor = null;
    _lastPosition = null;
    _pathLength = 0.0;
    _currentStroke = null;
    if (hadSnapped) {
      callback?.call();
    }
  }

  void _scheduleDwellTimer() {
    _dwellTimer?.cancel();
    _dwellTimer = Timer(dwellDuration, _onDwellTimeout);
  }

  void _onDwellTimeout() {
    _dwellTimer = null;
    if (!_enabled) return;
    final stroke = _currentStroke;
    if (stroke == null) return;
    if (_pathLength < minPathLength || stroke.length < minPoints) return;

    // 1. Check for one-stroke arrow (`---->` with single or V-barb hook) first
    // before general shapes misclassify the arrow barb as a triangle.
    final arrow = detectOneStrokeArrow(stroke, minShaftLength: minPathLength);
    if (arrow != null) {
      snappedArrow = arrow;
      snappedShape = RecognizedUnistroke(
        DefaultUnistrokeNames.line,
        1.0,
        originalPoints: [arrow.tail, arrow.tip],
        referenceUnistrokes: default$1Unistrokes,
      );
      _anchor = _lastPosition ?? _anchor;
      _fireHaptic();
      _onStateChanged?.call();
      return;
    }

    final detected = _detectValidShape(stroke);
    if (detected == null) return;

    snappedArrow = null;
    snappedShape = detected;
    _anchor = _lastPosition ?? _anchor;
    _fireHaptic();
    _onStateChanged?.call();
  }

  static void _fireHaptic() {
    try {
      HapticFeedback.selectionClick().ignore();
    } catch (_) {
      // Ignore haptic feedback errors when Flutter bindings are absent.
    }
  }

  /// Detects a one-stroke arrow: a straight shaft from `offsets.first` to a
  /// distinct apex (`tip`) followed by 1 or 2 short backward-angled barbs.
  static DetectedArrow? detectOneStrokeArrow(
    Stroke stroke, {
    double minShaftLength = 28.0,
  }) {
    final offsets = [
      for (final p in stroke.recognitionPoints) Offset(p[0], p[1]),
    ];
    if (offsets.length < 6) return null;

    final start = offsets.first;
    var apexIdx = -1;
    var maxDistFromStart = 0.0;
    for (var i = 2; i < offsets.length - 1; i++) {
      final d = (offsets[i] - start).distance;
      if (d > maxDistFromStart) {
        maxDistFromStart = d;
        apexIdx = i;
      }
    }
    if (apexIdx < 3 || maxDistFromStart < minShaftLength) return null;

    final tip = offsets[apexIdx];
    final shaftVec = tip - start;
    final shaftLen = shaftVec.distance;

    // 1. Verify the shaft `[0..apexIdx]` is genuinely straight.
    var shaftArc = 0.0;
    var maxShaftPerp = 0.0;
    for (var i = 0; i <= apexIdx; i++) {
      final pt = offsets[i];
      if (i > 0) shaftArc += (pt - offsets[i - 1]).distance;
      final perp =
          ((pt.dx - start.dx) * shaftVec.dy -
                  (pt.dy - start.dy) * shaftVec.dx)
              .abs() /
          shaftLen;
      if (perp > maxShaftPerp) maxShaftPerp = perp;
    }
    if (shaftArc > shaftLen * 1.14) return null;
    if (maxShaftPerp > math.max(9.0, shaftLen * 0.06)) return null;

    // 2. Verify the trailing barb `[apexIdx..end]` folds sharply backward
    // toward the shaft (`cosTheta < -0.35`) and is arrow-head sized (`10%..55%`
    // of shaft length), without closing back near `start` (which would be a triangle/rect).
    final end = offsets.last;
    if ((end - start).distance < shaftLen * 0.42) return null;

    var tailArc = 0.0;
    for (var i = apexIdx + 1; i < offsets.length; i++) {
      tailArc += (offsets[i] - offsets[i - 1]).distance;
    }
    if (tailArc < math.max(8.0, shaftLen * 0.08) ||
        tailArc > shaftLen * 0.85) {
      return null;
    }

    // Check initial barb departure direction from `tip`.
    Offset? barbEnd;
    for (var i = apexIdx + 1; i < offsets.length; i++) {
      if ((offsets[i] - tip).distance >= 6.0) {
        barbEnd = offsets[i];
        break;
      }
    }
    barbEnd ??= end;
    final barbVec = barbEnd - tip;
    final barbLen = barbVec.distance;
    if (barbLen < 5.0) return null;

    final cosTheta =
        (shaftVec.dx * barbVec.dx + shaftVec.dy * barbVec.dy) /
        (shaftLen * barbLen);
    // Barb must fold back at ~115°..172° relative to forward shaft direction,
    // while having enough lateral spread (`|cross|`) so it's not a backtrack scribble.
    final lateral =
        (shaftVec.dx * barbVec.dy - shaftVec.dy * barbVec.dx).abs() /
        (shaftLen * barbLen);
    if (cosTheta > -0.32 || lateral < 0.14) return null;

    final snappedTip = snapEngineeringEndpoint(start, tip);
    return DetectedArrow(tail: start, tip: snappedTip);
  }

  RecognizedUnistroke? _detectValidShape(Stroke stroke) {
    final geometricLine = _detectGeometricLine(stroke);
    if (geometricLine != null) {
      return geometricLine;
    }

    final shape = stroke.detectShape();
    if (shape != null && shape.name != null) {
      final threshold = shape.name == DefaultUnistrokeNames.line
          ? _minLineScore
          : minShapeScore;
      if (shape.score >= threshold) {
        return shape;
      }
    }

    if (stroke.isStraightLine()) {
      final offsets = [
        for (final p in stroke.recognitionPoints) Offset(p[0], p[1]),
      ];
      if (offsets.length >= 2) {
        return RecognizedUnistroke(
          DefaultUnistrokeNames.line,
          1.0,
          originalPoints: offsets,
          referenceUnistrokes: default$1Unistrokes,
        );
      }
    }

    return null;
  }

  RecognizedUnistroke? _detectGeometricLine(Stroke stroke) {
    final offsets = [
      for (final p in stroke.recognitionPoints) Offset(p[0], p[1]),
    ];
    if (offsets.length < 3) return null;

    final start = offsets.first;
    final end = offsets.last;
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final chordLen = math.sqrt(dx * dx + dy * dy);
    if (chordLen < minPathLength) return null;

    var totalLen = 0.0;
    var maxPerp = 0.0;
    for (var i = 0; i < offsets.length; i++) {
      final pt = offsets[i];
      if (i > 0) {
        totalLen += (pt - offsets[i - 1]).distance;
      }
      final perp =
          ((pt.dx - start.dx) * dy - (pt.dy - start.dy) * dx).abs() / chordLen;
      if (perp > maxPerp) maxPerp = perp;
    }

    final maxAllowedDeviation = math.max(8.0, chordLen * 0.045);
    if (maxPerp <= maxAllowedDeviation && totalLen <= chordLen * 1.15) {
      return RecognizedUnistroke(
        DefaultUnistrokeNames.line,
        1.0,
        originalPoints: offsets,
        referenceUnistrokes: default$1Unistrokes,
      );
    }
    return null;
  }
}
