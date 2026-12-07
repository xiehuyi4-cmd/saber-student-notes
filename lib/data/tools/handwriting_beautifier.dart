import 'dart:math' as math;
import 'dart:ui';

import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';

/// Strength levels for post-stroke handwriting beautification.
enum HandwritingBeautifyLevel { off, natural, crisp }

extension HandwritingBeautifyLevelX on HandwritingBeautifyLevel {
  String get label => switch (this) {
    .off => '关闭',
    .natural => '自然微修',
    .crisp => '清晰工整',
  };

  String get description => switch (this) {
    .off => '完全保留原始手写轨迹，不做抬笔修整或平滑',
    .natural => '自动清理抬笔小勾刺并轻度抚平抖动，保留汉字折角与个人字迹',
    .crisp => '更稳的笔画平滑与压感过渡，适合工整中文笔记与公式书写',
  };
}

/// Pure-geometry handwriting polish & calligraphic taper utilities.
///
/// Designed specifically for stylus note-taking (Chinese characters and math
/// notation): trims accidental lift-off hooks, smooths hand micro-jitter while
/// strictly preserving sharp stroke corners, and stabilizes pressure spikes.
abstract final class HandwritingBeautifier {
  static const maxEndTaperLength = 36.0;
  static const maxStartTaperLength = 18.0;

  /// Reads a normalized `[0.0, 1.0]` taper intensity from [options].
  static double readTaperFactor(StrokeOptions options) {
    if (!options.start.taperEnabled && !options.end.taperEnabled) {
      return 0.0;
    }
    final endTaper = options.end.taperEnabled ? options.end.customTaper : null;
    final startTaper = options.start.taperEnabled
        ? options.start.customTaper
        : null;
    final raw = endTaper ?? (startTaper != null ? startTaper * 2.0 : 18.0);
    return (raw / maxEndTaperLength).clamp(0.0, 1.0).toDouble();
  }

  /// Applies an asymmetric natural nib taper (shorter entry, graceful exit)
  /// onto [options] for normalized [factor] in `[0.0, 1.0]`.
  static void applyTaper(StrokeOptions options, double factor) {
    final clamped = factor.clamp(0.0, 1.0).toDouble();
    if (clamped <= 0.02) {
      options.start.taperEnabled = false;
      options.start.customTaper = null;
      options.end.taperEnabled = false;
      options.end.customTaper = null;
      return;
    }

    final startLength = ((clamped * maxStartTaperLength) * 10).round() / 10.0;
    final endLength = ((clamped * maxEndTaperLength) * 10).round() / 10.0;
    options.start.taperEnabled = true;
    options.start.customTaper = math.max(2.0, startLength);
    options.end.taperEnabled = true;
    options.end.customTaper = math.max(4.0, endLength);
  }

  /// Polishes a completed freehand [stroke] in-place according to [level].
  ///
  /// Returns `true` if the stroke points were updated.
  static bool polishStroke(Stroke stroke, HandwritingBeautifyLevel level) {
    if (level == .off) return false;
    if (stroke.toolId != .fountainPen &&
        stroke.toolId != .ballpointPen &&
        stroke.toolId != .pencil) {
      return false;
    }
    if (stroke.points.length < 4) return false;

    final polished = polishPoints(
      stroke.points,
      strokeSize: stroke.options.size,
      pressureEnabled: stroke.pressureEnabled,
      level: level,
    );
    stroke.points
      ..clear()
      ..addAll(polished);
    stroke.markPolygonNeedsUpdating();
    return true;
  }

  /// Runs the 3-stage polish pipeline on a detached list of [points]:
  /// 1. Terminal lift-off / touchdown hook trimming.
  /// 2. Corner-preserving micro-jitter smoothing.
  /// 3. Zero-phase pressure curve stabilization.
  static List<PointVector> polishPoints(
    List<PointVector> points, {
    required double strokeSize,
    required bool pressureEnabled,
    required HandwritingBeautifyLevel level,
  }) {
    if (level == .off || points.length < 4) {
      return List<PointVector>.from(points);
    }

    var working = trimTerminalHooks(points, strokeSize: strokeSize);
    working = smoothPreservingCorners(working, level: level);
    if (pressureEnabled) {
      working = smoothPressure(working, level: level);
    }
    return working;
  }

  /// Trims tiny sharp reverse hooks caused by stylus touchdown/lift-off noise
  /// while leaving short dots/punctuation untouched.
  static List<PointVector> trimTerminalHooks(
    List<PointVector> points, {
    required double strokeSize,
  }) {
    if (points.length < 4) return List<PointVector>.from(points);

    final totalLen = _polylineLength(points);
    if (totalLen < math.max(strokeSize * 3.0, 16.0)) {
      return List<PointVector>.from(points);
    }

    final out = List<PointVector>.from(points);
    final maxEndHookLen = math.max(strokeSize * 1.8, 12.0);
    final maxStartHookLen = math.max(strokeSize * 1.4, 9.0);

    // Trim at most 2 lift-off artifact samples from the tail.
    for (var pass = 0; pass < 2 && out.length >= 4; pass++) {
      final a = out[out.length - 3];
      final b = out[out.length - 2];
      final c = out[out.length - 1];
      final prev = Offset(b.x - a.x, b.y - a.y);
      final tail = Offset(c.x - b.x, c.y - b.y);
      final prevLen = prev.distance;
      final tailLen = tail.distance;
      if (tailLen > maxEndHookLen || tailLen >= totalLen * 0.22) break;
      if (tailLen < 0.75) {
        out.removeLast();
        continue;
      }
      if (prevLen < 2.0) break;
      final cosTheta =
          (prev.dx * tail.dx + prev.dy * tail.dy) / (prevLen * tailLen);
      if (cosTheta < -0.25) {
        out.removeLast();
      } else {
        break;
      }
    }

    // Trim at most 1 sharp backward touchdown glitch from the start.
    if (out.length >= 6) {
      final a = out[0];
      final b = out[1];
      final c = out[2];
      final head = Offset(b.x - a.x, b.y - a.y);
      final next = Offset(c.x - b.x, c.y - b.y);
      final headLen = head.distance;
      final nextLen = next.distance;
      if (headLen <= maxStartHookLen &&
          headLen < totalLen * 0.16 &&
          nextLen >= 2.0) {
        final cosTheta =
            (head.dx * next.dx + head.dy * next.dy) / (headLen * nextLen);
        if (cosTheta < -0.35) {
          out.removeAt(0);
        }
      }
    }

    return out;
  }

