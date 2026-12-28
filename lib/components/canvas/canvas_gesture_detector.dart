import 'dart:async';
import 'dart:collection';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:keybinder/keybinder.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/hud/canvas_hud.dart';
import 'package:saber/components/canvas/interactive_canvas.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/extensions/change_notifier_extensions.dart';
import 'package:saber/data/extensions/matrix4_extensions.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:vector_math/vector_math_64.dart';

class CanvasGestureDetector extends StatefulWidget {
  new({
    super.key,
    required this.filePath,
    this.penOnly = false,
    this.seamless = false,
    this.penPriority = false,
    this.onPalmRejected,
    this.onInverted,
    this.showHud,
    this.onPressInk,
    this.onWheelMove,
    this.onWheelEnd,
    this.onPenPosition,
    this.eraserRadius,
    this.onDoubleTouch,
    required this.isDrawGesture,
    this.onInteractionEnd,
    required this.onDrawStart,
    required this.onDrawUpdate,
    required this.onDrawEnd,
    required this.updatePointerData,
    required this.onContactCountChanged,
    required this.onHovering,
    required this.onHoveringEnd,
    required this.onStylusButtonChanged,
    required this.undo,
    required this.redo,
    required this.pages,
    required this.initialPageIndex,
    required this.pageBuilder,
    required this.placeholderPageBuilder,
    required this.isTextEditing,
    TransformationController? transformationController,
  }) : _transformationController =
           transformationController ?? TransformationController();

  final String filePath;
  final bool penOnly;
  final double? Function()? eraserRadius;
  final bool seamless;

  // Shared by layout, culling, navigation, desk restoration and region zoom.
  // Coordinates in the saved document remain in original paper units.
  static double fittedWidth(double screenWidth, bool seamless) =>
      seamless ? screenWidth : screenWidth * (screenWidth >= 600 ? 0.94 : 0.97);

  static double gap(bool seamless) => seamless ? 0 : Editor.gapBetweenPages;
  final bool penPriority;
  final VoidCallback? onPalmRejected;
  final ValueChanged<bool>? onInverted;
  final bool? showHud;
  final bool Function(Offset)? onPressInk;
  final ValueChanged<Offset>? onWheelMove;
  final ValueChanged<bool>? onWheelEnd;
  final ValueChanged<Offset?>? onPenPosition;
  final ValueChanged<Offset>? onDoubleTouch;

  final bool Function(ScaleStartDetails scaleDetails) isDrawGesture;
  final ValueChanged<ScaleEndDetails>? onInteractionEnd;
  final ValueChanged<ScaleStartDetails> onDrawStart;
  final ValueChanged<ScaleUpdateDetails> onDrawUpdate;
  final ValueChanged<ScaleEndDetails> onDrawEnd;

  /// Called when the pressure of the stylus changes.
  /// The [pressure] value is normalized into a range of 0 to 1.
  final void Function(PointerDeviceKind kind, double? pressure)
  updatePointerData;
  final ValueChanged<int> onContactCountChanged;
  final VoidCallback onHovering;
  final VoidCallback onHoveringEnd;
  final ValueChanged<bool> onStylusButtonChanged;

  final VoidCallback undo;
  final VoidCallback redo;

  final List<EditorPage> pages;
  final int? initialPageIndex;
  final Widget Function(BuildContext context, int pageIndex) pageBuilder;
  final Widget Function(BuildContext context, int pageIndex)
  placeholderPageBuilder;

  final bool Function() isTextEditing;

  late final TransformationController _transformationController;

  @override
  State<CanvasGestureDetector> createState() => CanvasGestureDetectorState();

  static const kMinScale = 0.3;
  static const kMaxScale = 10.0;

  static double getTopOfPage({
    required int pageIndex,
    required List<EditorPage> pages,
    required double screenWidth,
    bool seamless = false,
  }) {
    if (pageIndex <= 0) return 0;

    double top = 0;

    for (int i = 0; i < pageIndex && i < pages.length; i++) {
      final pageSize = pages[i].size;

      final pageWidthFitted = fittedWidth(screenWidth, seamless);

      top += gap(seamless);
      top += pageSize.height * (pageWidthFitted / pageSize.width);
    }

    return top;
  }

