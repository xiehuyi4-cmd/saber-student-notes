import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/student_scratchpad_store.dart';

enum _ScratchPointerMode { idle, drawing, erasing, gesture }

enum _ScratchMoreAction {
  cycleWidth,
  cyclePattern,
  toggleStylusOnly,
  insertToNote,
  clearPage,
}

/// Minimalist multi-page scratchpad supporting smooth pinch-to-zoom (50%-400%),
/// two-finger pan, stylus palm rejection, floating/side/bottom layouts, and
/// world-coordinate PNG insertion into the main note.
class StudentScratchpadPanel extends StatefulWidget {
  const new({
    super.key,
    required this.dockMode,
    required this.onDockModeChanged,
    required this.onMinimize,
    required this.onClose,
    this.embedded = false,
    this.title,
    this.penOnly = false,
    this.draft,
    this.onDraftChanged,
    this.opacity = 0.94,
    this.onOpacityChanged,
    this.onHeaderPanUpdate,
    this.onInsertPngToNote,
  });

  final ScratchpadDockMode dockMode;
  final ValueChanged<ScratchpadDockMode> onDockModeChanged;
  final VoidCallback onMinimize;
  final VoidCallback onClose;
  final bool embedded;
  final String? title;
  final bool penOnly;
  final ScratchpadData? draft;
  final ValueChanged<ScratchpadData>? onDraftChanged;
  final double opacity;
  final ValueChanged<double>? onOpacityChanged;
  final GestureDragUpdateCallback? onHeaderPanUpdate;
  final Future<void> Function(Uint8List pngBytes)? onInsertPngToNote;

  @override
  State<StudentScratchpadPanel> createState() => _StudentScratchpadPanelState();
}

class _StudentScratchpadPanelState extends State<StudentScratchpadPanel> {
  static const inkColors = <Color>[
    Color(0xFF1E1E1E),
    Color(0xFFD32F2F),
    Color(0xFF1565C0),
    Color(0xFF2E7D32),
  ];
  static const strokeWidths = <double>[2.0, 3.2, 5.0];
  static const widthLabels = <String>['细笔', '中笔', '粗笔'];

  var data = ScratchpadData(pages: [<ScratchpadStroke>[]]);
  final Map<int, List<ScratchpadStroke>> redoStacks = {};
  final Map<int, ScratchpadViewport> viewports = {};

  final Map<int, ({PointerDeviceKind kind, Offset position})> _pointers = {};
  var _mode = _ScratchPointerMode.idle;
  int? _activePointerId;
  var _waitAllPointersUp = false;
  double? _gesturePrevDist;
  Offset? _gesturePrevFocal;

  ScratchpadStroke? activeStroke;
  var selectedColorIndex = 0;
  var selectedWidthIndex = 1;
  var eraserMode = false;
  var stylusOnly = false;
  var stylusEverSeen = false;
  Timer? saveTimer;
  final canvasKey = GlobalKey();
  var _canvasSize = const Size(400, 320);

  List<ScratchpadStroke> get currentStrokes => data.pages[data.currentPage];
  List<ScratchpadStroke> get currentRedo =>
      redoStacks.putIfAbsent(data.currentPage, () => <ScratchpadStroke>[]);
  ScratchpadViewport get currentViewport =>
      viewports.putIfAbsent(data.currentPage, ScratchpadViewport.new);

  @override
  void initState() {
    super.initState();
    if (widget.onDraftChanged != null) {
      data = widget.draft ?? data;
    } else {
      _loadInitial();
    }
  }

  @override
  void dispose() {
    saveTimer?.cancel();
    if (widget.onDraftChanged == null && _loaded) {
      unawaited(StudentScratchpadStore.save(data));
    }
    super.dispose();
  }

  var _loaded = false;
  Future<void> _loadInitial() async {
    final loaded = await StudentScratchpadStore.load();
    if (!mounted) return;
    setState(() {
      if (!_loaded) data = loaded;
      _loaded = true;
    });
  }

