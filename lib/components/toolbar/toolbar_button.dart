import 'package:material_ui/material_ui.dart';

class ToolbarIconButton extends StatelessWidget {
  const new({
    super.key,
    this.tooltip,
    this.selected = false,
    this.enabled = true,
    required this.onPressed,
    required this.padding,
    required this.child,
  });

  final String? tooltip;
  final bool selected;
  final bool enabled;
  final VoidCallback? onPressed;

  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.brightnessOf(context) == .dark;
    // Calm archival charcoal-and-parchment dock palette (eliminating harsh
    // monotonous cobalt-blue icons across the warm paper desk).
    final selectedBg = isDark
        ? const Color(0xFFEAE3D5)
        : const Color(0xFF24221F);
    final selectedFg = isDark
        ? const Color(0xFF1C1A17)
        : const Color(0xFFFBF9F4);
    final idleFg = isDark
        ? const Color(0xFFD8D4CC)
        : const Color(0xFF3E3A34);
    final disabledFg = idleFg.withValues(alpha: 0.32);

    final backgroundColor = WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled) ||
          !states.contains(WidgetState.selected)) {
        return Colors.transparent;
      }
      return selectedBg;
    });
    final foregroundColor = WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) {
        return disabledFg;
      }
      if (states.contains(WidgetState.selected)) {
        return selectedFg;
      }
      return idleFg;
    });
    final buttonStyle = ButtonStyle(
      backgroundColor: backgroundColor,
      iconColor: foregroundColor,
      foregroundColor: foregroundColor,
      iconSize: const WidgetStatePropertyAll(19),
      padding: const WidgetStatePropertyAll(EdgeInsets.all(8)),
      shape: const WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: .all(.circular(10))),
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );

    return Padding(
      padding: padding,
      child: IconButton.filled(
        style: buttonStyle,
        onPressed: (enabled) ? onPressed : null,
        tooltip: tooltip,
        isSelected: selected,
        icon: child,
      ),
    );
  }
}