  static void scrollToPage({
    required int pageIndex,
    required List<EditorPage> pages,
    required double screenWidth,
    bool seamless = false,
    required TransformationController transformationController,
  }) {
    final topOfPage = -CanvasGestureDetector.getTopOfPage(
      pageIndex: pageIndex,
      pages: pages,
      screenWidth: screenWidth,
      seamless: seamless,
    );
    transformationController.value = Matrix4.translationValues(
      0,
      // The canvas already supplies two leading page gaps.
      topOfPage,
      0,
    );
  }

  static int getPageIndex({
    required double scrollY,
    required List<EditorPage> pages,
    required double screenWidth,
    bool seamless = false,
  }) {
    if (scrollY <= 0) return 0;

    double top = 0;

    for (int i = 0; i < pages.length; i++) {
      final pageSize = pages[i].size;

      final pageWidthFitted = fittedWidth(screenWidth, seamless);

      top += gap(seamless);
      top += pageSize.height * (pageWidthFitted / pageSize.width);

      if (top > scrollY) return i;
    }

    return pages.length - 1;
  }
}

class CanvasGestureDetectorState extends State<CanvasGestureDetector> {
  final Set<int> _activeContacts = {};
  final _eraserTip = ValueNotifier<Rect?>(null);
  final _hoverTip = ValueNotifier<Offset?>(null);
  Timer? _longPress;
  Timer? _hideTip;
  Offset? _penDown;
  int? _penPointer;
  PointerUpEvent? _previousTap;
  var _drawingWithPen = false;
  final _touchDownPositions = <int, Offset>{};
  DateTime? _touchGestureStartedAt;
  var _maxTouchPointersInGesture = 0;
  var _touchGestureCancelled = false;
  late var containerBounds = const BoxConstraints();

  /// If zooming is locked, this is the zoom level.
  /// Otherwise, this is null.
  late double? zoomLockedValue = stows.lastZoomLock.value
      ? widget._transformationController.value.approxScale
      : null;

  /// Whether single-finger panning is locked.
  /// Two-finger panning is always enabled.
  late bool singleFingerPanLock = stows.lastSingleFingerPanLock.value;

  /// Whether panning is locked to being horizontal or vertical.
  /// Otherwise, panning can be done in any (i.e. diagonal) direction.
  late bool axisAlignedPanLock = stows.lastAxisAlignedPanLock.value;

  void zoomIn() => widget._transformationController.value =
      setZoom(
        scaleDelta: 0.1,
        transformation: widget._transformationController.value,
        containerBounds: containerBounds,
      ) ??
      widget._transformationController.value;
  void zoomOut() => widget._transformationController.value =
      setZoom(
        scaleDelta: -0.1,
        transformation: widget._transformationController.value,
        containerBounds: containerBounds,
      ) ??
      widget._transformationController.value;
  @visibleForTesting
  static Matrix4? setZoom({
    required double scaleDelta,
    required Matrix4 transformation,
    required BoxConstraints containerBounds,
  }) {
    final oldScale = transformation.approxScale;
    final newScale = oldScale + scaleDelta;

    if (newScale < CanvasGestureDetector.kMinScale) return null;
    if (newScale > CanvasGestureDetector.kMaxScale) return null;

    final center = Vector3(
      containerBounds.maxWidth / 2,
      containerBounds.maxHeight / 2,
      0,
    );
    final translation =
        (transformation.getTranslation() - center) * (newScale / oldScale) +
        center;

    return Matrix4.translation(translation)
      ..scaleByDouble(newScale, newScale, newScale, 1);
  }

  final Map<AxisDirection, Timer> _arrowKeyPanTimers = {};
  void arrowKeyPan(AxisDirection direction, bool pressed) {
    _arrowKeyPanTimers.remove(direction)?.cancel();
    if (!pressed) return;

    // arrow keys are used to navigate around text
    if (widget.isTextEditing()) return;

    _arrowKeyPanNow(direction);

    // Wait for 200ms, then pan every 100ms
    const ms100 = Duration(milliseconds: 100);
    const ms200 = Duration(milliseconds: 200);
    _arrowKeyPanTimers[direction] = Timer(ms200, () {
      _arrowKeyPanTimers[direction] = Timer.periodic(ms100, (_) {
        _arrowKeyPanNow(direction);
      });
    });
  }

  void _arrowKeyPanNow(AxisDirection direction) {
    final transformation = widget._transformationController.value;
    const panAmount = 50.0;

    transformation.leftTranslateByDouble(
      switch (direction) {
        .left => panAmount,
        .right => -panAmount,
        .up => 0.0,
        .down => 0.0,
      },
      switch (direction) {
        .left => 0.0,
        .right => 0.0,
        .up => panAmount,
        .down => -panAmount,
      },
      0,
      1,
    );
    widget._transformationController.notifyListenersPlease();
  }

