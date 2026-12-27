import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/editor/writing_strip.dart';
import 'package:saber/components/toolbar/pen_feel_dialog.dart';
import 'package:saber/components/toolbar/stylus_calibration_dialog.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/_tool.dart';
import 'package:saber/data/tools/eraser.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/pen.dart';

/// Overlay only. The paper must not move as the pen touches it.
class FocusWriting extends StatefulWidget {
  const new({
    super.key,
    required this.position,
    required this.writeEnlarged,
    required this.studio,
    required this.partial,
    required this.recording,
    required this.playing,
    required this.tool,
    required this.choose,
    required this.undo,
    required this.redo,
    required this.exit,
    required this.scratchpad,
    required this.scratchpadOpen,
    required this.page,
    required this.pages,
  });

  final ValueNotifier<Offset?> position;
  final ValueChanged<String> studio;
  final bool partial;
  final bool recording;
  final bool playing;
  final void Function(PointerEvent, Offset) writeEnlarged;
  final Tool tool;
  final ValueChanged<Tool> choose;
  final VoidCallback? undo;
  final VoidCallback? redo;
  final VoidCallback exit;
  final VoidCallback scratchpad;
  final bool scratchpadOpen;
  final String page;
  final VoidCallback pages;

  @override
  State<FocusWriting> createState() => _FocusWritingState();
}