  /// Smooths hand tremor along straight and curved segments while keeping
  /// sharp bends (such as Chinese stroke corners and math vertices) crisp.
  static List<PointVector> smoothPreservingCorners(
    List<PointVector> points, {
    required HandwritingBeautifyLevel level,
  }) {
    if (level == .off || points.length < 4) {
      return List<PointVector>.from(points);
    }

    final cornerCosThreshold = level == .crisp ? 0.62 : 0.72;
    final passes = level == .crisp ? 2 : 1;
    final alpha = level == .crisp ? 0.44 : 0.34;

    final n = points.length;
    final isCorner = List<bool>.filled(n, false);
    isCorner[0] = true;
    isCorner[n - 1] = true;

    for (var i = 1; i < n - 1; i++) {
      final curr = points[i];
      var prevIdx = i - 1;
      if (prevIdx > 0 && _dist(points[prevIdx], curr) < 3.5) {
        prevIdx--;
      }
      var nextIdx = i + 1;
      if (nextIdx < n - 1 && _dist(curr, points[nextIdx]) < 3.5) {
        nextIdx++;
      }
      final v1 = Offset(curr.x - points[prevIdx].x, curr.y - points[prevIdx].y);
      final v2 = Offset(points[nextIdx].x - curr.x, points[nextIdx].y - curr.y);
      final len1 = v1.distance;
      final len2 = v2.distance;
      if (len1 < 0.5 || len2 < 0.5) continue;
      final cosTheta = (v1.dx * v2.dx + v1.dy * v2.dy) / (len1 * len2);
      if (cosTheta < cornerCosThreshold) {
        isCorner[i] = true;
      }
    }

    var current = List<PointVector>.from(points);
    for (var pass = 0; pass < passes; pass++) {
      final next = List<PointVector>.from(current);
      for (var i = 1; i < n - 1; i++) {
        if (isCorner[i]) continue;
        final weight = (isCorner[i - 1] || isCorner[i + 1])
            ? alpha * 0.45
            : alpha;
        final prev = current[i - 1];
        final curr = current[i];
        final after = current[i + 1];
        final midX = (prev.x + after.x) * 0.5;
        final midY = (prev.y + after.y) * 0.5;
        next[i] = PointVector(
          curr.x + (midX - curr.x) * weight,
          curr.y + (midY - curr.y) * weight,
          curr.pressure,
        );
      }
      current = next;
    }

    return current;
  }

  /// Applies zero-phase bidirectional EMA smoothing to stylus pressure samples
  /// and suppresses lift-off pressure spikes.
  static List<PointVector> smoothPressure(
    List<PointVector> points, {
    required HandwritingBeautifyLevel level,
  }) {
    if (level == .off || points.length < 4) {
      return List<PointVector>.from(points);
    }

    final pressures = <double>[];
    for (final pt in points) {
      final p = pt.pressure;
      if (p == null) {
        return List<PointVector>.from(points);
      }
      pressures.add(p.clamp(0.05, 1.0).toDouble());
    }

    final n = pressures.length;
    // Clamp sudden upward pressure spike on lift-off to keep exits clean.
    if (pressures[n - 1] > pressures[n - 2] * 1.25) {
      pressures[n - 1] = (pressures[n - 2] * 0.85).clamp(0.05, 1.0).toDouble();
    }

    final beta = level == .crisp ? 0.45 : 0.32;
    final fwd = List<double>.filled(n, 0);
    final bwd = List<double>.filled(n, 0);

    fwd[0] = pressures[0];
    for (var i = 1; i < n; i++) {
      fwd[i] = fwd[i - 1] * beta + pressures[i] * (1.0 - beta);
    }

    bwd[n - 1] = pressures[n - 1];
    for (var i = n - 2; i >= 0; i--) {
      bwd[i] = bwd[i + 1] * beta + pressures[i] * (1.0 - beta);
    }

    return [
      for (var i = 0; i < n; i++)
        PointVector(
          points[i].x,
          points[i].y,
          ((fwd[i] + bwd[i]) * 0.5).clamp(0.05, 1.0).toDouble(),
        ),
    ];
  }

  static double _dist(PointVector a, PointVector b) {
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    return math.sqrt(dx * dx + dy * dy);
  }

  static double _polylineLength(List<PointVector> points) {
    var total = 0.0;
    for (var i = 1; i < points.length; i++) {
      total += _dist(points[i - 1], points[i]);
    }
    return total;
  }
}
