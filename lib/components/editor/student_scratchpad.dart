import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/student_scratchpad_store.dart';

/// Interactive multi-page scratchpad panel designed for side-dock, bottom-dock,
/// or translucent floating use while reading PDFs or writing in the main note.
class StudentScratchpadPanel extends StatefulWidget {
  const new({
    super.key,
    required this.dockMode,
    required this.onDockModeChanged,
    required this.onMinimize,
    required this.onClose,
    this.opacity = 0.94,
    this.onOpacityChanged,
    this.onHeaderPanUpdate,
    this.onInsertPngToNote,
  });

  final ScratchpadDockMode dockMode;
  final ValueChanged<ScratchpadDockMode> onDockModeChanged;
  final VoidCallback onMinimize;
  final VoidCallback onClose;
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
  static const strokeWidths = <double>[2.2, 3.6, 5.4];

  var data = ScratchpadData(pages: [<ScratchpadStroke>[]]);
  final Map<int, List<ScratchpadStroke>> redoStacks = {};
  ScratchpadStroke? activeStroke;
  var selectedColorIndex = 0;
  var selectedWidthIndex = 1;
  var eraserMode = false;
  var stylusOnly = false;
  var stylusEverSeen = false;
  Timer? saveTimer;
  final canvasKey = GlobalKey();

  List<ScratchpadStroke> get currentStrokes => data.pages[data.currentPage];
  List<ScratchpadStroke> get currentRedo =>
      redoStacks.putIfAbsent(data.currentPage, () => <ScratchpadStroke>[]);

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  @override
  void dispose() {
    saveTimer?.cancel();
    unawaited(StudentScratchpadStore.save(data));
    super.dispose();
  }

  Future<void> _loadInitial() async {
    final loaded = await StudentScratchpadStore.load();
    if (!mounted) return;
    setState(() {
      data = loaded;
    });
  }

  void _scheduleSave() {
    saveTimer?.cancel();
    saveTimer = Timer(const Duration(milliseconds: 450), () {
      unawaited(StudentScratchpadStore.save(data));
    });
  }

  bool _isAllowedPointer(PointerDeviceKind kind) {
    final isStylus =
        kind == PointerDeviceKind.stylus ||
        kind == PointerDeviceKind.invertedStylus;
    if (isStylus) {
      stylusEverSeen = true;
      return true;
    }
    if (kind == PointerDeviceKind.mouse) return true;
    if (stylusOnly) return false;
    // Once a stylus is detected, reject palm/finger automatically unless user
    // explicitly turns stylus-only off again? Keep explicit toggle transparent:
    return true;
  }

  void _eraseNear(Offset localPos) {
    const hitRadiusSq = 18.0 * 18.0;
    final strokes = currentStrokes;
    var removedAny = false;
    for (var i = strokes.length - 1; i >= 0; i--) {
      final stroke = strokes[i];
      var hit = false;
      for (final pt in stroke.points) {
        if ((pt - localPos).distanceSquared <= hitRadiusSq) {
          hit = true;
          break;
        }
      }
      if (hit) {
        final removed = strokes.removeAt(i);
        currentRedo.add(removed);
        removedAny = true;
      }
    }
    if (removedAny) {
      setState(() {});
      _scheduleSave();
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    final isStylus =
        event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus;
    if (isStylus && !stylusEverSeen) {
      // Automatically engage palm rejection on first stylus touch.
      setState(() {
        stylusEverSeen = true;
        stylusOnly = true;
      });
    }
    if (!_isAllowedPointer(event.kind)) return;

    if (eraserMode || event.kind == PointerDeviceKind.invertedStylus) {
      _eraseNear(event.localPosition);
      return;
    }

    setState(() {
      currentRedo.clear();
      activeStroke = ScratchpadStroke(
        colorValue: inkColors[selectedColorIndex].toARGB32(),
        strokeWidth: strokeWidths[selectedWidthIndex],
        points: [event.localPosition],
      );
    });
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_isAllowedPointer(event.kind)) return;
    if (eraserMode || event.kind == PointerDeviceKind.invertedStylus) {
      _eraseNear(event.localPosition);
      return;
    }
    final stroke = activeStroke;
    if (stroke == null) return;
    final last = stroke.points.last;
    if ((event.localPosition - last).distanceSquared < 1.5) return;
    setState(() {
      stroke.points.add(event.localPosition);
    });
  }