class _FocusWritingState extends State<FocusWriting> {
  var _writing = false;
  var _tucked = false;
  var _bottom = false;
  var _strip = false;
  var _pure = false;
  var _intro = false;
  Timer? _welcome;
  Timer? _restore;
  double? _dragX;
  double? _dragY;
  final _paletteKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    widget.position.addListener(_handlePen);
    if (!stows.focusCalibratedIntro.value && stows.stylusCalibration.value.isEmpty) {
      _intro = true;
      stows.focusCalibratedIntro.value = true;
      _welcome = Timer(const Duration(seconds: 7), () {
        if (mounted) setState(() => _intro = false);
      });
    }
  }

  void _handlePen() {
    if (widget.position.value != null) {
      _restore?.cancel();
      if (!_writing) setState(() => _writing = true);
    } else {
      _restore?.cancel();
      _restore = Timer(const Duration(milliseconds: 550), () {
        if (mounted) setState(() {
          _writing = false;
          _intro = false;
          if (_pure) _tucked = true;
        });
      });
    }
  }

  @override
  void dispose() {
    widget.position.removeListener(_handlePen);
    _welcome?.cancel();
    _restore?.cancel();
    super.dispose();
  }

  Future<void> _configure(bool calibrate) async {
    final applied = await showDialog<bool>(
      context: context,
      builder: (_) => calibrate
          ? const StylusCalibrationDialog()
          : PenFeelDialog(pen: Pen.currentPen),
    );
    if (!mounted) return;
    if (calibrate && applied == true) widget.choose(Pen.fountainPen());
    setState(() {});
  }

  void _color(Color color) {
    final pen = Pen.currentPen;
    pen.color = color;
    if (pen.toolId == .fountainPen) {
      stows.lastFountainPenColor.value = color.toARGB32();
    } else {
      stows.lastBallpointPenColor.value = color.toARGB32();
    }
    widget.choose(pen);
  }

  Widget _panel(BuildContext context, bool compact) {
    final cs = ColorScheme.of(context);
    final pen = Pen.currentPen;
    final active = widget.tool == pen;
    final left = stows.focusLeftHanded.value;
    Widget button(String label, IconData icon, VoidCallback? tap, {bool selected = false}) {
      return IconButton(
        tooltip: label,
        onPressed: tap,
        style: IconButton.styleFrom(
          backgroundColor: selected ? cs.primaryContainer : null,
          foregroundColor: selected ? cs.primary : cs.onSurface,
          shape: const RoundedRectangleBorder(borderRadius: .all(.circular(12))),
        ),
        icon: Icon(icon, size: 20),
      );
    }
    final divider = SizedBox(
      height: 20, child: VerticalDivider(width: 12, color: cs.outlineVariant),
    );
    final palette = <Widget>[
      button('书写笔', Icons.edit_rounded,
        () {
          if (active) {
            _configure(false);
          } else {
            widget.choose(pen);
          }
        }, selected: active),
      button('荧光笔', Icons.border_color_rounded,
        () => widget.choose(Highlighter.currentHighlighter), selected: widget.tool is Highlighter),
      button(widget.partial ? '局部橡皮' : '橡皮', widget.partial ? Icons.remove_circle_outline : Icons.auto_fix_normal_rounded,
        () => widget.choose(widget.tool is Eraser ? pen : Eraser()), selected: widget.tool is Eraser),
      divider,
      for (final (color, label) in const [
        (Colors.black, '墨黑'), (Color(0xFF1967C9), '深蓝'), (Color(0xFFC8473D), '朱红'),
      ])
        IconButton(
          tooltip: label,
          onPressed: () => _color(color),
          icon: Container(
            width: 24, height: 24,
            alignment: .center,
            decoration: BoxDecoration(
              color: color, shape: .circle,
              border: Border.all(color: cs.onSurface.withValues(alpha: 0.18)),
            ),
            child: active && pen.color.toARGB32() == color.toARGB32()
                ? const Icon(Icons.check_rounded, size: 16, color: Colors.white) : null,
          ),
        ),
      divider,
      button('撤销', Icons.undo_rounded, widget.undo),
      button('重做', Icons.redo_rounded, widget.redo),
      button('放大书写', Icons.drive_file_rename_outline, () => setState(() {
        _strip = !_strip;
        _bottom = false;
      }), selected: _strip),
      if (!compact)
        button('随笔放大镜', Icons.zoom_in_rounded, () => setState(() {
          _strip = false;
          stows.focusMagnifier.value = !stows.focusMagnifier.value;
        }), selected: !_strip && stows.focusMagnifier.value),
      if (!compact)
        button('页边草稿', Icons.draw_outlined, widget.scratchpad, selected: widget.scratchpadOpen),
      PopupMenuButton<String>(
        tooltip: '书写选项',
        icon: const Icon(Icons.tune_rounded, size: 20),
        onSelected: (choice) {
          switch (choice) {
            case 'pure':
              setState(() {
                _pure = !_pure;
                _tucked = _pure;
                _intro = false;
              });
            case 'prediction':
              setState(() => stows.focusPrediction.value = !stows.focusPrediction.value);
            case 'layers':
            case 'links':
            case 'audio':
            case 'clip':
            case 'erase':
              widget.studio(choice);
            case 'calibrate':
              _configure(true);
            case 'pen':
              _configure(false);
            case 'hand':
              setState(() {
                _dragX = null;
                stows.focusLeftHanded.value = !left;
              });
            case 'zoom':
              setState(() {
                _strip = false;
                stows.focusMagnifier.value = !stows.focusMagnifier.value;
              });
            case 'pages':
              widget.pages();
            case 'draft':
              widget.scratchpad();
            case 'hide':
              setState(() => _tucked = true);
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(value: 'erase', child: Text(widget.partial ? '切换为整笔橡皮' : '切换为局部橡皮')),
          const PopupMenuItem(value: 'layers', child: Text('手写图层')),
          const PopupMenuItem(value: 'links', child: Text('跨页关联')),
          const PopupMenuItem(value: 'clip', child: Text('摘录错题与 AI 整理')),
          const PopupMenuItem(value: 'audio', child: Text('课堂录音与回放')),
          const PopupMenuItem(value: 'calibrate', child: Text('校准钢笔压感')),
          const PopupMenuItem(value: 'pen', child: Text('笔感与防抖')),
          PopupMenuItem(value: 'prediction', child: Text(stows.focusPrediction.value ? '关闭笔迹预测' : '开启笔迹预测')),
          PopupMenuItem(value: 'pure', child: Text(_pure ? '退出纯净模式' : '纯净模式 · 点边缘唤回')),
          if (compact) PopupMenuItem(value: 'pages', child: Text('页面 · ${widget.page}')),
          PopupMenuItem(value: 'hand', child: Text(left ? '改用右手布局' : '改用左手布局')),
          if (compact) PopupMenuItem(value: 'zoom',
            child: Text(stows.focusMagnifier.value ? '关闭放大镜' : '随笔放大镜')),
          if (compact) const PopupMenuItem(value: 'draft', child: Text('页边草稿')),
          const PopupMenuItem(value: 'hide', child: Text('收起笔具')),
        ],
      ),
    ];
    return Material(
      key: const ValueKey('focus-tools'),
      elevation: 5,
      shadowColor: Colors.black.withValues(alpha: 0.23),
      color: cs.surface,
      shape: RoundedRectangleBorder(
        borderRadius: const .all(.circular(18)),
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
      ),
      clipBehavior: .antiAlias,
      child: Padding(
        padding: const .all(4),
        child: Row(
          mainAxisSize: .min,
          children: [
            SizedBox(
              width: 28, height: 44,
              child: Icon(Icons.drag_indicator_rounded, color: cs.outline, size: 18),
            ),
            button('退出专注书写', Icons.close_rounded, widget.exit),
            if (!compact)
              TextButton(
                onPressed: widget.pages,
                child: Text(widget.page, maxLines: 1),
              ),
            divider,
            Flexible(
              child: SingleChildScrollView(
                scrollDirection: .horizontal,
                child: Row(
                  mainAxisSize: .min,
                  children: left ? palette.reversed.toList() : palette,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final left = stows.focusLeftHanded.value;
    return Stack(
      children: [
        if (!widget.scratchpadOpen && !_strip && !_writing && !_pure)
          Positioned(
            right: left ? null : 6, left: left ? 6 : null, top: 100, bottom: 84,
            child: Center(child: GestureDetector(
              behavior: .opaque,
              onTap: widget.scratchpad,
              onHorizontalDragEnd: (details) => widget.scratchpad(),
              child: SizedBox(width: 22, height: 88,
                child: Center(child: Container(width: 4, height: 42,
                  decoration: BoxDecoration(
                    color: ColorScheme.of(context).onSurfaceVariant.withValues(alpha: 0.34),
                    borderRadius: const .all(.circular(4)),
                  )))),
            )),
          ),
        if (_intro && !_writing && !_strip)
          Positioned(left: 0, right: 0, bottom: 26, child: Center(
            child: FilledButton.tonalIcon(
              icon: const Icon(Icons.gesture, size: 18),
              label: const Text('首次试写 · 匹配我的笔感'),
              onPressed: () {
                setState(() => _intro = false);
                _configure(true);
              },
            ),
          )),
        if (_strip)
          Positioned.fill(child: SafeArea(
            child: WritingStrip(
              write: widget.writeEnlarged,
              position: widget.position,
              close: () => setState(() => _strip = false),
            ),
          )),
        if (!_strip && stows.focusMagnifier.value)
          Positioned.fill(
            child: IgnorePointer(
              child: LayoutBuilder(builder: (context, bounds) {
                return ValueListenableBuilder(
                  valueListenable: widget.position,
                  builder: (innerContext, pen, _) {
                    if (pen == null || bounds.maxHeight < 160 || bounds.maxWidth < 260) {
                      return const SizedBox.shrink();
                    }
                    final box = context.findRenderObject()! as RenderBox;
                    final tip = box.globalToLocal(pen);
                    final center = Offset(
                      (tip.dx + (left ? 54 : -54)).clamp(117.0, bounds.maxWidth - 117),
                      (tip.dy < 145 ? tip.dy + 92 : tip.dy - 92)
                          .clamp(54.0, bounds.maxHeight - 54),
                    );
                    return Stack(children: [
                      Positioned(
                        left: center.dx - 108, top: center.dy - 44,
                        child: RawMagnifier(
                          key: const ValueKey('focus-lens'),
                          size: const Size(216, 88),
                          focalPointOffset: tip - center,
                          magnificationScale: 2,
                          decoration: MagnifierDecoration(
                            shape: RoundedRectangleBorder(
                              side: BorderSide(color: ColorScheme.of(context).primary, width: 1.5),
                              borderRadius: const .all(.circular(18)),
                            ),
                          ),
                        ),
                      ),
                    ]);
                  },
                );
              }),
            ),
          ),
        if (_pure && _tucked)
          Positioned(
            top: 0, left: 0, right: 0, height: 42,
            child: Listener(
              behavior: .translucent,
              onPointerUp: (event) {
                if (event.kind == .touch && !_writing) setState(() => _tucked = false);
              },
            ),
          )
        else SafeArea(
          child: LayoutBuilder(builder: (context, bounds) {
            final dock = Alignment(
              _dragX ?? (left ? -0.75 : 0.75),
              _strip ? -1 : _dragY ?? (_bottom ? 1 : -1),
            );
            return Align(
              alignment: dock,
              child: Padding(
                padding: const .all(10),
                child: IgnorePointer(
                  ignoring: _writing,
                  child: AnimatedOpacity(
                    opacity: _writing ? 0 : 1,
                    duration: const Duration(milliseconds: 115),
                    child: GestureDetector(
                      key: _paletteKey,
                      behavior: .opaque,
                      onPanUpdate: (event) {
                        final palette = _paletteKey.currentContext?.size;
                        if (palette == null) return;
                        setState(() {
                          _dragX = ((_dragX ?? dock.x) + 2 * event.delta.dx /
                              math.max(1, bounds.maxWidth - palette.width - 20)).clamp(-1.0, 1.0);
                          _dragY = ((_dragY ?? dock.y) + 2 * event.delta.dy /
                              math.max(1, bounds.maxHeight - palette.height - 20)).clamp(-1.0, 1.0);
                        });
                      },
                      onPanEnd: (_) => setState(() {
                        _bottom = (_dragY ?? dock.y) > 0;
                        _dragY = null;
                      }),
                      child: _tucked
                          ? FloatingActionButton.small(
                              tooltip: '显示笔具',
                              onPressed: () => setState(() => _tucked = false),
                              child: const Icon(Icons.edit_outlined),
                            )
                          : _panel(context, bounds.maxWidth < 790),
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
        if (widget.recording || widget.playing)
          Positioned(
            left: 14, top: 80,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: widget.recording ? const Color(0xffa33131) : null),
              icon: const Icon(Icons.stop_rounded, size: 18),
              onPressed: () => widget.studio('stop'),
              label: Text(widget.recording ? '录音中 · 停止' : '回放中 · 点笔迹定位 · 停止'),
            ),
          ),
      ],
    );
  }
}