  var _setupKeybindings = false;
  late Keybinding _ctrlPlus, _ctrlEquals, _ctrlMinus;
  late Keybinding _leftKey, _rightKey, _upKey, _downKey;
  void _assignKeybindings() {
    _ctrlPlus = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.add),
    ], inclusive: true);
    _ctrlEquals = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.equal),
    ], inclusive: true);
    _ctrlMinus = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.minus),
    ], inclusive: true);
    Keybinder.bind(_ctrlPlus, zoomIn);
    Keybinder.bind(_ctrlEquals, zoomIn);
    Keybinder.bind(_ctrlMinus, zoomOut);

    _leftKey = Keybinding([
      KeyCode.from(LogicalKeyboardKey.arrowLeft),
    ], inclusive: true);
    _rightKey = Keybinding([
      KeyCode.from(LogicalKeyboardKey.arrowRight),
    ], inclusive: true);
    _upKey = Keybinding([
      KeyCode.from(LogicalKeyboardKey.arrowUp),
    ], inclusive: true);
    _downKey = Keybinding([
      KeyCode.from(LogicalKeyboardKey.arrowDown),
    ], inclusive: true);
    Keybinder.bind(_leftKey, (bool pressed) => arrowKeyPan(.left, pressed));
    Keybinder.bind(_rightKey, (bool pressed) => arrowKeyPan(.right, pressed));
    Keybinder.bind(_upKey, (bool pressed) => arrowKeyPan(.up, pressed));
    Keybinder.bind(_downKey, (bool pressed) => arrowKeyPan(.down, pressed));

    _setupKeybindings = true;
  }

  void _removeKeybindings() {
    if (!_setupKeybindings) return;
    _setupKeybindings = false;

    Keybinder.remove(_ctrlPlus);
    Keybinder.remove(_ctrlEquals);
    Keybinder.remove(_ctrlMinus);

    Keybinder.remove(_leftKey);
    Keybinder.remove(_rightKey);
    Keybinder.remove(_upKey);
    Keybinder.remove(_downKey);
    _arrowKeyPanTimers.forEach((_, timer) => timer.cancel());
  }

  @override
  void initState() {
    super.initState();
    widget._transformationController.addListener(onTransformChanged);
    _assignKeybindings();
  }

  /// When the widget is created, we still have an empty coreInfo.
  /// Wait for note to be loaded before setting the initial transform.
  @override
  void didUpdateWidget(CanvasGestureDetector oldWidget) {
    if (oldWidget.initialPageIndex != widget.initialPageIndex ||
        oldWidget.filePath != widget.filePath) {
      setInitialTransform();
    }
    super.didUpdateWidget(oldWidget);
  }

  /// Sets the initial transform so that we're scrolled to the correct page.
  /// Has no effect if note hasn't yet loaded or if the user has already scrolled.
  void setInitialTransform() {
    // wait for note to be loaded
    if (widget.filePath.isEmpty || !containerBounds.hasBoundedWidth) return;

    // don't override user's scroll
    if (!widget._transformationController.value.isIdentity()) return;

    final cached = widget.seamless ? null : CanvasTransformCache.get(widget.filePath);
    final width = containerBounds.maxWidth;
    final transformCacheItem = cached == null || cached.width == null || cached.width == width
        ? cached
        : null;

    if (transformCacheItem != null) {
      // if we're opening the same note, restore the last transform
      widget._transformationController.value = transformCacheItem.transform;
      if (zoomLockedValue != null) {
        zoomLockedValue = transformCacheItem.transform.approxScale;
      }
    } else if (widget.initialPageIndex != null) {
      // if we're opening a different note, scroll to the last recorded page
      CanvasGestureDetector.scrollToPage(
        pageIndex: widget.initialPageIndex!,
        pages: widget.pages,
        screenWidth: width,
        seamless: widget.seamless,
        transformationController: widget._transformationController,
      );
    }
  }

  // Preserve the same point on the same page when a split panel opens or
  // changes width. Never reuse an absolute scroll offset at a different scale.
  late bool _priorMode = widget.seamless;
  void _resizeViewport(BoxConstraints next) {
    final wasSeamless = _priorMode;
    _priorMode = widget.seamless;
    final before = containerBounds.maxWidth;
    final after = next.maxWidth;
    containerBounds = next;
    // The first layout knows the actual writing area, even in split view.
    if (!before.isFinite || before <= 0) {
      if (after > 0) setInitialTransform();
      return;
    }
    if (after <= 0 || (before == after && wasSeamless == widget.seamless) ||
        widget.pages.isEmpty) return;
    final controller = widget._transformationController;
    final original = controller.value;
    final scale = original.approxScale;
    final translation = original.getTranslation();
    final y = -translation.y / scale;
    final page = CanvasGestureDetector.getPageIndex(
      scrollY: y + CanvasGestureDetector.gap(wasSeamless),
      seamless: wasSeamless,
      pages: widget.pages,
      screenWidth: before,
    );
    double top(double width, bool edge) => CanvasGestureDetector.getTopOfPage(
      pageIndex: page, pages: widget.pages, screenWidth: width, seamless: edge,
    );
    final ratio = CanvasGestureDetector.fittedWidth(after, widget.seamless) /
        CanvasGestureDetector.fittedWidth(before, wasSeamless);
    final nextY = top(after, widget.seamless) + (y - top(before, wasSeamless)) * ratio;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(controller.value, original) ||
          containerBounds.maxWidth != after) return;
      controller.value = original.clone()
        ..setTranslationRaw(translation.x * after / before, -nextY * scale, translation.z);
    });
  }

  Timer? _snapZoomTimer;
  double? _calibratedScale;

  void setCalibratedTransform(Matrix4 transform) {
    _calibratedScale = transform.approxScale;
    widget._transformationController.value = transform;
    syncLockedZoom();
  }

  /// Corrects the transform if it's out of bounds.
  /// If the scale is less than 1, centers the pages horizontally.
  /// Otherwise, prevents the user from scrolling past the edges.
  void onTransformChanged() {
    final scale = widget._transformationController.value.approxScale;
    final translation = widget._transformationController.value.getTranslation();

    double adjustmentX = 0;
    double adjustmentY = 0;

    // snap to 1.0x zoom
    _snapZoomTimer?.cancel();
    final diffFrom1 = (scale - 1).abs();
    // allow 0.001 leeway for floating point error
    if (scale != _calibratedScale) _calibratedScale = null;
    if (_calibratedScale == null && diffFrom1 < 0.05 && diffFrom1 > 0.001)
      _snapZoomTimer = Timer(const Duration(milliseconds: 200), resetZoom);

    if (scale < 1) {
      // horizontally center pages if zoomed out
      final center = containerBounds.maxWidth * (1 - scale) / 2;
      adjustmentX = center - translation.x;
    } else {
      // if zoomed in, don't allow scrolling past the edges
      late final minX = containerBounds.maxWidth * (1 - scale);
      if (translation.x > 0) {
        adjustmentX = -translation.x;
      } else if (translation.x < minX) {
        adjustmentX = minX - translation.x;
      }

      if (translation.y > 0) {
        adjustmentY = -translation.y;
      }
    }

    if (adjustmentX.abs() > 0.1 || adjustmentY.abs() > 0.1) {
      widget._transformationController.value.leftTranslateByDouble(
        adjustmentX,
        adjustmentY,
        0,
        1,
      );
    }
  }

  // A restored viewport can use a different scale than the initial view.
  void syncLockedZoom() {
    final scale = widget._transformationController.value.approxScale;
    if (zoomLockedValue == null || zoomLockedValue == scale) return;
    setState(() => zoomLockedValue = scale);
  }

  /// Resets the zoom level to 1.0x
  void resetZoom() {
    final transformation = widget._transformationController.value;
    final scale = transformation.approxScale;
    if (scale == 1) return;

    widget._transformationController.value =
        setZoom(
          scaleDelta: 1 - scale,
          transformation: transformation,
          containerBounds: containerBounds,
        ) ??
        transformation;
  }

  // A stroke from the enlarged strip follows the same pressure, selection,
  // page lookup, eraser and history path as one written directly on paper.
  void writeEnlarged(PointerEvent event, Offset target) {
    if (!widget.penOnly || (event.kind != .stylus && event.kind != .invertedStylus)) return;
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _listenerPointerUpEvent(event);
    } else {
      _listenerPointerEvent(event, target);
    }
  }

  bool _largeContact(PointerEvent e) => stows.palmGuard.value &&
      e.kind == .touch &&
      (e.radiusMajor >= 24 || (e.size >= 0.48 && e.size < 1));

  void _listenerPointerEvent(PointerEvent event, [Offset? target]) {
    if (event.kind == .touch && _penPointer != null) {
      _touchGestureCancelled = true;
      return;
    }
    if (event is PointerDownEvent && _activeContacts.add(event.pointer)) {
      widget.onContactCountChanged(_activeContacts.length);
    }
    if (event.kind == PointerDeviceKind.touch) {
      if (event is PointerDownEvent) {
        if (_touchDownPositions.isEmpty) {
          _touchGestureStartedAt = DateTime.now();
          _maxTouchPointersInGesture = 0;
          _touchGestureCancelled = false;
        }
        _touchDownPositions[event.pointer] = event.position;
        if (_touchDownPositions.length > _maxTouchPointersInGesture) {
          _maxTouchPointersInGesture = _touchDownPositions.length;
        }
        if (_maxTouchPointersInGesture > 3 || _largeContact(event)) {
          _touchGestureCancelled = true;
        }
      } else if (event is PointerMoveEvent) {
        final start = _touchDownPositions[event.pointer];
        if (start != null && (event.position - start).distanceSquared > 22 * 22) {
          _touchGestureCancelled = true;
        }
      }
    } else if (event is PointerDownEvent) {
      _touchGestureCancelled = true;
    }
    final isStylus =
        event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus;
    if (isStylus && event is PointerDownEvent) {
      if (stows.autoDisableFingerDrawingWhenStylusDetected.value &&
          !stows.hideFingerDrawingToggle.value && stows.editorFingerDrawing.value) {
        stows.editorFingerDrawing.value = false;
      }
      _hoverTip.value = null;
      if (event.kind == .invertedStylus && widget.onInverted != null) {
        widget.onInverted!(true);
      } else {
        _detectStylusButton(event);
      }
    }

    final double? pressure;
    if (isStylus) {
      if (event.pressure.isFinite && event.pressureMin.isFinite &&
          event.pressureMax.isFinite && event.pressureMin < event.pressureMax) {
        final normalized = _inverseLerp(
          event.pressure.clamp(event.pressureMin, event.pressureMax),
          min: event.pressureMin,
          max: event.pressureMax,
        );
        // Small optional tilt compensation preserves light and heavy endpoints.
        final tilt = stows.tiltInk.value && event.tilt.isFinite ?
            event.tilt.abs().clamp(0.0, pi / 2) : 0.0;
        pressure = normalized + 0.38 * sin(tilt) * normalized * (1 - normalized);
      } else {
        // Detected as stylus, but no pressure values
        pressure = null;
      }
    } else {
      pressure = null;
    }
    if (widget.penOnly || (widget.penPriority && isStylus)) {
      if (!isStylus) return;
      final at = target ?? event.position;
      if (event is PointerDownEvent && _penPointer == null) {
        _penPointer = event.pointer;
        widget.updatePointerData(event.kind, pressure);
        final details = ScaleStartDetails(
          focalPoint: at, localFocalPoint: event.localPosition,
          pointerCount: 1, sourceTimeStamp: event.timeStamp, kind: event.kind,
        );
        _drawingWithPen = widget.isDrawGesture(details);
        if (_drawingWithPen) {
          widget.onDrawStart(details);
          if (target == null && widget.onPressInk != null &&
              (stows.quickWheel.value || stows.pressInk.value)) {
            _penDown = at;
            _longPress?.cancel();
            _longPress = Timer(const Duration(milliseconds: 530), () {
              if (!mounted || !_drawingWithPen || _penPointer != event.pointer) return;
              if (widget.onPressInk?.call(at) ?? false) {
                _drawingWithPen = false;
                _eraserTip.value = null;
                widget.onPenPosition?.call(null);
                unawaited(HapticFeedback.selectionClick());
              }
            });
          }
        }
      } else if (event is PointerMoveEvent && _penPointer == event.pointer &&
          _drawingWithPen) {
        if (_penDown != null && (at - _penDown!).distance > 5) _longPress?.cancel();
        widget.updatePointerData(event.kind, pressure);
        widget.onDrawUpdate(ScaleUpdateDetails(
          focalPoint: at, localFocalPoint: event.localPosition,
          focalPointDelta: event.delta, pointerCount: 1, sourceTimeStamp: event.timeStamp,
        ));
      }
      if (!_drawingWithPen && _penPointer == event.pointer && event is PointerMoveEvent) {
        widget.onWheelMove?.call(at);
      }
      if (_drawingWithPen && _penPointer == event.pointer) {
        if (target == null) {
          final radius = widget.eraserRadius?.call();
          _eraserTip.value = radius != null && radius.isFinite && radius > 0
              ? Rect.fromCircle(center: event.localPosition, radius: radius)
              : null;
        }
        widget.onPenPosition?.call(at);
      }
      return;
    }
    widget.updatePointerData(event.kind, pressure);
  }

  var stylusButtonWasPressed = false;

  void _listenerPointerHoverEvent(PointerEvent event) {
    if (event.kind != .stylus && event.kind != .invertedStylus) return;

    // Apparently flutter synthesizes a hover event on pointer down,
    // so these are used to detect when hovering ends
    _hideTip?.cancel();
    if (!event.synthesized && stows.hoverTip.value) {
      _hideTip = Timer(const Duration(milliseconds: 145), () => _hoverTip.value = null);
    }
    _hoverTip.value = event.synthesized || !stows.hoverTip.value || _penPointer != null ? null : event.localPosition;
    if (event.synthesized) {
      widget.onHoveringEnd();
    } else {
      widget.onHovering();
    }

    if (!event.synthesized && event.kind != .invertedStylus) {
      _detectStylusButton(event);
    }
  }

  void _detectStylusButton(PointerEvent event) {
    final pressed =
        (event.buttons & (kSecondaryButton | kPrimaryStylusButton)) != 0 || event.kind == .invertedStylus;
    if (stylusButtonWasPressed != pressed) {
      stylusButtonWasPressed = pressed;
      widget.onStylusButtonChanged(pressed);
    }
  }

  void _listenerPointerUpEvent(PointerEvent event) {
    if (_penPointer == event.pointer) {
      _longPress?.cancel();
      if (!_drawingWithPen) widget.onWheelEnd?.call(event is PointerCancelEvent);
      _penDown = null;
      _penPointer = null;
      _eraserTip.value = null;
      if (_drawingWithPen) {
        _drawingWithPen = false;
        widget.onPenPosition?.call(null);
        widget.onDrawEnd(ScaleEndDetails());
      }
    }
    if (_activeContacts.remove(event.pointer)) {
      widget.onContactCountChanged(_activeContacts.length);
    }
    if (event is PointerCancelEvent) {
      _touchGestureCancelled = true;
    }
    if (event.kind == PointerDeviceKind.touch) {
      _touchDownPositions.remove(event.pointer);
      if (_touchDownPositions.isEmpty && _activeContacts.isEmpty) {
        final startedAt = _touchGestureStartedAt;
        final elapsed = startedAt == null
            ? const Duration(seconds: 10)
            : DateTime.now().difference(startedAt);
        if (!_touchGestureCancelled &&
            elapsed <= const Duration(milliseconds: 350)) {
          if (_maxTouchPointersInGesture == 1 && event is PointerUpEvent &&
              (widget.penOnly || !stows.editorFingerDrawing.value)) {
            final earlier = _previousTap;
            if (earlier != null &&
                event.timeStamp - earlier.timeStamp < const Duration(milliseconds: 340) &&
                (event.position - earlier.position).distance < 30) {
              _previousTap = null;
              widget.onDoubleTouch?.call(event.position);
            } else {
              _previousTap = event;
            }
          } else if (_maxTouchPointersInGesture == 2 && stows.reviewGestures.value) {
            widget.undo();
          } else if (_maxTouchPointersInGesture == 3 && stows.redoGesture.value) {
            widget.redo();
          }
        }
        _touchGestureStartedAt = null;
        _maxTouchPointersInGesture = 0;
        _touchGestureCancelled = false;
      }
    }
    if ((widget.penOnly || _penPointer != null) && event.kind == .touch) return;
    widget.updatePointerData(event.kind, null);
    if (event.kind == .invertedStylus) widget.onInverted?.call(false);
    // Lifting the tip is not a second side-button click. Require an observed
    // release (hover or the next tip down with no button) before rearming.
    if (stylusButtonWasPressed && !stows.sideDouble.value) {
      stylusButtonWasPressed = false;
      widget.onStylusButtonChanged(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);

    return Stack(
      children: [
        Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _listenerPointerEvent,
          onPointerMove: _listenerPointerEvent,
          onPointerUp: _listenerPointerUpEvent,
          onPointerCancel: _listenerPointerUpEvent,
          onPointerHover: _listenerPointerHoverEvent,
          child: GestureDetector(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints containerBounds) {
                _resizeViewport(containerBounds);

                return InteractiveCanvasViewer.builder(
                  penOnly: widget.penOnly,
                  penPriority: widget.penPriority,
                  onPalmRejected: widget.onPalmRejected,
                  penInContact: () => _penPointer != null,
                  minScale: zoomLockedValue ?? CanvasGestureDetector.kMinScale,
                  maxScale: zoomLockedValue ?? CanvasGestureDetector.kMaxScale,
                  lockSinglePan: singleFingerPanLock,
                  palmFilter: _largeContact,
                  panAxis: axisAlignedPanLock ? .aligned : .free,

                  // Smoother scrolling fling gesture than the default
                  interactionEndFrictionCoefficient: 0.0035,

                  // we need a non-zero boundary margin so we can zoom out
                  // past the size of the page (for minScale < 1)
                  boundaryMargin: .symmetric(
                    vertical: 0,
                    horizontal: screenSize.width * 2,
                  ),

                  transformationController: widget._transformationController,

                  isDrawGesture: widget.isDrawGesture,
                  onInteractionEnd: widget.onInteractionEnd,
                  onDrawStart: widget.onDrawStart,
                  onDrawUpdate: widget.onDrawUpdate,
                  onDrawEnd: widget.onDrawEnd,

                  builder: (BuildContext context, Quad viewport) {
                    return _PagesBuilder(
                      pages: widget.pages,
                      pageBuilder: widget.pageBuilder,
                      placeholderPageBuilder: widget.placeholderPageBuilder,
                      boundingBox: _axisAlignedBoundingBox(viewport),
                      containerWidth: containerBounds.maxWidth,
                      containerHeight: containerBounds.maxHeight,
                      seamless: widget.seamless,
                    );
                  },
                );
              },
            ),
          ),
        ),
        if (widget.eraserRadius != null)
          Positioned.fill(
            child: IgnorePointer(
              child: ValueListenableBuilder<Rect?>(
                valueListenable: _eraserTip,
                builder: (context, rect, _) {
                  if (rect == null) return const SizedBox.shrink();
                  return Stack(children: [
                    Positioned.fromRect(
                      rect: rect,
                      child: DecoratedBox(
                        key: const ValueKey('eraser-contact'),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0x36ffffff),
                          border: Border.all(color: const Color(0x99647170)),
                        ),
                      ),
                    ),
                  ]);
                },
              ),
            ),
          ),
        if (stows.hoverTip.value) Positioned.fill(child: IgnorePointer(child:
          ValueListenableBuilder<Offset?>(
            valueListenable: _hoverTip,
            builder: (context, point, _) {
              if (point == null) return const SizedBox.shrink();
              return Stack(children:[Positioned(left:point.dx-2,top:point.dy-2,
                child:DecoratedBox(decoration:BoxDecoration(shape:BoxShape.circle,
                  color:ColorScheme.of(context).onSurface.withValues(alpha: 0.42)),
                  child:const SizedBox.square(dimension:4)))]);
            },
          ),
        )),
        if (widget.showHud ?? !widget.penOnly) Positioned.fill(
          child: CanvasHud(
            transformationController: widget._transformationController,
            zoomLock: zoomLockedValue != null,
            setZoomLock: (bool zoomLock) => setState(() {
              zoomLockedValue = zoomLock
                  ? widget._transformationController.value.approxScale
                  : null;
              stows.lastZoomLock.value = zoomLock;
            }),
            resetZoom: zoomLockedValue != null ? null : resetZoom,
            singleFingerPanLock: singleFingerPanLock,
            setSingleFingerPanLock: (bool singleFingerPanLock) => setState(() {
              this.singleFingerPanLock = singleFingerPanLock;
              stows.lastSingleFingerPanLock.value = singleFingerPanLock;
            }),
            axisAlignedPanLock: axisAlignedPanLock,
            setAxisAlignedPanLock: (bool axisAlignedPanLock) => setState(() {
              this.axisAlignedPanLock = axisAlignedPanLock;
              stows.lastAxisAlignedPanLock.value = axisAlignedPanLock;
            }),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _longPress?.cancel();
    _hideTip?.cancel();
    _eraserTip.dispose();
    _hoverTip.dispose();
    if (widget.seamless) {
      CanvasTransformCache.remove(widget.filePath);
    } else {
      CanvasTransformCache.add(
        widget.filePath,
        widget._transformationController.value,
        width: containerBounds.maxWidth,
      );
    }
    widget._transformationController.removeListener(onTransformChanged);
    widget._transformationController.dispose();
    _removeKeybindings();
    super.dispose();
  }

  /// Returns the axis aligned bounding box for the given Quad,
  /// which might not be axis aligned.
  /// From https://api.flutter.dev/flutter/widgets/InteractiveViewer/builder.html
  static Rect _axisAlignedBoundingBox(Quad quad) {
    final List<Vector3> points = [
      quad.point0,
      quad.point1,
      quad.point2,
      quad.point3,
    ];

    final left = points.map((point) => point.x).reduce(min);
    final right = points.map((point) => point.x).reduce(max);
    final top = points.map((point) => point.y).reduce(min);
    final bottom = points.map((point) => point.y).reduce(max);

    return .fromLTRB(left, top, right, bottom);
  }
}

