import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/constants.dart';

/// Subtle Apple/Craft-style press feedback: gentle scale down (`0.975`) with
/// a `220ms easeOutCubic` curve and light selection haptic feedback.
class TactilePress extends StatefulWidget {
  const new({
    super.key,
    required this.child,
    this.onTap,
    this.enableHaptic = true,
    this.pressedScale = 0.975,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool enableHaptic;
  final double pressedScale;

  @override
  State<TactilePress> createState() => _TactilePressState();
}

class _TactilePressState extends State<TactilePress> {
  var _pressed = false;

  void _setPressed(bool value) {
    if (!mounted || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: .translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) {
        if (!mounted) return;
        _setPressed(false);
        if (widget.enableHaptic) {
          HapticFeedback.selectionClick();
        }
      },
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : kSaberPressDuration,
        curve: kSaberAnimCurve,
        child: widget.onTap == null
            ? widget.child
            : GestureDetector(
                behavior: .opaque,
                onTap: widget.onTap,
                child: widget.child,
              ),
      ),
    );
  }
}
