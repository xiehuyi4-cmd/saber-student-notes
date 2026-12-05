import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

class StudyRegionSelection {
  const new(this.bytes, {required this.wholePage, required this.pageFraction});
  final Uint8List bytes;
  final bool wholePage;
  final Rect pageFraction;
}

enum _DragMode { none, create, move, topLeft, topRight, bottomLeft, bottomRight }

/// Full-screen studio-style cropper for selecting a question or note region.
class StudyRegionDialog extends StatefulWidget {
  const new({super.key, required this.png});
  final Uint8List png;

  @override
  State<StudyRegionDialog> createState() => _StudyRegionDialogState();
}

class _StudyRegionDialogState extends State<StudyRegionDialog> {
  ui.Image? image;
  Rect? cropRect;
  Size? displaySize;
  var _dragMode = _DragMode.none;
  Offset? _dragOrigin;
  Rect? _rectAtDragStart;
  var busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    decodeImageFromList(widget.png).then((value) {
      if (!mounted) {
        value.dispose();
        return;
      }
      setState(() => image = value);
    }).catchError((Object e) {
      if (mounted) setState(() => error = '无法打开页面截图：$e');
    });
  }

  Offset _clampPoint(Offset p, Size size) => Offset(
    p.dx.clamp(0.0, size.width),
    p.dy.clamp(0.0, size.height),
  );

  _DragMode _hitTest(Offset local, Rect? rect) {
    if (rect == null) return _DragMode.create;
    const handleRadius = 28.0;
    if ((local - rect.topLeft).distance <= handleRadius) return _DragMode.topLeft;
    if ((local - rect.topRight).distance <= handleRadius) return _DragMode.topRight;
    if ((local - rect.bottomLeft).distance <= handleRadius) return _DragMode.bottomLeft;
    if ((local - rect.bottomRight).distance <= handleRadius) return _DragMode.bottomRight;
    if (rect.contains(local)) return _DragMode.move;
    return _DragMode.create;
  }

  void _onPanStart(DragStartDetails details, Size size) {
    if (busy) return;
    final p = _clampPoint(details.localPosition, size);
    final mode = _hitTest(p, cropRect);
    setState(() {
      error = null;
      _dragMode = mode;
      _dragOrigin = p;
      _rectAtDragStart = cropRect;
      if (mode == _DragMode.create) {
        cropRect = Rect.fromPoints(p, p);
      }
    });
  }

  void _onPanUpdate(DragUpdateDetails details, Size size) {
    if (busy || _dragOrigin == null) return;
    final p = _clampPoint(details.localPosition, size);
    const minSide = 16.0;
    setState(() {
      switch (_dragMode) {
        case _DragMode.create:
          cropRect = Rect.fromPoints(_dragOrigin!, p);
        case _DragMode.move:
          final startRect = _rectAtDragStart;
          if (startRect == null) return;
          final delta = p - _dragOrigin!;
          final dx = delta.dx.clamp(-startRect.left, size.width - startRect.right);
          final dy = delta.dy.clamp(-startRect.top, size.height - startRect.bottom);
          cropRect = startRect.shift(Offset(dx, dy));
        case _DragMode.topLeft:
          final r = _rectAtDragStart!;
          cropRect = Rect.fromLTRB(
            p.dx.clamp(0.0, math.max(0.0, r.right - minSide)),
            p.dy.clamp(0.0, math.max(0.0, r.bottom - minSide)),
            r.right,
            r.bottom,
          );
        case _DragMode.topRight:
          final r = _rectAtDragStart!;
          cropRect = Rect.fromLTRB(
            r.left,
            p.dy.clamp(0.0, math.max(0.0, r.bottom - minSide)),
            p.dx.clamp(math.min(size.width, r.left + minSide), size.width),
            r.bottom,
          );
        case _DragMode.bottomLeft:
          final r = _rectAtDragStart!;
          cropRect = Rect.fromLTRB(
            p.dx.clamp(0.0, math.max(0.0, r.right - minSide)),
            r.top,
            r.right,
            p.dy.clamp(math.min(size.height, r.top + minSide), size.height),
          );
        case _DragMode.bottomRight:
          final r = _rectAtDragStart!;
          cropRect = Rect.fromLTRB(
            r.left,
            r.top,
            p.dx.clamp(math.min(size.width, r.left + minSide), size.width),
            p.dy.clamp(math.min(size.height, r.top + minSide), size.height),
          );
        case _DragMode.none:
          break;
      }
    });
  }

  void _onPanEnd(DragEndDetails _) {
    _dragMode = _DragMode.none;
    _dragOrigin = null;
    _rectAtDragStart = null;
  }

  Future<void> crop() async {
    final current = image;
    final size = displaySize;
    final rect = cropRect;
    if (current == null || size == null || rect == null) return;
    if (rect.width < 8 || rect.height < 8) {
      setState(() => error = '选区太小，请重新拖大框选区域。');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final src = Rect.fromLTRB(
        rect.left * current.width / size.width,
        rect.top * current.height / size.height,
        rect.right * current.width / size.width,
        rect.bottom * current.height / size.height,
      );
      final w = math.max(1, src.width.ceil());
      final h = math.max(1, src.height.ceil());
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawImageRect(
        current,
        src,
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        Paint(),
      );
      final picture = recorder.endRecording();
      try {
        final cropped = await picture.toImage(w, h);
        try {
          final data = await cropped.toByteData(format: ui.ImageByteFormat.png);
          if (data == null) throw StateError('截图编码失败');
          if (mounted) {
            Navigator.pop(
              context,
              StudyRegionSelection(
                data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
                wholePage: false,
                pageFraction: Rect.fromLTRB(
                  rect.left / size.width,
                  rect.top / size.height,
                  rect.right / size.width,
                  rect.bottom / size.height,
                ),
              ),
            );
          }
        } finally {
          cropped.dispose();
        }
      } finally {
        picture.dispose();
      }
    } catch (e) {
      if (mounted) setState(() => error = '选区处理失败：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasSelection =
        cropRect != null && cropRect!.width >= 8 && cropRect!.height >= 8;
    final accent = Theme.of(context).colorScheme.primaryContainer;

    return Dialog.fullscreen(
      backgroundColor: const Color(0xFF14151A),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  TextButton.icon(
                    onPressed: busy ? null : () => Navigator.pop(context),
                    style: TextButton.styleFrom(foregroundColor: Colors.white70),
                    icon: const Icon(Icons.close),
                    label: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '框选错题或笔记区域',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '拖动框选题目，四角可拖拽微调，框内拖动可平移',
                          style: TextStyle(color: Colors.white60, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  if (hasSelection)
                    TextButton.icon(
                      onPressed: busy ? null : () => setState(() => cropRect = null),
                      style: TextButton.styleFrom(foregroundColor: Colors.white70),
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('重选'),
                    ),
                ],
              ),
            ),
            if (error != null)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(error!, style: const TextStyle(color: Colors.white)),
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final current = image;
                    if (current == null) {
                      return const Center(
                        child: CircularProgressIndicator(color: Colors.white),
                      );
                    }
                    final scale = math.min(
                      constraints.maxWidth / current.width,
                      constraints.maxHeight / current.height,
                    );
                    final size = Size(
                      current.width * scale,
                      current.height * scale,
                    );
                    displaySize = size;
                    return Center(
                      child: Container(
                        width: size.width,
                        height: size.height,
                        decoration: BoxDecoration(
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.45),
                              blurRadius: 24,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: Image.memory(widget.png, fit: BoxFit.fill),
                            ),
                            Positioned.fill(
                              child: IgnorePointer(
                                child: CustomPaint(
                                  painter: _CropOverlayPainter(
                                    cropRect: cropRect,
                                    accentColor: accent,
                                  ),
                                ),
                              ),
                            ),
                            Positioned.fill(
                              child: GestureDetector(
                                key: const ValueKey('study-region-drag'),
                                behavior: HitTestBehavior.opaque,
                                onPanStart: (d) => _onPanStart(d, size),
                                onPanUpdate: (d) => _onPanUpdate(d, size),
                                onPanEnd: _onPanEnd,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF1C1E26),
                border: Border(
                  top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      hasSelection ? '已框选区域（可拖四角微调）' : '尚未框选：可直接拖动框选，或使用整页',
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => Navigator.pop(
                              context,
                              StudyRegionSelection(
                                widget.png,
                                wholePage: true,
                                pageFraction: const Rect.fromLTWH(0, 0, 1, 1),
                              ),
                            ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.3)),
                    ),
                    icon: const Icon(Icons.crop_free, size: 18),
                    label: const Text('使用整页'),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    onPressed: busy || !hasSelection ? null : crop,
                    icon: busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check, size: 18),
                    label: const Text('使用选区'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CropOverlayPainter extends CustomPainter {
  const new({required this.cropRect, required this.accentColor});

  final Rect? cropRect;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Offset.zero & size;
    final rect = cropRect;
    if (rect == null || rect.width < 4 || rect.height < 4) {
      canvas.drawRect(
        full,
        Paint()..color = Colors.black.withValues(alpha: 0.14),
      );
      return;
    }

    // Dim everything outside the crop box.
    final scrimPath = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(full)
      ..addRect(rect);
    canvas.drawPath(
      scrimPath,
      Paint()..color = Colors.black.withValues(alpha: 0.56),
    );

    // Subtle 3x3 rule-of-thirds grid inside crop box.
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 0.8;
    for (var i = 1; i <= 2; i++) {
      final x = rect.left + rect.width * i / 3;
      final y = rect.top + rect.height * i / 3;
      canvas.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), gridPaint);
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), gridPaint);
    }

    // Crisp outer border.
    canvas.drawRect(
      rect,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );

    // Bright L-shaped corner handles.
    final handleLen = math.min(20.0, math.min(rect.width, rect.height) * 0.35);
    final handlePaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.square;

    void drawCorner(Offset corner, double dx, double dy) {
      canvas.drawLine(corner, corner + Offset(dx * handleLen, 0), handlePaint);
      canvas.drawLine(corner, corner + Offset(0, dy * handleLen), handlePaint);
    }

    drawCorner(rect.topLeft, 1, 1);
    drawCorner(rect.topRight, -1, 1);
    drawCorner(rect.bottomLeft, 1, -1);
    drawCorner(rect.bottomRight, -1, -1);
  }

  @override
  bool shouldRepaint(covariant _CropOverlayPainter oldDelegate) =>
      oldDelegate.cropRect != cropRect || oldDelegate.accentColor != accentColor;
}