class _PagesBuilder extends StatelessWidget {
  const new({
    required this.pages,
    required this.pageBuilder,
    required this.placeholderPageBuilder,
    required this.boundingBox,
    required this.containerWidth,
    required this.containerHeight,
    required this.seamless,
  });

  final List<EditorPage> pages;
  final Widget Function(BuildContext context, int pageIndex) pageBuilder;
  final Widget Function(BuildContext context, int pageIndex)
  placeholderPageBuilder;
  final Rect boundingBox;
  final double containerWidth, containerHeight;
  final bool seamless;

  @override
  Widget build(BuildContext context) {
    final gap = CanvasGestureDetector.gap(seamless);
    final pageWidth = CanvasGestureDetector.fittedWidth(containerWidth, seamless);
    final children = <Widget>[SizedBox(height: gap * 2)];

    var topOfPage = gap * 2;
    for (int pageIndex = 0; pageIndex < pages.length; pageIndex++) {
      final page = pages[pageIndex];
      final pageHeight = pageWidth / page.size.width * page.size.height;
      final bottomOfPage = topOfPage + pageHeight;

      final isFocused = page.quill.focusNode.hasFocus;
      final isInViewport =
          boundingBox.bottom >= topOfPage && boundingBox.top <= bottomOfPage;
      final shouldRender = isFocused || isInViewport;

      page.isRendered = shouldRender;
      children.add(SizedBox(
        width: pageWidth,
        height: pageHeight,
        child: shouldRender
            ? pageBuilder(context, pageIndex)
            : placeholderPageBuilder(context, pageIndex),
      ));
      if (gap > 0) children.add(SizedBox(height: gap));
      topOfPage = bottomOfPage + gap;
    }
    // The last line can be brought above the user's palm.
    children.add(SizedBox(height: max(gap, containerHeight * 0.28)));
    return SizedBox(width: containerWidth, child: Column(children: children));
  }
}

