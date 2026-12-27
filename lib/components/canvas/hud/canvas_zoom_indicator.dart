import 'package:material_ui/material_ui.dart' hide TransformationController;

class CanvasZoomIndicator extends StatelessWidget {
  const new({super.key, required this.scale, required this.resetZoom});

  final double scale;
  final VoidCallback? resetZoom;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return InkWell(
      onTap: resetZoom,
      borderRadius: const .all(.circular(12)),
      child: Padding(
        padding: const .fromLTRB(14, 10, 4, 10),
        child: Text(
          '${(scale * 100).round()}%',
          style: TextStyle(
            fontSize: 12,
            fontWeight: .w500,
            color: colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}