  void _scheduleSave() {
    if (widget.onDraftChanged != null) {
      widget.onDraftChanged!(data);
      return;
    }
    _loaded = true;
    saveTimer?.cancel();
    saveTimer = Timer(const Duration(milliseconds: 450), () {
      unawaited(StudentScratchpadStore.save(data));
    });
  }

  bool _canDrawWith(PointerDeviceKind kind) {
    final isStylus =
        kind == PointerDeviceKind.stylus ||
        kind == PointerDeviceKind.invertedStylus;
    if (isStylus || kind == PointerDeviceKind.mouse) return true;
    return !widget.penOnly && !stylusOnly;
  }

  void _eraseNearWorld(Offset worldPos) {
    final hitRadius = 18.0 / currentViewport.scale;
    final hitRadiusSq = hitRadius * hitRadius;
    final strokes = currentStrokes;
    var removedAny = false;
    for (var i = strokes.length - 1; i >= 0; i--) {
      final stroke = strokes[i];
      var hit = false;
      for (final pt in stroke.points) {
        if ((pt - worldPos).distanceSquared <= hitRadiusSq) {
          hit = true;
          break;
        }
      }
      if (hit) {
        currentRedo.add(strokes.removeAt(i));
        removedAny = true;
      }
    }
    if (removedAny) {
      setState(() {});
      _scheduleSave();
    }
  }

  void _beginGestureFromTrackedPointers() {
    final pts = _pointers.values.map((e) => e.position).toList();
    if (pts.length < 2) return;
    _gesturePrevFocal = (pts[0] + pts[1]) / 2;
    _gesturePrevDist = (pts[0] - pts[1]).distance;
  }

  void _onPointerDown(PointerDownEvent event) {
    final isStylus =
        event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus;
    if (isStylus && !stylusEverSeen) {
      setState(() {
        stylusEverSeen = true;
        stylusOnly = true;
      });
    }

    // A resting palm cannot cancel ink or take ownership of a pen stroke.
    if (isStylus) {
      _pointers.clear();
      activeStroke = null;
      _waitAllPointersUp = false;
      _mode = .idle;
    } else if (_pointers.values.any((p) => p.kind == .stylus || p.kind == .invertedStylus)) {
      return;
    }
    _pointers[event.pointer] = (kind: event.kind, position: event.localPosition);

    // 2+ pointers always transition cleanly into pinch-zoom + pan gesture,
    // cancelling any in-progress single-pointer stroke so finger #1 leaves no dot.
    if (_pointers.length >= 2) {
      if (_mode == .drawing && activeStroke != null) {
        setState(() => activeStroke = null);
      }
      _mode = .gesture;
      _activePointerId = null;
      _beginGestureFromTrackedPointers();
      return;
    }

    if (_waitAllPointersUp) return;
    if (!_canDrawWith(event.kind)) return;

    final worldPos = currentViewport.screenToWorld(event.localPosition);
    if (eraserMode || event.kind == PointerDeviceKind.invertedStylus) {
      _mode = .erasing;
      _activePointerId = event.pointer;
      _eraseNearWorld(worldPos);
      return;
    }

    setState(() {
      _mode = .drawing;
      _activePointerId = event.pointer;
      currentRedo.clear();
      activeStroke = ScratchpadStroke(
        colorValue: inkColors[selectedColorIndex].toARGB32(),
        strokeWidth: strokeWidths[selectedWidthIndex],
        points: [worldPos],
      );
    });
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_pointers.containsKey(event.pointer)) {
      _pointers[event.pointer] = (
        kind: event.kind,
        position: event.localPosition,
      );
    }