class CanvasTransformCache {
  static const _maxCacheSize = 5;
  static final _cache = LinkedList<CanvasTransformCacheItem>();

  new _();

  static void remove(String filePath) {
    for (final entry in _cache) {
      if (entry.filePath != filePath) continue;
      entry.unlink();
      break;
    }
  }

  static void add(String filePath, Matrix4 transform, {double? width}) {
    remove(filePath);
    _cache.add(CanvasTransformCacheItem(filePath, transform, width: width));

    if (_cache.length > _maxCacheSize) {
      _cache.first.unlink();
    }
  }

  static CanvasTransformCacheItem? get(String filePath) {
    try {
      return _cache.firstWhere((item) => item.filePath == filePath);
    } on StateError {
      return null;
    }
  }

  @visibleForTesting
  static void clear() {
    _cache.clear();
  }
}

base class CanvasTransformCacheItem
    extends LinkedListEntry<CanvasTransformCacheItem> {
  final String filePath;
  final Matrix4 transform;

  final double? width;

  new(this.filePath, this.transform, {this.width});
}

double _inverseLerp(num value, {required num min, required num max}) {
  assert(max >= min, 'Max ($max) must be >= min ($min)');
  assert(
    value >= min && value <= max,
    'Value ($value) must be between $min and $max',
  );
  return (value - min) / (max - min);
}
