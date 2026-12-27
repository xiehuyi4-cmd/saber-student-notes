import 'dart:async';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/hud/canvas_gesture_lock_btn.dart';
import 'package:saber/components/canvas/hud/canvas_zoom_indicator.dart';
import 'package:saber/data/extensions/matrix4_extensions.dart';
import 'package:saber/i18n/strings.g.dart';

class CanvasHud extends HookWidget {
  const new({
    super.key,
    required this.transformationController,
    required this.zoomLock,
    required this.setZoomLock,
    required this.resetZoom,
    required this.singleFingerPanLock,
    required this.setSingleFingerPanLock,
    required this.axisAlignedPanLock,
    required this.setAxisAlignedPanLock,
  });

  final TransformationController transformationController;
  final bool zoomLock;
  final ValueChanged<bool> setZoomLock;
  final VoidCallback? resetZoom;
  final bool singleFingerPanLock;
  final ValueChanged<bool> setSingleFingerPanLock;
  final bool axisAlignedPanLock;
  final ValueChanged<bool> setAxisAlignedPanLock;

  @override
  Widget build(BuildContext context) {
    final visible = useState(false);
    final expanded = useState(false);
    final hideTimer = useRef<Timer?>(null);
    useEffect(() => () => hideTimer.value?.cancel(), const []);
    final hasLock = zoomLock || singleFingerPanLock || axisAlignedPanLock;
    final scheme = ColorScheme.of(context);

    void reveal() {
      visible.value = true;
      hideTimer.value?.cancel();
      hideTimer.value = Timer(
        Duration(milliseconds: expanded.value ? 4400 : 1750),
        () {
          expanded.value = false;
          visible.value = false;
        },
      );
    }

    useOnListenableChange(transformationController, reveal);
    final showing = visible.value || hasLock;
    return Align(
      alignment: .topRight,
      child: Padding(
        padding: const .all(12),
        child: IgnorePointer(
          ignoring: !showing,
          child: AnimatedOpacity(
            opacity: showing ? 1 : 0,
            duration: const Duration(milliseconds: 160),
            child: Material(
              color: scheme.surface.withValues(alpha: 0.96),
              borderRadius: const .all(.circular(12)),
              elevation: 2,
              shadowColor: const Color(0x330D1C23),
              child: SingleChildScrollView(
                scrollDirection: .horizontal,
                reverse: true,
                child: Row(
                  mainAxisSize: .min,
                  children: [
                    if (expanded.value) ...[
                      CanvasGestureLockBtn(
                      lock: zoomLock,
                      setLock: setZoomLock,
                      icon: zoomLock ? Icons.lock : Icons.lock_open,
                      tooltip: zoomLock
                          ? t.editor.hud.unlockZoom
                          : t.editor.hud.lockZoom,
                    ),
                    CanvasGestureLockBtn(
                      lock: singleFingerPanLock,
                      setLock: setSingleFingerPanLock,
                      icon: singleFingerPanLock ? Icons.pinch : Icons.swipe_up,
                      tooltip: singleFingerPanLock
                          ? t.editor.hud.unlockSingleFingerPan
                          : t.editor.hud.lockSingleFingerPan,
                    ),
                    CanvasGestureLockBtn(
                      lock: axisAlignedPanLock,
                      setLock: setAxisAlignedPanLock,
                      tooltip: axisAlignedPanLock
                          ? t.editor.hud.unlockAxisAlignedPan
                          : t.editor.hud.lockAxisAlignedPan,
                      child: AnimatedRotation(
                        duration: const Duration(milliseconds: 200),
                        turns: axisAlignedPanLock ? 0 : 1 / 8,
                        child: const Icon(Symbols.drag_pan),
                      ),
                    ),
                    ],
                    if (visible.value)
                      AnimatedBuilder(
                        animation: transformationController,
                        builder: (context, _) => CanvasZoomIndicator(
                          scale: transformationController.value.approxScale,
                          resetZoom: resetZoom,
                        ),
                      ),
                    IconButton(
                      tooltip: '缩放与移动锁定',
                      iconSize: 18,
                      color: hasLock ? scheme.primary : scheme.onSurfaceVariant,
                      onPressed: () {
                        expanded.value = !expanded.value;
                        reveal();
                      },
                      icon: Icon(expanded.value
                          ? Icons.close_rounded
                          : hasLock ? Icons.lock_outline_rounded : Icons.tune_rounded),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
