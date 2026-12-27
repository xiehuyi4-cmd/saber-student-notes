import 'dart:math' as math;

import 'package:flutter/widgets.dart' show MagnifierDecoration, RawMagnifier;
import 'package:material_ui/material_ui.dart';

/// The magnified page and the input transform use the very same two rects.
/// Ink stays on the original page, so undo and PDF export need no special case.
class WritingStrip extends StatefulWidget {
  const new({
    super.key,
    required this.write,
    required this.close,
    required this.position,
  });

  final void Function(PointerEvent, Offset) write;
  final VoidCallback close;
  final ValueNotifier<Offset?> position;

  @override
  State<WritingStrip> createState() => _WritingStripState();
}

class _WritingStripState extends State<WritingStrip> {
  static const zoom = 2.5;
  Offset? _origin;
  double? _margin;
  int? _pointer;
  bool _auto = false;
  bool _advance = false;

  @override
  Widget build(BuildContext context) {
    final cs = ColorScheme.of(context);
    return LayoutBuilder(builder: (context, bounds) {
      final w = bounds.maxWidth;
      final h = bounds.maxHeight;
      if (w < 260 || h < 310) {
        return Align(
          alignment: .bottomCenter,
          child: FilledButton(onPressed: widget.close, child: const Text('关闭放大书写')),
        );
      }

      final pad = Rect.fromLTWH(12, h - math.min(188.0, h * 0.29) - 12,
          w - 24, math.min(188.0, h * 0.29));
      final size = pad.size / zoom;
      final limit = Offset(w - size.width - 10, pad.top - 60 - size.height);
      Offset constrain(Offset p) => Offset(
        p.dx.clamp(10.0, limit.dx),
        p.dy.clamp(76.0, limit.dy),
      );
      final start = constrain(_origin ?? Offset(w * 0.1, h * 0.28));
      final source = start & size;
      final margin = _margin ?? start.dx;
      final next = constrain(Offset(margin, start.dy + size.height * 0.72));
      final end = start.dx >= limit.dx - 1;
      final canMove = !end || next.dy > start.dy;
      void forward() {
        if (!canMove || widget.position.value != null) return;
        setState(() => _origin = end ? next :
            constrain(start + Offset(size.width * 0.82, 0)));
      }

      void sample(PointerEvent event) {
        if (event.kind != .stylus && event.kind != .invertedStylus) return;
        if (event is PointerDownEvent && _pointer == null && widget.position.value == null) {
          _pointer = event.pointer;
          _advance = false;
        }
        if (event.pointer != _pointer) return;
        final p = event.localPosition;
        final target = source.topLeft + Offset(
          p.dx.clamp(0.0, pad.width),
          p.dy.clamp(0.0, pad.height),
        ) / zoom;
        final box = context.findRenderObject()! as RenderBox;
        final wasWriting = widget.position.value != null;
        widget.write(event, box.localToGlobal(target));
        if (event is PointerUpEvent || event is PointerCancelEvent) {
          _pointer = null;
          if (event is PointerUpEvent && wasWriting && _auto && _advance) forward();
        } else {
          _advance = p.dx >= pad.width * 0.92;
        }
      }

      final border = BorderSide(color: cs.primary, width: 1.4);
      return Stack(children: [
        Positioned.fromRect(
          rect: pad,
          child: Listener(
            key: const ValueKey('writing-pad'),
            behavior: .opaque,
            onPointerDown: sample,
            onPointerMove: sample,
            onPointerUp: sample,
            onPointerCancel: sample,
            child: RawMagnifier(
              size: pad.size,
              magnificationScale: zoom,
              focalPointOffset: source.center - pad.center,
              decoration: MagnifierDecoration(
                shape: RoundedRectangleBorder(
                  side: border, borderRadius: const .vertical(bottom: .circular(14)),
                ),
              ),
              child: _auto && canMove ? Align(
                alignment: .centerRight,
                child: Container(width: pad.width * 0.08, color: cs.primary.withValues(alpha: 0.1)),
              ) : null,
            ),
          ),
        ),
        Positioned.fromRect(
          rect: source,
          child: GestureDetector(
            key: const ValueKey('writing-target'),
            behavior: .opaque,
            onPanUpdate: (event) {
              if (widget.position.value != null) return;
              setState(() {
                _origin = constrain((_origin ?? start) + event.delta);
                _margin = _origin!.dx;
              });
            },
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.fromBorderSide(border),
                borderRadius: const .all(.circular(7)),
                color: cs.primary.withValues(alpha: 0.045),
              ),
              child: Align(
                alignment: .topCenter,
                child: Container(
                  width: 34, height: 5,
                  decoration: BoxDecoration(color: cs.primary, borderRadius: const .all(.circular(3))),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 12, right: 12, top: pad.top - 48, height: 48,
          child: Material(
            color: cs.surfaceContainerHigh,
            borderRadius: const .vertical(top: .circular(14)),
            child: Row(children: [
              const SizedBox(width: 12),
              Expanded(child: Text(w > 540 ? '2.5×   拖动上方选框，在下方书写' : '2.5×',
                maxLines: 1, overflow: .ellipsis, style: Theme.of(context).textTheme.labelLarge)),
              IconButton(
                tooltip: _auto ? '关闭自动续写' : '右侧抬笔自动续写',
                isSelected: _auto,
                style: IconButton.styleFrom(backgroundColor: _auto ? cs.primaryContainer : null),
                onPressed: () => setState(() => _auto = !_auto),
                icon: const Icon(Icons.double_arrow_rounded, size: 20),
              ),
              IconButton(
                tooltip: '向右续写', onPressed: canMove ? forward : null,
                icon: const Icon(Icons.arrow_forward_rounded, size: 20),
              ),
              IconButton(
                tooltip: '换行',
                onPressed: next.dy > start.dy ? () {
                  if (widget.position.value == null) setState(() => _origin = next);
                } : null,
                icon: const Icon(Icons.keyboard_return_rounded, size: 20),
              ),
              IconButton(
                tooltip: '关闭放大书写',
                onPressed: () {
                  if (widget.position.value == null) widget.close();
                },
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
            ]),
          ),
        ),
      ]);
    });
  }
}