  void _onPointerUp(PointerEvent event) {
    final stroke = activeStroke;
    if (stroke == null) return;
    setState(() {
      if (stroke.points.length == 1) {
        stroke.points.add(stroke.points.first + const Offset(0.5, 0.5));
      }
      currentStrokes.add(stroke);
      activeStroke = null;
    });
    _scheduleSave();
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
    });
    _scheduleSave();
  }

  void _cyclePattern() {
    setState(() {
      final values = ScratchpadPaperPattern.values;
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

    // Compute tight bounding box around existing strokes so pasted draft is clean.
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
    final paperColor = (isDark
            ? const Color(0xFF1F2229)
            : const Color(0xFFFFFCF3))
        .withValues(alpha: widget.dockMode == .floating ? widget.opacity : 1.0);
    final headerBg = colorScheme.surfaceContainerHighest.withValues(
      alpha: widget.dockMode == .floating
          ? math.min(1.0, widget.opacity + 0.06)
          : 1.0,
    );

    final header = GestureDetector(
      onPanUpdate: widget.onHeaderPanUpdate,
      child: Container(
        padding: const .symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: headerBg,
          border: Border(
            bottom: BorderSide(color: colorScheme.outlineVariant),
          ),
        ),
        child: Row(
          children: [
            Icon(
              widget.dockMode == .floating
                  ? Icons.drag_indicator
                  : Icons.draw_outlined,
              size: 16,
              color: colorScheme.primary,
            ),
            const SizedBox(width: 4),
            const Text(
              '草稿纸',
              style: TextStyle(fontWeight: .w600, fontSize: 13),
            ),
            const SizedBox(width: 6),
            IconButton(
              visualDensity: .compact,
              padding: .zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              tooltip: '上一页草稿',
              icon: const Icon(Icons.chevron_left, size: 18),
              onPressed: data.currentPage > 0 ? () => _switchPage(-1) : null,
            ),
            Text(
              '${data.currentPage + 1}/${data.pages.length}',
              style: const TextStyle(fontSize: 11),
            ),
            IconButton(
              visualDensity: .compact,
              padding: .zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              tooltip: '下一页草稿',
              icon: const Icon(Icons.chevron_right, size: 18),
              onPressed: data.currentPage < data.pages.length - 1
                  ? () => _switchPage(1)
                  : null,
            ),
            IconButton(
              visualDensity: .compact,
              padding: .zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              tooltip: '新增草稿页',
              icon: const Icon(Icons.add, size: 17),
              onPressed: _addPage,
            ),
            const Spacer(),
            PopupMenuButton<ScratchpadDockMode>(
              tooltip: '切换显示模式（侧边/底部/浮窗）',
              padding: .zero,
              iconSize: 18,
              icon: Icon(switch (widget.dockMode) {
                .side => Icons.view_sidebar_outlined,
                .bottom => Icons.call_to_action_outlined,
                .floating => Icons.picture_in_picture_alt_outlined,
              }),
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
            ),
            IconButton(
              visualDensity: .compact,
              padding: .zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              tooltip: '最小化成边缘气泡',
              icon: const Icon(Icons.minimize, size: 18),
              onPressed: widget.onMinimize,
            ),
            IconButton(
              visualDensity: .compact,
              padding: .zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              tooltip: '关闭草稿纸',
              icon: const Icon(Icons.close, size: 18),
              onPressed: widget.onClose,
            ),
          ],
        ),
      ),
    );

    final toolbar = Container(
      padding: const .symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: headerBg.withValues(alpha: 0.85),
        border: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: SingleChildScrollView(
        scrollDirection: .horizontal,
        child: Row(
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
                  width: 24,
                  height: 24,
                  alignment: .center,
                  decoration: BoxDecoration(
                    shape: .circle,
                    border: Border.all(
                      color: !eraserMode && selectedColorIndex == i
                          ? colorScheme.primary
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: inkColors[i],
                      shape: .circle,
                    ),
                  ),
                ),
              ),
            const SizedBox(width: 4),
            IconButton(
              visualDensity: .compact,
              tooltip: '切换笔迹粗细',
              icon: Icon(
                Icons.line_weight,
                size: 18,
                color: !eraserMode ? colorScheme.primary : null,
              ),
              onPressed: () => setState(() {
                eraserMode = false;
                selectedWidthIndex =
                    (selectedWidthIndex + 1) % strokeWidths.length;
              }),
            ),
            IconButton(
              visualDensity: .compact,
              tooltip: '橡皮擦（划过整笔擦除）',
              icon: Icon(
                Icons.auto_fix_normal_outlined,
                size: 18,
                color: eraserMode ? colorScheme.primary : null,
              ),
              onPressed: () => setState(() => eraserMode = !eraserMode),
            ),
            IconButton(
              visualDensity: .compact,
              tooltip: stylusOnly ? '当前仅手写笔（点击允许手指书写）' : '允许手指+手写笔（点击开启仅手写笔防误触）',
              icon: Icon(
                stylusOnly ? Icons.edit_off_outlined : Icons.touch_app_outlined,
                size: 18,
                color: stylusOnly ? colorScheme.primary : null,
              ),
              onPressed: () => setState(() => stylusOnly = !stylusOnly),
            ),
            IconButton(
              visualDensity: .compact,
              tooltip: '切换底纹（方格/横线/空白）',
              icon: Icon(switch (data.pattern) {
                .grid => Icons.grid_4x4,
                .lined => Icons.format_align_justify,
                .blank => Icons.crop_square_outlined,
              }, size: 18),
              onPressed: _cyclePattern,
            ),
            IconButton(
              visualDensity: .compact,
              tooltip: '撤销',
              icon: const Icon(Icons.undo, size: 18),
              onPressed: currentStrokes.isNotEmpty ? _undo : null,
            ),
            IconButton(
              visualDensity: .compact,
              tooltip: '重做',
              icon: const Icon(Icons.redo, size: 18),
              onPressed: currentRedo.isNotEmpty ? _redo : null,
            ),
            if (widget.onInsertPngToNote != null)
              IconButton(
                visualDensity: .compact,
                tooltip: '将当前草稿贴入主笔记',
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                onPressed: currentStrokes.isNotEmpty
                    ? _insertIntoMainNote
                    : null,
              ),
            IconButton(
              visualDensity: .compact,
              tooltip: '清空本页草稿',
              icon: const Icon(Icons.delete_outline, size: 18),
              onPressed: currentStrokes.isNotEmpty ? _clearPage : null,
            ),
            if (widget.dockMode == .floating &&
                widget.onOpacityChanged != null) ...[
              const SizedBox(width: 4),
              const Icon(Icons.opacity, size: 16),
              SizedBox(
                width: 82,
                child: Slider(
                  min: 0.45,
                  max: 1.0,
                  value: widget.opacity.clamp(0.45, 1.0),
                  onChanged: widget.onOpacityChanged,
                ),
              ),
            ],
          ],
        ),
      ),
    );

    return Material(
      color: Colors.transparent,
      elevation: widget.dockMode == .floating ? 10 : 0,
      borderRadius: widget.dockMode == .floating
          ? BorderRadius.circular(14)
          : null,
      clipBehavior: .antiAlias,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: paperColor,
          borderRadius: widget.dockMode == .floating
              ? BorderRadius.circular(14)
              : null,
          border: widget.dockMode == .floating
              ? Border.all(color: colorScheme.primary.withValues(alpha: 0.45))
              : null,
        ),
        child: Column(
          children: [
            header,
            toolbar,
            Expanded(
              child: ClipRect(
                child: Listener(
                  key: canvasKey,
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: _onPointerDown,
                  onPointerMove: _onPointerMove,
                  onPointerUp: _onPointerUp,
                  onPointerCancel: _onPointerUp,
                  child: CustomPaint(
                    painter: _ScratchpadPainter(
                      strokes: currentStrokes,
                      activeStroke: activeStroke,
                      pattern: data.pattern,
                      lineColor: colorScheme.outlineVariant.withValues(
                        alpha: isDark ? 0.25 : 0.45,
                      ),
                      invertBlackInDark: isDark,
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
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
    required this.lineColor,
    required this.invertBlackInDark,
  });

  final List<ScratchpadStroke> strokes;
  final ScratchpadStroke? activeStroke;
  final ScratchpadPaperPattern pattern;
  final Color lineColor;
  final bool invertBlackInDark;

  @override
  void paint(Canvas canvas, Size size) {
    if (pattern != .blank) {
      final bgPaint = Paint()
        ..color = lineColor
        ..strokeWidth = 0.8;
      const step = 28.0;
      for (var y = step; y < size.height; y += step) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), bgPaint);
      }
      if (pattern == .grid) {
        for (var x = step; x < size.width; x += step) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), bgPaint);
        }
      }
    }

    for (final s in strokes) {
      _paintScratchStroke(canvas, s, invertBlack: invertBlackInDark);
    }
    if (activeStroke != null) {
      _paintScratchStroke(canvas, activeStroke!, invertBlack: invertBlackInDark);
    }
  }

  @override
  bool shouldRepaint(covariant _ScratchpadPainter oldDelegate) => true;
}
