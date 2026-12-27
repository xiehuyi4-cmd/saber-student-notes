import 'package:material_ui/material_ui.dart';

class CanvasGestureLockBtn extends StatelessWidget {
  /// Either [icon] or [child] must be provided.
  /// If both are provided, [child] will be used.
  /// If [child] is provided, you are required to handle the animation.
  const new({
    super.key,
    required this.lock,
    required this.setLock,
    required this.tooltip,
    this.icon,
    this.child,
  }) : assert(icon != null || child != null);

  final bool lock;
  final ValueChanged<bool> setLock;
  final String tooltip;
  final IconData? icon;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return IconButton(
      onPressed: () => setLock(!lock),
      tooltip: tooltip,
      iconSize: 19,
      color: lock ? colorScheme.primary : colorScheme.onSurfaceVariant,
      icon: child ?? Icon(icon),
    );
  }
}
