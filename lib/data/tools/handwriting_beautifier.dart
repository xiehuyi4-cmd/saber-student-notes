import 'dart:math' as math;
import 'dart:ui';

import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:sbn/tool_id.dart';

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

/// Non-linear pressure response curves tuned for writing on glass tablet screens.
enum StylusPressureCurve { lightEffortless, balanced, firmControl }

extension StylusPressureCurveX on StylusPressureCurve {
  String get label => switch (this) {
    .lightEffortless => '轻盈省力',
    .balanced => '标准均衡',
    .firmControl => '硬朗控笔',
  };

  /// Maps raw hardware pressure `[0, 1]` onto a dry-ink, anti-bleeding curve
  /// tuned for glass screens so mid-pressure stays crisp instead of blobbing.
  double map(double raw) {
    final p = raw.clamp(0.04, 1.0).toDouble();
    return switch (this) {
      .lightEffortless =>
        (0.22 + 0.58 * math.pow(p, 0.78)).clamp(0.16, 0.80).toDouble(),
      .balanced => () {
        final smooth = p * p * (3.0 - 2.0 * p);
        final dry = 0.16 + 0.60 * (0.40 * smooth + 0.60 * p);
        return dry.clamp(0.12, 0.76).toDouble();
      }(),
      .firmControl =>
        (0.10 + 0.68 * math.pow(p, 1.25)).clamp(0.08, 0.78).toDouble(),
    };
  }
}

/// Nib geometry profiles tailored for Chinese characters and STEM formulas.
enum CalligraphyNibProfile { roundPen, gelBullet, chisel35 }

extension CalligraphyNibProfileX on CalligraphyNibProfile {
  String get label => switch (this) {
    .roundPen => '圆尖钢笔',
    .gelBullet => '子弹中性笔',
    .chisel35 => '35° 扁尖硬笔',
  };

  String get subtitle => switch (this) {
    .roundPen => '经典压感钢笔，随按压轻重自然变化',
    .gelBullet => '0.5mm 均匀主体 + 干净利落短出锋，写公式上下标不糊团',
    .chisel35 => '方向角调制：横细挺拔、竖捺厚重，玻璃屏上自带硬笔骨力',
  };
}

/// Real-time causal 1-Euro position filter + pressure slew limiter so strokes
/// feel steady while writing without lift-off jump or trailing lag.
class RealtimeStrokeStabilizer {
  static const _nibObliqueRad = 20.0 * math.pi / 180.0;
  static const _maxPressureDeltaPerStep = 0.22;

  Offset? _filteredPos;
  Offset? _prevFilteredPos;
  double? _filteredPressure;
  var _active = false;

  bool get isActive => _active;

  void reset({required bool enabled}) {
    _active = enabled;
    _filteredPos = null;
    _prevFilteredPos = null;
    _filteredPressure = null;
  }

  (Offset, double?) filterSample(
    Offset rawPos,
    double? rawPressure, {
    required HandwritingBeautifyLevel level,
    required StylusPressureCurve pressureCurve,
    required CalligraphyNibProfile nibProfile,
    required bool pressureEnabled,
  }) {
    if (!_active || level == .off) {
      return (rawPos, rawPressure);
    }

    Offset outPos;
    var isSharpTurn = false;
    if (_filteredPos == null) {
      outPos = rawPos;
    } else {
      final delta = rawPos - _filteredPos!;
      final speed = delta.distance;
      if (_prevFilteredPos != null) {
        final prevVec = _filteredPos! - _prevFilteredPos!;
        final prevLen = prevVec.distance;
        if (prevLen > 1.2 && speed > 1.2) {
          final cosTheta =
              (prevVec.dx * delta.dx + prevVec.dy * delta.dy) /
              (prevLen * speed);
          if (cosTheta < 0.35) {
            isSharpTurn = true;
          }
        }
      }

      if (isSharpTurn) {
        // Snap immediately at sharp Chinese stroke corners so turns never round.
        outPos = rawPos;
      } else {
        // 1-Euro style adaptive alpha: steady at low speed, ~1.0 at high speed.
        final baseAlpha = level == .crisp ? 0.56 : 0.68;
        final speedBoost = (speed / 16.0).clamp(0.0, 1.0);
        final alpha = (baseAlpha + (1.0 - baseAlpha) * speedBoost).clamp(
          0.45,
          1.0,
        );
        outPos = Offset(
          _filteredPos!.dx + delta.dx * alpha,
          _filteredPos!.dy + delta.dy * alpha,
        );
      }
    }

    double? outPressure = rawPressure;
    if (pressureEnabled && rawPressure != null) {
      var mapped = pressureCurve.map(rawPressure);
      mapped = HandwritingBeautifier.modulateNibPressure(
        mapped,
        from: _filteredPos,
        to: outPos,
        nibProfile: nibProfile,
        isCorner: isSharpTurn,
      );
      if (_filteredPressure != null) {
        final diff = (mapped - _filteredPressure!).clamp(
          -_maxPressureDeltaPerStep,
          _maxPressureDeltaPerStep,
        );
        outPressure = (_filteredPressure! + diff).clamp(0.04, 1.0).toDouble();
      } else {
        outPressure = mapped;
      }
      _filteredPressure = outPressure;
    } else if (!pressureEnabled && nibProfile == .chisel35) {
      // Allow chisel nib directional bone structure even on non-pressure pens.
      outPressure = HandwritingBeautifier.modulateNibPressure(
        0.56,
        from: _filteredPos,
        to: outPos,
        nibProfile: nibProfile,
        isCorner: isSharpTurn,
      );
    }

    _prevFilteredPos = _filteredPos;
    _filteredPos = outPos;
    return (outPos, outPressure);
  }

