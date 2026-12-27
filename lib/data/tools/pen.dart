import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:one_dollar_unistroke_recognizer/one_dollar_unistroke_recognizer.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/_tool.dart';
import 'package:saber/data/tools/handwriting_beautifier.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/hold_to_shape.dart';
import 'package:saber/data/tools/pencil.dart';
import 'package:saber/data/tools/shape_pen.dart';
import 'package:saber/data/tools/stylus_calibration.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:sbn/tool_id.dart';

class Pen extends Tool {
  @protected
  @visibleForTesting
  new({
    required this.name,
    required this.sizeMin,
    required this.sizeMax,
    required this.sizeStep,
    required this.icon,
    required this.options,
    required this.pressureEnabled,
    required this.color,
    required this.toolId,
  });

  new fountainPen()
    : name = t.editor.pens.fountainPen,
      sizeMin = 1,
      sizeMax = 25,
      sizeStep = 1,
      icon = fountainPenIcon,
      options = stows.lastFountainPenOptions.value,
      pressureEnabled = true,
      color = Color(stows.lastFountainPenColor.value),
      toolId = .fountainPen;

  new ballpointPen()
    : name = t.editor.pens.ballpointPen,
      sizeMin = 1,
      sizeMax = 25,
      sizeStep = 1,
      icon = ballpointPenIcon,
      options = stows.lastBallpointPenOptions.value,
      pressureEnabled = false,
      color = Color(stows.lastBallpointPenColor.value),
      toolId = .ballpointPen;

  final String name;
  final double sizeMin, sizeMax, sizeStep;
  late final int sizeStepsBetweenMinAndMax = ((sizeMax - sizeMin) / sizeStep)
      .round();
  final Object icon;

  @override
  final ToolId toolId;

  static const fountainPenIcon = FontAwesomeIcons.penFancy;
  static const ballpointPenIcon = FontAwesomeIcons.pen;

  static Stroke? currentStroke;
  static RecognizedUnistroke? holdDetectedShape;
  static DetectedArrow? holdDetectedArrow;
  static VoidCallback? onHoldShapeChanged;
  static var lastStrokeWasSnappedShape = false;
  static var lastStrokeWasRealtimeMapped = false;
  static final _holdToShapeTracker = HoldToShapeTracker();
  static final _realtimeStabilizer = RealtimeStrokeStabilizer();
  static StylusCalibration? _calibration;
  static RecognizedUnistroke? _mirroredPreviewShape;

  Color color;
  bool pressureEnabled;
  StrokeOptions options;

  bool get _supportsHoldToShape =>
      stows.holdToShape.value && this is! ShapePen && this is! Pencil;

  bool get _supportsRealtimeStabilizer =>
      stows.handwritingBeautifyLevel.value != .off &&
      this is! ShapePen &&
      this is! Highlighter &&
      this is! Pencil;

  static void _syncHoldDetectedShape(
    RecognizedUnistroke? next, [
    DetectedArrow? arrow,
  ]) {
    final previous = _mirroredPreviewShape;
    holdDetectedShape = next;
    holdDetectedArrow = arrow;
    if (next != null) {
      ShapePen.detectedShape = next;
      _mirroredPreviewShape = next;
    } else {
      if (previous != null && identical(ShapePen.detectedShape, previous)) {
        ShapePen.detectedShape = null;
      }
      _mirroredPreviewShape = null;
    }
  }

  static void cancelHoldToShape() {
    _holdToShapeTracker.cancel();
    _syncHoldDetectedShape(null);
  }

  static var _currentPen = Pen.fountainPen();
  static Pen get currentPen => _currentPen;
  static set currentPen(Pen currentPen) {
    assert(
      currentPen is! Highlighter,
      'Use Highlighter.currentHighlighter instead',
    );
    assert(currentPen is! Pencil, 'Use Pencil.currentPencil instead');
    _currentPen = currentPen;
  }

  /// Replay a sample through the pen's input filter without changing the
  /// editor's active stroke, hold timer or undo stack.
  List<PointVector> previewSamples(List<PointVector> source) {
    final filter = RealtimeStrokeStabilizer()
      ..reset(enabled: _supportsRealtimeStabilizer);
    final level = stows.handwritingBeautifyLevel.value;
    final curve = stows.stylusPressureCurve.value;
    final nib = stows.calligraphyNibProfile.value;
    final calibration = toolId == .fountainPen
        ? StylusCalibration.parse(stows.stylusCalibration.value) : null;
    final samples = <PointVector>[];
    for (final pt in source) {
      final raw = pressureEnabled ? pt.pressure : null;
      final (pos, pressure) = filter.filterSample(
        Offset(pt.x, pt.y),
        raw == null ? null : calibration?.apply(raw) ?? raw,
        level: level,
        pressureCurve: curve,
        nibProfile: nib,
        pressureEnabled: pressureEnabled,
      );
      samples.add(PointVector(pos.dx, pos.dy, pressure));
    }
    return HandwritingBeautifier.polishPoints(
      samples,
      strokeSize: options.size,
      pressureEnabled: pressureEnabled || nib == .chisel35,
      level: level,
      pressureCurve: curve,
      nibProfile: nib,
      applyCurveMapping: !filter.isActive,
    );
  }

