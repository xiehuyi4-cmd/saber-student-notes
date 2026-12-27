import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/invert_widget.dart';
import 'package:saber/data/prefs.dart';

/// An in-memory snapshot. Keep it independent from both editors' undo stacks.
class const PageReference({
  required final Uint8List bytes,
  required final String name,
  required final int page,
  final bool right = false,
  final double fraction = 0.4,
}) {
  PageReference layout({bool? right, double? fraction}) => PageReference(
    bytes: bytes,
    name: name,
    page: page,
    right: right ?? this.right,
    fraction: fraction ?? this.fraction,
  );
}

class const ReferenceWorkspace({
  super.key,
  required final Widget editor,
  required final PageReference? reference,
  required final ValueChanged<PageReference?> onChange,
  required final VoidCallback? onReplace,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final sheet = reference;
    return LayoutBuilder(
      builder: (context, bounds) {
        final visible = sheet != null && bounds.maxWidth >= 720 && bounds.maxHeight >= 180;
        final width = visible ? bounds.maxWidth * sheet.fraction : 0.0;
        final extent = visible ? width + 18 : 0.0;
        final right = sheet?.right ?? false;
        return Stack(
          children: [
            Positioned(
              top: 0, bottom: 0,
              left: right ? 0 : extent, right: right ? extent : 0,
              child: editor,
            ),
            if (visible) ...[
              Positioned(
                top: 0, bottom: 0,
                left: right ? null : 0, right: right ? 0 : null,
                width: width,
                child: _ReferencePane(
                  key: ObjectKey(sheet.bytes),
                  sheet: sheet,
                  onClose: () => onChange(null),
                  onSwap: () => onChange(sheet.layout(right: !right)),
                  onReplace: onReplace,
                ),
              ),
              Positioned(
                top: 0, bottom: 0,
                left: right ? null : width, right: right ? width : null,
                width: 18,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeLeftRight,
                  child: GestureDetector(
                    key: const ValueKey('reference-divider'),
                    behavior: .opaque,
                    onDoubleTap: () => onChange(sheet.layout(fraction: 0.4)),
                    onHorizontalDragUpdate: (details) {
                      // Multiple pointer updates can arrive before the next
                      // frame. Anchor to the pointer rather than a stale width.
                      final box = context.findRenderObject()! as RenderBox;
                      final x = box.globalToLocal(details.globalPosition).dx;
                      final extent = (right ? bounds.maxWidth - x : x) - 9;
                      onChange(sheet.layout(
                        fraction: (extent / bounds.maxWidth).clamp(0.34, 0.58),
                      ));
                    },
                    child: Center(
                      child: Container(
                        width: 4, height: 46,
                        decoration: BoxDecoration(
                          color: ColorScheme.of(context).outline,
                          borderRadius: const .all(.circular(8)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _ReferencePane extends StatefulWidget {
  const new({
    super.key,
    required this.sheet,
    required this.onSwap,
    required this.onClose,
    required this.onReplace,
  });

  final PageReference sheet;
  final VoidCallback onSwap;
  final VoidCallback onClose;
  final VoidCallback? onReplace;

  @override
  State<_ReferencePane> createState() => _ReferencePaneState();
}

class _ReferencePaneState extends State<_ReferencePane> {
  final _zoom = TransformationController();
  var _tap = Offset.zero;

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    _zoom.value = _zoom.value.isIdentity()
        ? (Matrix4.identity()
          ..setEntry(0, 0, 2)
          ..setEntry(1, 1, 2)
          ..setTranslationRaw(-_tap.dx, -_tap.dy, 0))
        : Matrix4.identity();
  }

  @override
  Widget build(BuildContext context) {
    final cs = ColorScheme.of(context);
    final sheet = widget.sheet;
    final title = '${sheet.name} · 第 ${sheet.page} 页';
    return Material(
      color: cs.surface,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Row(
              children: [
                const SizedBox(width: 12),
                Expanded(
                  child: Tooltip(
                    message: title,
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Text('定格对照  ·  第 ${sheet.page} 页',
                          maxLines: 1, overflow: .ellipsis,
                          style: TextStyle(fontSize: 12, color: cs.primary, fontWeight: .w600)),
                        Text(sheet.name, maxLines: 1, overflow: .ellipsis,
                          style: TextStyle(fontSize: 13, color: cs.onSurface)),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '用当前页替换对照页',
                  onPressed: widget.onReplace,
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                ),
                IconButton(
                  tooltip: '左右互换',
                  onPressed: widget.onSwap,
                  icon: const Icon(Icons.swap_horiz_rounded, size: 21),
                ),
                IconButton(
                  tooltip: '关闭对照',
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
            const Divider(height: 1),
            Expanded(
              child: ClipRect(
                child: GestureDetector(
                  onDoubleTapDown: (tap) => _tap = tap.localPosition,
                  onDoubleTap: _toggleZoom,
                  child: InteractiveViewer(
                    key: const ValueKey('reference-zoom'),
                    transformationController: _zoom,
                    maxScale: 6,
                    child: SizedBox.expand(
                      child: InvertWidget(
                        invert: stows.editorAutoInvert.value && cs.brightness == .dark,
                        child: Image.memory(
                          sheet.bytes,
                          fit: .contain,
                          semanticLabel: title,
                          errorBuilder: (_, _, _) => const Center(child: Text('请重新定格当前页')),
                        ),
                      ),
                    ),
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