  static double chiselFactorForSegment(Offset from, Offset to) {
    final dx = to.dx - from.dx;
    final dy = to.dy - from.dy;
    if (dx.abs() < 0.25 && dy.abs() < 0.25) return 0.70;
    final theta = math.atan2(dy, dx);
    final s = math.sin(theta + _nibObliqueRad).abs();
    // Crisp dry-ink contrast without ink bleeding:
    // 横 (~0°): ~0.56x, 撇 (~135°): ~0.64x, 竖 (~90°): ~0.88x, 捺 (~45°): ~0.90x
    return (0.46 + 0.44 * s).clamp(0.46, 0.90).toDouble();
  }
}

/// Pure-geometry handwriting polish & calligraphic taper utilities.
///
/// Designed specifically for stylus note-taking (Chinese characters and math
/// notation): trims accidental lift-off hooks, smooths hand micro-jitter while
/// strictly preserving sharp stroke corners, adapts taper proportionally to
/// stroke arc-length, and stabilizes stylus pressure curves.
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

  /// Modulates normalized pressure according to [nibProfile] and stroke angle.
  static double modulateNibPressure(
    double basePressure, {
    required Offset? from,
    required Offset to,
    required CalligraphyNibProfile nibProfile,
    bool isCorner = false,
  }) {
    switch (nibProfile) {
      case .roundPen:
        final cornerBoost = isCorner ? 0.04 : 0.0;
        return (basePressure + cornerBoost).clamp(0.08, 0.82).toDouble();
      case .gelBullet:
        // Steady uniform 0.5mm gel-pen body with zero ink-bleeding spikes.
        final steady = 0.44 + (basePressure - 0.45) * 0.22;
        final cornerBoost = isCorner ? 0.05 : 0.0;
        return (steady + cornerBoost).clamp(0.18, 0.66).toDouble();
      case .chisel35:
        final dirFactor = from == null
            ? 0.70
            : RealtimeStrokeStabilizer.chiselFactorForSegment(from, to);
        final blended = (0.30 + 0.70 * basePressure) * dirFactor;
        final cornerBoost = isCorner ? 0.05 : 0.0;
        return (blended + cornerBoost).clamp(0.08, 0.84).toDouble();
    }
  }

  /// Adapts [base] stroke options proportionally to the stroke's arc length so
  /// short dots, math subscripts, and punctuation never turn into toothpicks,
  /// and attenuates `perfect_freehand`'s internal `streamline` on sharp-corner
  /// Chinese strokes so 90° turns (`横折`) never round into soft noodles.
  static StrokeOptions adaptOptionsForStroke(
    StrokeOptions base,
    List<PointVector> points, {
    required ToolId toolId,
    bool hasCorners = false,
  }) {
    if (toolId == .shapePen || toolId == .highlighter || points.length < 2) {
      return base;
    }

    final arcLen = _polylineLength(points);
    final isShort = arcLen < math.max(base.size * 2.4, 12.0);
    final maxStart = isShort ? arcLen * 0.12 : arcLen * 0.24;
    final maxEnd = isShort ? arcLen * 0.22 : arcLen * 0.42;

    var startOpts = base.start;
    if (base.start.taperEnabled) {
      final configured = base.start.customTaper ?? 10.0;
      final adapted = math.min(configured, math.max(0.5, maxStart));
      startOpts = StrokeEndOptions.start(
        taperEnabled: adapted >= 0.8,
        customTaper: adapted,
        cap: base.start.cap,
      );
    }

    var endOpts = base.end;
    if (base.end.taperEnabled) {
      final configured = base.end.customTaper ?? 18.0;
      final adapted = math.min(configured, math.max(0.8, maxEnd));
      endOpts = StrokeEndOptions.end(
        taperEnabled: adapted >= 1.0,
        customTaper: adapted,
        cap: base.end.cap,
      );
    }

    // Prevent perfect_freehand's internal EMA from rounding off preserved
    // Chinese 90° corners while keeping base.streamline intact for UI/storage.
    final effectiveStreamline = (hasCorners && base.isComplete)
        ? math.min(base.streamline, 0.28)
        : base.streamline;

    return base.copyWith(
      streamline: effectiveStreamline,
      start: startOpts,
      end: endOpts,
    );
  }

  /// Reinforces sharp Chinese stroke corners (`横折 / 竖提 / 撇折`) with a crisp
  /// vertex anchor so polygon generation pivots cleanly without diagonal cutting.
  static (List<PointVector> points, bool hasCorners) anchorSharpCorners(
    List<PointVector> points,
  ) {
    if (points.length < 5) return (points, false);
    final corners = _detectCorners(points, cosThreshold: 0.42);
    var anyInnerCorner = false;
    for (var i = 1; i < points.length - 1; i++) {
      if (corners[i]) {
        anyInnerCorner = true;
        break;
      }
    }
    if (!anyInnerCorner) return (points, false);

    final anchored = <PointVector>[];
    for (var i = 0; i < points.length; i++) {
      final pt = points[i];
      anchored.add(pt);
      if (i > 0 && i < points.length - 1 && corners[i]) {
        // Subtle corner pause anchor keeps 90° turns razor-crisp in getStroke().
        final boostedPressure = pt.pressure != null
            ? (pt.pressure! + 0.04).clamp(0.05, 1.0).toDouble()
            : null;
        anchored.add(PointVector(pt.x, pt.y, boostedPressure));
      }
    }
    return (anchored, true);
  }

  /// Polishes a completed freehand [stroke] in-place according to [level].
  ///
  /// Returns `true` if the stroke points were updated.
  static bool polishStroke(
    Stroke stroke,
    HandwritingBeautifyLevel level, {
    StylusPressureCurve pressureCurve = .balanced,
    CalligraphyNibProfile nibProfile = .roundPen,
    bool alreadyMappedRealtime = false,
  }) {
    if (level == .off) return false;
    if (stroke.toolId != .fountainPen &&
        stroke.toolId != .ballpointPen &&
        stroke.toolId != .pencil) {
      return false;
    }
    if (stroke.length < 4) return false;

    final polished = polishPoints(
      stroke.pointVectors,
      strokeSize: stroke.options.size,
      pressureEnabled: stroke.pressureEnabled,
      level: level,
      pressureCurve: pressureCurve,
      nibProfile: nibProfile,
      applyCurveMapping: !alreadyMappedRealtime,
    );
    stroke.replacePoints(polished);
    return true;
  }

  /// Runs the polish pipeline on a detached list of [points]:
  /// 1. Terminal lift-off / touchdown hook trimming.
  /// 2. Corner-preserving micro-jitter smoothing.
  /// 3. Optional non-linear glass pressure curve & directional nib modulation.
  /// 4. Zero-phase pressure stabilization + velocity-assisted exit flick taper.
  static List<PointVector> polishPoints(
    List<PointVector> points, {
    required double strokeSize,
    required bool pressureEnabled,
    required HandwritingBeautifyLevel level,
    StylusPressureCurve pressureCurve = .balanced,
    CalligraphyNibProfile nibProfile = .roundPen,
    bool applyCurveMapping = false,
  }) {
    if (level == .off || points.length < 4) {
      return List<PointVector>.from(points);
    }

    var working = trimTerminalHooks(points, strokeSize: strokeSize);
    working = smoothPreservingCorners(working, level: level);
    if (applyCurveMapping && (pressureEnabled || nibProfile == .chisel35)) {
      working = applyPressureAndNibProfile(
        working,
        pressureEnabled: pressureEnabled,
        pressureCurve: pressureCurve,
        nibProfile: nibProfile,
      );
    }
    if (pressureEnabled || nibProfile == .chisel35) {
      working = smoothPressure(working, level: level);
      working = applyVelocityExitTaper(
        working,
        strokeSize: strokeSize,
        nibProfile: nibProfile,
      );
    }
    return working;
  }

  /// Applies [pressureCurve] and [nibProfile] across a detached point sequence.
  static List<PointVector> applyPressureAndNibProfile(
    List<PointVector> points, {
    required bool pressureEnabled,
    required StylusPressureCurve pressureCurve,
    required CalligraphyNibProfile nibProfile,
  }) {
    if (points.isEmpty) return const [];
    final corners = _detectCorners(points, cosThreshold: 0.48);
    final out = <PointVector>[];
    for (var i = 0; i < points.length; i++) {
      final pt = points[i];
      final rawP = pressureEnabled ? (pt.pressure ?? 0.5) : 0.56;
      final curved = pressureEnabled ? pressureCurve.map(rawP) : rawP;
      final prevOffset = i > 0 ? Offset(points[i - 1].x, points[i - 1].y) : null;
      final modulated = modulateNibPressure(
        curved,
        from: prevOffset,
        to: Offset(pt.x, pt.y),
        nibProfile: nibProfile,
        isCorner: i > 0 && i < points.length - 1 && corners[i],
      );
      out.add(PointVector(pt.x, pt.y, modulated));
    }
    return out;
  }

  /// Tapers terminal pressure when the stylus exits with high velocity (flicked
  /// Chinese `撇 / 捺 / 悬针竖`), producing a natural sharp tip even if the last
  /// hardware stylus sample had non-zero pressure.
  static List<PointVector> applyVelocityExitTaper(
    List<PointVector> points, {
    required double strokeSize,
    CalligraphyNibProfile nibProfile = .roundPen,
  }) {
    if (points.length < 6) return points;
    if (points.any((p) => p.pressure == null)) return points;

    final totalLen = _polylineLength(points);
    if (totalLen < math.max(strokeSize * 3.2, 18.0)) return points;

    final n = points.length;
    final avgStep = totalLen / (n - 1);
    if (avgStep <= 0.5) return points;

    final tailStep = (_dist(points[n - 3], points[n - 2]) +
            _dist(points[n - 2], points[n - 1])) *
        0.5;
    final speedRatio = tailStep / avgStep;
    if (speedRatio < 1.18) return points;

    final flickIntensity = ((speedRatio - 1.18) / 0.95).clamp(0.15, 1.0);
    final minTailFloor = nibProfile == .gelBullet ? 0.12 : 0.06;
    final out = List<PointVector>.from(points);
    final weights = [
      1.0 - 0.22 * flickIntensity,
      1.0 - 0.48 * flickIntensity,
      1.0 - 0.74 * flickIntensity,
    ];
    for (var k = 0; k < 3; k++) {
      final idx = n - 3 + k;
      final pt = out[idx];
      final tapered = (pt.pressure! * weights[k])
          .clamp(minTailFloor, 1.0)
          .toDouble();
      out[idx] = PointVector(pt.x, pt.y, tapered);
    }
    return out;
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

    // Trim up to 5 lift-off artifact samples (handles 144Hz/240Hz tablet polling).
    for (var pass = 0; pass < 5 && out.length >= 4; pass++) {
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

    final cornerCosThreshold = level == .crisp ? 0.45 : 0.55;
    // Multi-pass smoothing tuned for 144Hz–240Hz tablet stylus density so
    // hand micro-tremor visibly straightens while pinned corners stay crisp.
    final passes = level == .crisp ? 4 : 2;
    final alpha = level == .crisp ? 0.54 : 0.42;

    final n = points.length;
    final isCorner = _detectCorners(points, cosThreshold: cornerCosThreshold);

    var current = List<PointVector>.from(points);
    for (var pass = 0; pass < passes; pass++) {
      final next = List<PointVector>.from(current);
      for (var i = 1; i < n - 1; i++) {
        if (isCorner[i]) continue;
        final nearCorner = isCorner[i - 1] || isCorner[i + 1];
        final weight = nearCorner ? alpha * 0.42 : alpha;
        final prev = current[i - 1];
        final curr = current[i];
        final after = current[i + 1];
        double targetX;
        double targetY;
        if (!nearCorner && i >= 2 && i <= n - 3) {
          // 5-point Savitzky-like weighted smoothing clears 240Hz tremor cleanly.
          final p2 = current[i - 2];
          final a2 = current[i + 2];
          targetX = (p2.x + 2.0 * prev.x + 2.0 * after.x + a2.x) / 6.0;
          targetY = (p2.y + 2.0 * prev.y + 2.0 * after.y + a2.y) / 6.0;
        } else {
          targetX = (prev.x + after.x) * 0.5;
          targetY = (prev.y + after.y) * 0.5;
        }
        next[i] = PointVector(
          curr.x + (targetX - curr.x) * weight,
          curr.y + (targetY - curr.y) * weight,
          curr.pressure,
        );
      }
      current = next;
    }

    return current;
  }

  static List<bool> _detectCorners(
    List<PointVector> points, {
    required double cosThreshold,
  }) {
    final n = points.length;
    final isCorner = List<bool>.filled(n, false);
    if (n == 0) return isCorner;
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
      if (cosTheta < cosThreshold) {
        isCorner[i] = true;
      }
    }
    return isCorner;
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
    // Suppress both touchdown and lift-off ink blobs on glass screens.
    if (pressures[0] > pressures[1] * 1.18) {
      pressures[0] = (pressures[1] * 0.82).clamp(0.08, 0.85).toDouble();
    }
    if (pressures[n - 1] > pressures[n - 2] * 1.15) {
      pressures[n - 1] = (pressures[n - 2] * 0.78).clamp(0.06, 0.85).toDouble();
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