    if (_mode == .gesture) {
      if (_pointers.length >= 2) {
        final pts = _pointers.values.map((e) => e.position).toList();
        final focal = (pts[0] + pts[1]) / 2;
        final dist = (pts[0] - pts[1]).distance;
        setState(() {
          if (_gesturePrevFocal != null) {
            currentViewport.translateBy(focal - _gesturePrevFocal!);
          }
          if (_gesturePrevDist != null &&
              _gesturePrevDist! > 6.0 &&
              dist > 6.0) {
            currentViewport.zoomAt(
              focal,
              currentViewport.scale * (dist / _gesturePrevDist!),
            );
          }
          _gesturePrevFocal = focal;
          _gesturePrevDist = dist;
        });
      }
      return;
    }

    if (event.pointer != _activePointerId) return;
    final worldPos = currentViewport.screenToWorld(event.localPosition);

    if (_mode == .erasing) {
      _eraseNearWorld(worldPos);
      return;
    }

    if (_mode == .drawing) {
      final stroke = activeStroke;
      if (stroke == null) return;
      final minDelta = 1.4 / currentViewport.scale;
      if ((worldPos - stroke.points.last).distanceSquared <
          minDelta * minDelta) {
        return;
      }
      setState(() {
        stroke.points.add(worldPos);
      });
    }
  }

  void _onPointerUp(PointerEvent event) {
    _pointers.remove(event.pointer);

    if (_mode == .drawing && event.pointer == _activePointerId) {
      final stroke = activeStroke;
      if (stroke != null) {
        setState(() {
          if (stroke.points.length == 1) {
            final eps = 0.5 / currentViewport.scale;
            stroke.points.add(stroke.points.first + Offset(eps, eps));
          }
          currentStrokes.add(stroke);
          activeStroke = null;
        });
        _scheduleSave();
      }
      _activePointerId = null;
      _mode = .idle;
    } else if (_mode == .erasing && event.pointer == _activePointerId) {
      _activePointerId = null;
      _mode = .idle;
    } else if (_mode == .gesture) {
      if (_pointers.length < 2) {
        _mode = .idle;
        _gesturePrevDist = null;
        _gesturePrevFocal = null;
        if (_pointers.isNotEmpty) {
          // Wait until remaining finger lifts so it never accidentally writes.
          _waitAllPointersUp = true;
        }
      } else {
        _beginGestureFromTrackedPointers();
      }
    }

    if (_pointers.isEmpty) {
      _waitAllPointersUp = false;
      _mode = .idle;
      _activePointerId = null;
      _gesturePrevDist = null;
      _gesturePrevFocal = null;
    }
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent && event.scrollDelta.dy != 0) {
      final factor = event.scrollDelta.dy < 0 ? 1.15 : 1 / 1.15;
      setState(() {
        currentViewport.zoomAt(
          event.localPosition,
          currentViewport.scale * factor,
        );
      });
    }
  }

  void _stepZoom(double factor) {
    final center = Offset(_canvasSize.width / 2, _canvasSize.height / 2);
    setState(() {
      currentViewport.zoomAt(center, currentViewport.scale * factor);
    });
  }

  void _resetZoom() {
    setState(() {
      currentViewport.reset();
    });
  }

  void _undo() {
    if (currentStrokes.isEmpty) return;
    setState(() {
      currentRedo.add(currentStrokes.removeLast());
    });
    _scheduleSave();
  }

  void _redo() {
    if (currentRedo.isEmpty) return;
    setState(() {
      currentStrokes.add(currentRedo.removeLast());
    });
    _scheduleSave();
  }

  void _clearPage() {
    if (currentStrokes.isEmpty) return;
    setState(() {
      currentStrokes.clear();
      currentRedo.clear();
      currentViewport.reset();
    });
    _scheduleSave();
  }

  void _cyclePattern() {
    setState(() {
      const values = ScratchpadPaperPattern.values;
      data.pattern = values[(data.pattern.index + 1) % values.length];
    });
    _scheduleSave();
  }

  void _addPage() {
    setState(() {
      data.pages.add(<ScratchpadStroke>[]);
      data.currentPage = data.pages.length - 1;
    });
    _scheduleSave();
  }

  void _switchPage(int delta) {
    final next = (data.currentPage + delta).clamp(0, data.pages.length - 1);
    if (next == data.currentPage) return;
    setState(() {
      data.currentPage = next;
    });
    _scheduleSave();
  }

  Future<void> _insertIntoMainNote() async {
    final callback = widget.onInsertPngToNote;
    if (callback == null || currentStrokes.isEmpty) return;

    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;
    for (final s in currentStrokes) {
      for (final pt in s.points) {
        if (pt.dx < minX) minX = pt.dx;
        if (pt.dy < minY) minY = pt.dy;
        if (pt.dx > maxX) maxX = pt.dx;
        if (pt.dy > maxY) maxY = pt.dy;
      }
    }
    if (!minX.isFinite || !minY.isFinite) return;
    const pad = 20.0;
    final w = math.max(120.0, (maxX - minX) + pad * 2);
    final h = math.max(80.0, (maxY - minY) + pad * 2);
    const scale = 2.0;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(scale, scale);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h),
      Paint()..color = const Color(0xFFFFFDF7),
    );
    canvas.translate(-minX + pad, -minY + pad);
    for (final s in currentStrokes) {
      _paintScratchStroke(canvas, s);
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage((w * scale).ceil(), (h * scale).ceil());
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    if (byteData == null) return;
    await callback(byteData.buffer.asUint8List());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == .dark;
    final isFloating = widget.dockMode == .floating;
    final paperColor = (isDark
            ? const Color(0xFF1A1D24)
            : const Color(0xFFFFFDF8))
        .withValues(alpha: isFloating ? widget.opacity : 1.0);
    final headerBg = (isDark
            ? const Color(0xFF20242D)
            : const Color(0xFFF6F7F9))
        .withValues(
          alpha: isFloating ? math.min(1.0, widget.opacity + 0.05) : 1.0,
        );
    final pillBg = colorScheme.surface.withValues(alpha: isDark ? 0.92 : 0.94);
    final zoomPercent = (currentViewport.scale * 100).round();

    final compactBtnStyle = IconButton.styleFrom(
      tapTargetSize: .shrinkWrap,
      minimumSize: const Size(26, 26),
      fixedSize: const Size(26, 26),
      padding: .zero,
      visualDensity: .compact,
    );
    final compactActionStyle = IconButton.styleFrom(
      tapTargetSize: .shrinkWrap,
      minimumSize: const Size(28, 28),
      fixedSize: const Size(28, 28),
      padding: .zero,
      visualDensity: .compact,
    );

    final header = LayoutBuilder(
      builder: (context, constraints) {
        final compactHeader = constraints.maxWidth < 340;
        return GestureDetector(
          onPanUpdate: widget.onHeaderPanUpdate,
          child: Container(
            height: 42,
            padding: const .symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: headerBg,
              border: Border(
                bottom: BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.7),
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  isFloating ? Icons.drag_indicator : Icons.draw_outlined,
                  size: 16,
                  color: colorScheme.primary,
                ),
                if (!compactHeader) ...[
                  const SizedBox(width: 5),
                  Text(
                    widget.title ?? (widget.onDraftChanged == null ? '草稿纸' : '本页草稿'),
                    style: const TextStyle(fontWeight: .w600, fontSize: 13),
                  ),
                ],
                const SizedBox(width: 4),
                IconButton(
                  style: compactBtnStyle,
                  tooltip: '上一页草稿',
                  icon: const Icon(Icons.chevron_left, size: 17),
                  onPressed: data.currentPage > 0 ? () => _switchPage(-1) : null,
                ),
                Text(
                  '${data.currentPage + 1}/${data.pages.length}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                IconButton(
                  style: compactBtnStyle,
                  tooltip: '下一页草稿',
                  icon: const Icon(Icons.chevron_right, size: 17),
                  onPressed: data.currentPage < data.pages.length - 1
                      ? () => _switchPage(1)
                      : null,
                ),
                IconButton(
                  style: compactBtnStyle,
                  tooltip: '新增草稿页',
                  icon: const Icon(Icons.add, size: 16),
                  onPressed: _addPage,
                ),
                const Spacer(),
                if (isFloating && widget.onOpacityChanged != null)
                  SizedBox(
                    width: compactHeader ? 50 : 64,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 5,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 10,
                        ),
                      ),
                      child: Slider(
                        min: 0.45,
                        max: 1.0,
                        value: widget.opacity.clamp(0.45, 1.0),
                        onChanged: widget.onOpacityChanged,
                      ),
                    ),
                  ),
                if (!widget.embedded) ...[
                PopupMenuButton<ScratchpadDockMode>(
                  tooltip: '切换显示模式（侧边/底部/浮窗）',
                  padding: .zero,
                  onSelected: widget.onDockModeChanged,
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: .side,
                      child: Text('右侧分屏（不挡资料，推荐横屏）'),
                    ),
                    PopupMenuItem(
                      value: .bottom,
                      child: Text('底部分屏（推荐竖屏）'),
                    ),
                    PopupMenuItem(
                      value: .floating,
                      child: Text('半透明浮窗（自由拖动透视）'),
                    ),
                  ],
                  child: SizedBox(
                    width: 28,
                    height: 28,
                    child: Center(
                      child: Icon(
                        switch (widget.dockMode) {
                          .side => Icons.view_sidebar_outlined,
                          .bottom => Icons.call_to_action_outlined,
                          .floating => Icons.picture_in_picture_alt_outlined,
                        },
                        size: 17,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  style: compactActionStyle,
                  tooltip: '最小化成边缘气泡',
                  icon: const Icon(Icons.minimize, size: 17),
                  onPressed: widget.onMinimize,
                ),
                IconButton(
                  style: compactActionStyle,
                  tooltip: '关闭草稿纸',
                  icon: const Icon(Icons.close, size: 17),
                  onPressed: widget.onClose,
                ),
                ],
              ],
            ),
          ),
        );
      },
    );

    final zoomPill = Container(
      height: 32,
      padding: const .symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: pillBg,
        borderRadius: const .all(.circular(16)),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.8),
        ),
      ),
      child: Row(
        mainAxisSize: .min,
        children: [
          IconButton(
            key: const ValueKey('scratchpad-zoom-out'),
            style: compactBtnStyle,
            tooltip: '缩小草稿纸',
            icon: const Icon(Icons.remove, size: 15),
            onPressed: currentViewport.scale > ScratchpadViewport.minScale
                ? () => _stepZoom(1 / 1.25)
                : null,
          ),
          Tooltip(
            message: '点击重置为 100%',
            child: InkWell(
              key: const ValueKey('scratchpad-zoom-reset'),
              borderRadius: const .all(.circular(10)),
              onTap: _resetZoom,
              child: Padding(
                padding: const .symmetric(horizontal: 5, vertical: 4),
                child: Text(
                  '$zoomPercent%',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: .w600,
                    color: zoomPercent == 100
                        ? colorScheme.onSurface
                        : colorScheme.primary,
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('scratchpad-zoom-in'),
            style: compactBtnStyle,
            tooltip: '放大草稿纸',
            icon: const Icon(Icons.add, size: 15),
            onPressed: currentViewport.scale < ScratchpadViewport.maxScale
                ? () => _stepZoom(1.25)
                : null,
          ),
        ],
      ),
    );

    final toolCapsule = Container(
      height: 36,
      padding: const .symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: pillBg,
        borderRadius: const .all(.circular(18)),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.8),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.06),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: .min,
        children: [
          for (var i = 0; i < inkColors.length; i++)
            InkWell(
              customBorder: const CircleBorder(),
              onTap: () => setState(() {
                eraserMode = false;
                selectedColorIndex = i;
              }),
              child: Container(
                margin: const .symmetric(horizontal: 2),
                width: 22,
                height: 22,
                alignment: .center,
                decoration: BoxDecoration(
                  shape: .circle,
                  border: Border.all(
                    color: !eraserMode && selectedColorIndex == i
                        ? colorScheme.primary
                        : Colors.transparent,
                    width: 1.8,
                  ),
                ),
                child: Container(
                  width: 13,
                  height: 13,
                  decoration: BoxDecoration(
                    color: inkColors[i],
                    shape: .circle,
                  ),
                ),
              ),
            ),
          Container(
            width: 1,
            height: 16,
            margin: const .symmetric(horizontal: 4),
            color: colorScheme.outlineVariant,
          ),
          IconButton(
            style: compactActionStyle,
            tooltip: '橡皮擦（划过整笔擦除）',
            icon: Icon(
              Icons.auto_fix_normal_outlined,
              size: 17,
              color: eraserMode ? colorScheme.primary : null,
            ),
            onPressed: () => setState(() => eraserMode = !eraserMode),
          ),
          IconButton(
            style: compactActionStyle,
            tooltip: '撤销',
            icon: const Icon(Icons.undo, size: 17),
            onPressed: currentStrokes.isNotEmpty ? _undo : null,
          ),
          IconButton(
            style: compactActionStyle,
            tooltip: '重做',
            icon: const Icon(Icons.redo, size: 17),
            onPressed: currentRedo.isNotEmpty ? _redo : null,
          ),
          PopupMenuButton<_ScratchMoreAction>(
            tooltip: '更多草稿选项',
            padding: .zero,
            onSelected: (action) {
              switch (action) {
                case .cycleWidth:
                  setState(() {
                    eraserMode = false;
                    selectedWidthIndex =
                        (selectedWidthIndex + 1) % strokeWidths.length;
                  });
                case .cyclePattern:
                  _cyclePattern();
                case .toggleStylusOnly:
                  setState(() => stylusOnly = !stylusOnly);
                case .insertToNote:
                  unawaited(_insertIntoMainNote());
                case .clearPage:
                  _clearPage();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: .cycleWidth,
                child: Text(
                  '切换粗细（当前：${widthLabels[selectedWidthIndex]}）',
                ),
              ),
              PopupMenuItem(
                value: .cyclePattern,
                child: Text(
                  '切换底纹（当前：${switch (data.pattern) {
                    .grid => '方格',
                    .lined => '横线',
                    .blank => '空白',
                  }}）',
                ),
              ),
              if (!widget.penOnly) PopupMenuItem(
                value: .toggleStylusOnly,
                child: Text(
                  stylusOnly ? '关闭仅手写笔（允许手指写）' : '开启仅手写笔（双指仍可缩放）',
                ),
              ),
              if (widget.onInsertPngToNote != null)
                PopupMenuItem(
                  value: .insertToNote,
                  enabled: currentStrokes.isNotEmpty,
                  child: const Text('将当前草稿贴入主笔记'),
                ),
              PopupMenuItem(
                value: .clearPage,
                enabled: currentStrokes.isNotEmpty,
                child: const Text('清空本页草稿'),
              ),
            ],
            child: SizedBox(
              width: 28,
              height: 28,
              child: Center(
                child: Icon(
                  Icons.more_horiz,
                  size: 17,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return Material(
      color: Colors.transparent,
      elevation: isFloating ? 10 : 0,
      borderRadius: isFloating ? const .all(.circular(16)) : null,
      clipBehavior: .antiAlias,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: paperColor,
          borderRadius: isFloating ? const .all(.circular(16)) : null,
          border: isFloating
              ? Border.all(color: colorScheme.outlineVariant)
              : null,
        ),
        child: Column(
          children: [
            header,
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  _canvasSize = constraints.biggest;
                  return Stack(
                    children: [
                      Positioned.fill(
                        child: ClipRect(
                          child: Listener(
                            key: canvasKey,
                            behavior: HitTestBehavior.opaque,
                            onPointerDown: _onPointerDown,
                            onPointerMove: _onPointerMove,
                            onPointerUp: _onPointerUp,
                            onPointerCancel: _onPointerUp,
                            onPointerSignal: _onPointerSignal,
                            child: CustomPaint(
                              painter: _ScratchpadPainter(
                                strokes: currentStrokes,
                                activeStroke: activeStroke,
                                pattern: data.pattern,
                                scale: currentViewport.scale,
                                pan: currentViewport.pan,
                                lineColor: colorScheme.outlineVariant
                                    .withValues(alpha: isDark ? 0.24 : 0.48),
                                invertBlackInDark: isDark,
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 10,
                        right: 10,
                        bottom: 10,
                        child: Row(
                          mainAxisAlignment: .spaceBetween,
                          children: [
                            zoomPill,
                            const SizedBox(width: 8),
                            Flexible(
                              child: SingleChildScrollView(
                                scrollDirection: .horizontal,
                                child: toolCapsule,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void _paintScratchStroke(
  Canvas canvas,
  ScratchpadStroke stroke, {
  bool invertBlack = false,
}) {
  if (stroke.points.isEmpty) return;
  var color = stroke.color;
  if (invertBlack && stroke.colorValue == 0xFF1E1E1E) {
    color = const Color(0xFFECEFF4);
  }
  final paint = Paint()
    ..color = color
    ..strokeWidth = stroke.strokeWidth
    ..strokeCap = .round
    ..strokeJoin = .round
    ..style = .stroke
    ..isAntiAlias = true;

  if (stroke.points.length == 1) {
    canvas.drawCircle(
      stroke.points.first,
      stroke.strokeWidth / 2,
      paint..style = .fill,
    );
    return;
  }
  final path = Path()..moveTo(stroke.points.first.dx, stroke.points.first.dy);
  for (var i = 1; i < stroke.points.length - 1; i++) {
    final curr = stroke.points[i];
    final next = stroke.points[i + 1];
    path.quadraticBezierTo(
      curr.dx,
      curr.dy,
      (curr.dx + next.dx) / 2,
      (curr.dy + next.dy) / 2,
    );
  }
  path.lineTo(stroke.points.last.dx, stroke.points.last.dy);
  canvas.drawPath(path, paint);
}

class _ScratchpadPainter extends CustomPainter {
  const new({
    required this.strokes,
    required this.activeStroke,
    required this.pattern,
    required this.scale,
    required this.pan,
    required this.lineColor,
    required this.invertBlackInDark,
  });

  final List<ScratchpadStroke> strokes;
  final ScratchpadStroke? activeStroke;
  final ScratchpadPaperPattern pattern;
  final double scale;
  final Offset pan;
  final Color lineColor;
  final bool invertBlackInDark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(pan.dx, pan.dy);
    canvas.scale(scale);

    if (pattern != .blank) {
      final worldLeft = -pan.dx / scale;
      final worldTop = -pan.dy / scale;
      final worldRight = (size.width - pan.dx) / scale;
      final worldBottom = (size.height - pan.dy) / scale;
      final step = scale < 0.65 ? 56.0 : 28.0;
      final bgPaint = Paint()
        ..color = lineColor
        ..strokeWidth = 0.8 / scale;

      final startY = (worldTop / step).floor() * step;
      for (var y = startY; y <= worldBottom; y += step) {
        canvas.drawLine(Offset(worldLeft, y), Offset(worldRight, y), bgPaint);
      }
      if (pattern == .grid) {
        final startX = (worldLeft / step).floor() * step;
        for (var x = startX; x <= worldRight; x += step) {
          canvas.drawLine(Offset(x, worldTop), Offset(x, worldBottom), bgPaint);
        }
      }
    }

    for (final s in strokes) {
      _paintScratchStroke(canvas, s, invertBlack: invertBlackInDark);
    }
    if (activeStroke != null) {
      _paintScratchStroke(canvas, activeStroke!, invertBlack: invertBlackInDark);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ScratchpadPainter oldDelegate) => true;
}