  void onDragStart(
    Offset position,
    EditorPage page,
    int pageIndex,
    double? pressure,
  ) {
    final useChiselOnNonPressure =
        !pressureEnabled &&
        this is! ShapePen &&
        this is! Highlighter &&
        this is! Pencil &&
        stows.calligraphyNibProfile.value == .chisel35;
    currentStroke = Stroke(
      color: color,
      pressureEnabled: pressureEnabled || useChiselOnNonPressure,
      options: options.copyWith(
        isComplete: false,
        thinning: useChiselOnNonPressure
            ? (options.thinning < 0.55 ? 0.58 : options.thinning)
            : options.thinning,
      ),
      pageIndex: pageIndex,
      page: page,
      toolId: toolId,
    );
    _calibration = toolId == .fountainPen
        ? StylusCalibration.parse(stows.stylusCalibration.value)
        : null;
    _realtimeStabilizer.reset(enabled: _supportsRealtimeStabilizer);
    if (this is! ShapePen) {
      _syncHoldDetectedShape(null);
      _holdToShapeTracker.start(
        position,
        enabled: _supportsHoldToShape,
        onStateChanged: () {
          _syncHoldDetectedShape(
            _holdToShapeTracker.snappedShape,
            _holdToShapeTracker.snappedArrow,
          );
          onHoldShapeChanged?.call();
        },
      );
    }
    onDragUpdate(position, pressure);
  }

  void onDragUpdate(Offset position, double? pressure) {
    final (filteredPos, filteredPressure) = _realtimeStabilizer.filterSample(
      position,
      pressure == null ? null : _calibration?.apply(pressure) ?? pressure,
      level: stows.handwritingBeautifyLevel.value,
      pressureCurve: stows.stylusPressureCurve.value,
      nibProfile: stows.calligraphyNibProfile.value,
      pressureEnabled: pressureEnabled,
    );
    currentStroke?.addPoint(filteredPos, filteredPressure);
    if (_supportsHoldToShape) {
      _holdToShapeTracker.update(position, currentStroke);
    }
  }

  Stroke? onDragEnd() {
    final (snappedShape, snappedArrow) = this is! ShapePen
        ? _holdToShapeTracker.finishWithArrow()
        : (null, null);
    if (this is! ShapePen) {
      _syncHoldDetectedShape(null);
    }

    final stroke = currentStroke;
    currentStroke = null;
    lastStrokeWasSnappedShape = snappedShape != null;
    lastStrokeWasRealtimeMapped = _realtimeStabilizer.isActive;
    _realtimeStabilizer.reset(enabled: false);
    if (stroke == null) return null;

    final completedStroke = stroke
      ..options.isComplete = true
      ..markPolygonNeedsUpdating();

    if (snappedShape != null) {
      return convertDetectedShapeToStroke(
        completedStroke,
        snappedShape,
        detectedArrow: snappedArrow,
      );
    }
    return completedStroke;
  }

  /// The default stroke options.
  ///
  /// Note that these are different to the default options in [StrokeOptions]
  /// e.g. [StrokeOptions.defaultSize] for historical reasons
  /// (i.e. [StrokeOptions.toJson] does not include default values.)
  static final defaultOptions = StrokeOptions(size: 5);

  static StrokeOptions get fountainPenOptions => defaultOptions.copyWith(
    smoothing: 0.55,
    streamline: 0.55,
    thinning: 0.58,
    start: StrokeEndOptions.start(taperEnabled: true, customTaper: 10),
    end: StrokeEndOptions.end(taperEnabled: true, customTaper: 18),
  );
  static StrokeOptions get ballpointPenOptions => defaultOptions.copyWith();
  static StrokeOptions get shapePenOptions =>
      defaultOptions.copyWith(smoothing: 0, streamline: 0);
  static StrokeOptions get highlighterOptions =>
      defaultOptions.copyWith(size: 50);
  static StrokeOptions get pencilOptions => defaultOptions.copyWith(
    streamline: 0.1,
    start: StrokeEndOptions.start(taperEnabled: true, customTaper: 1),
    end: StrokeEndOptions.end(taperEnabled: true, customTaper: 1),
  );
}
