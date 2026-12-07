import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:one_dollar_unistroke_recognizer/one_dollar_unistroke_recognizer.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';

/// Converts [rawStroke] into a clean geometric stroke corresponding to
/// [detectedShape], preserving color, width, page info, and tool identity.
/// Returns [rawStroke] unchanged if the shape is unknown or degenerate.
Stroke convertDetectedShapeToStroke(
  Stroke rawStroke,
  RecognizedUnistroke detectedShape,
) {
  switch (detectedShape.name) {
    case null:
      return rawStroke;
    case DefaultUnistrokeNames.line:
      if (rawStroke.length < 2) return rawStroke;
      return rawStroke
        ..convertToLine()
        ..markPolygonNeedsUpdating();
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
/// and preview geometric shapes without switching to [ShapePen].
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
    final hadSnapped = snappedShape != null;
    snappedShape = null;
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
    _enabled = false;
    _onStateChanged = null;
    _anchor = null;
    _lastPosition = null;
    _pathLength = 0.0;
    _currentStroke = null;
    return result;
  }

  void cancel() {
    _dwellTimer?.cancel();
    _dwellTimer = null;
    final hadSnapped = snappedShape != null;
    final callback = _onStateChanged;
    snappedShape = null;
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

    final detected = _detectValidShape(stroke);
    if (detected == null) return;

    snappedShape = detected;
    _anchor = _lastPosition ?? _anchor;
    try {
      HapticFeedback.selectionClick().ignore();
    } catch (_) {
      // Ignore haptic feedback errors when Flutter bindings are absent.
    }
    _onStateChanged?.call();
  }

  RecognizedUnistroke? _detectValidShape(Stroke stroke) {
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

    return _detectGeometricLine(stroke);
  }

  /// Pure geometric straight-line detector that works even for perfectly
  /// horizontal or vertical strokes where `$1` bounding-box scaling divides
  /// by zero.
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
      final perp = ((pt.dx - start.dx) * dy - (pt.dy - start.dy) * dx).abs() /
          chordLen;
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
