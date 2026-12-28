import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/editor/writing_strip.dart';
import 'package:saber/components/toolbar/pen_feel_dialog.dart';
import 'package:saber/components/toolbar/stylus_calibration_dialog.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/_tool.dart';
import 'package:saber/data/tools/eraser.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/ink_profiles.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pencil.dart';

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
    this.onPractice,
    this.onDockChanged,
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
  final VoidCallback? onPractice;
  final VoidCallback? onDockChanged;

  @override
  State<FocusWriting> createState() => _FocusWritingState();
}

class _FocusWritingState extends State<FocusWriting> {
  var _writing = false;
  var _tucked = false;
  var _bottom = false;
  var _strip = false;
  late var _pure = stows.hideWritingBar.value;
  Timer? _restore;
  double? _dragX;
  double? _dragY;
  final _paletteKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    final dock = InkDock.current;
    _dragX = dock.x;
    _bottom = dock.bottom;
    widget.position.addListener(_handlePen);
  }

  @override
  void didUpdateWidget(FocusWriting oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.tool;
    if (previous is Pen && previous is! Highlighter && previous.toolId != .shapePen) {
      _lastInk = previous;
    }
    if (widget.position != oldWidget.position) {
      oldWidget.position.removeListener(_handlePen);
      widget.position.addListener(_handlePen);
    }
  }

  void _handlePen() {
    if (widget.position.value != null) {
      _restore?.cancel();
      if (!_writing) setState(() => _writing = true);
    } else {
      _restore?.cancel();
      _restore = Timer(const Duration(milliseconds: 180), () {
        if (mounted) setState(() {
          _writing = false;
          if (_pure && !_strip) _tucked = true;
        });
      });
    }
  }

  @override
  void dispose() {
    widget.position.removeListener(_handlePen);
    _restore?.cancel();
    super.dispose();
  }

  Future<void> _configure(bool calibrate) async {
    final chosen = widget.tool;
    final pen = chosen is Pen && chosen.toolId != .shapePen
        ? chosen : Pen.currentPen;
    if (!calibrate && (pen is Highlighter || pen is Pencil)) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => AlertDialog(
            title: Text(pen is Pencil ? '自动铅笔' : '荧光笔'),
            content: SizedBox(
              width: 320,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(children: [
                    const Text('笔宽'),
                    Expanded(child: Slider(
                      value: pen.options.size.clamp(pen.sizeMin, pen.sizeMax),
                      min: pen.sizeMin,
                      max: pen.sizeMax,
                      divisions: pen.sizeStepsBetweenMinAndMax,
                      onChanged: (value) {
                        update(() => pen.options.size = value);
                        InkProfiles.remember(pen);
                      },
                    )),
                    Text(pen.options.size.toStringAsFixed(0)),
                  ]),
                  if (pen is Highlighter)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('自动拉直'),
                      value: stows.straightHighlighter.value,
                      onChanged: (value) => update(() => stows.straightHighlighter.value = value),
                    ),
                ],
              ),
            ),
            actions: [
              FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('完成')),
            ],
          ),
        ),
      );
      return;
    }
    final applied = await showDialog<bool>(
      context: context,
      builder: (_) => calibrate
          ? const StylusCalibrationDialog()
          : PenFeelDialog(pen: pen),
    );
    if (!mounted) return;
    if (calibrate && applied == true) {
      final calibrated = Pen.fountainPen();
      InkProfiles.remember(calibrated);
      widget.choose(calibrated);
    }
    setState(() {});
  }

  final _penKey = GlobalKey();
  Pen? _lastInk;

  void _pickPen(String id) {
    final pen = InkProfiles.activate(id);
    widget.choose(pen);
  }

  Future<void> _openCase(String id) async {
    final box = _penKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final anchor = box.localToGlobal(box.size.center(Offset.zero));
    final choice = await showDialog<String>(
      context: context,
      barrierColor: Colors.transparent,
      useSafeArea: false,
      builder: (context) => _PenCase(anchor: anchor, active: id),
    );
    if (choice == null || !mounted || _writing) return;
    if (choice == 'tune') {
      await _configure(false);
    } else {
      _pickPen(choice);
    }
  }

  Widget _panel(BuildContext context, double width) {
    final colors = _Paper(context);
    final tool = widget.tool;
    final pen = tool is Pen && tool.toolId != .shapePen ? tool : null;
    final marker = pen is Highlighter;
    final writing = pen != null && !marker;
    final regular = pen == null || marker ? _lastInk ?? Pen.currentPen : pen;
    final id = InkProfiles.toolbarId(regular);
    final left = stows.focusLeftHanded.value;
    final divider = SizedBox(
      height: 20, child: VerticalDivider(width: 10, color: colors.line),
    );
    Widget button(String label, Widget icon, VoidCallback? tap, {
      bool selected = false, double extent = 48,
    }) => Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          onTap: tap,
          borderRadius: const .all(.circular(12)),
          child: SizedBox(
            width: extent, height: 48,
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: selected ? colors.mint : Colors.transparent,
                  borderRadius: const .all(.circular(11)),
                ),
                child: SizedBox(
                  width: extent - 8, height: 40,
                  child: Center(child: IconTheme(
                    data: IconThemeData(
                      size: 21,
                      color: tap == null ? colors.disabled : selected ? colors.green : colors.ink,
                    ),
                    child: icon,
                  )),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final swatches = marker
        ? const [(Color(0xFFFFEB3B), '柠檬黄'), (Color(0xFF65D9AC), '薄荷绿'), (Color(0xFFFF9AAB), '珊瑚粉')]
        : const [(Colors.black, '墨黑'), (Color(0xFF1967C9), '深蓝'), (Color(0xFFC8473D), '朱红')];
    final palette = <Widget>[
      KeyedSubtree(
        key: _penKey,
        child: button('笔盒',
          Row(mainAxisSize: .min, children: [
            _Nib(id: id, color: writing ? colors.green : colors.ink),
            const Icon(Icons.keyboard_arrow_down_rounded, size: 15),
          ]),
          () {
            if (writing) {
              _openCase(id);
            } else {
              widget.choose(regular);
            }
          },
          selected: writing,
          extent: 58,
        ),
      ),
      button('荧光笔', const Icon(Icons.border_color_outlined), () {
        if (marker) {
          _configure(false);
        } else {
          _pickPen('highlighter');
        }
      }, selected: marker),
      button(widget.partial ? '局部橡皮' : '橡皮',
        CustomPaint(
          size: const Size.square(22),
          painter: _EraserMark(tool is Eraser ? colors.green : colors.ink, widget.partial),
        ),
        () {
          if (tool is Eraser) {
            widget.studio('erase');
          } else {
            widget.choose(Eraser());
          }
        }, selected: tool is Eraser),
      divider,
      if (tool is Eraser)
        for (final partial in const [false, true])
          button(partial ? '局部擦除' : '整笔擦除',
            FittedBox(fit: .scaleDown, child: Text(partial ? '局部' : '整笔',
              style: TextStyle(color: partial == widget.partial ? colors.green : colors.ink,
                fontSize: 13, fontWeight: .w500))),
            () {
              if (partial != widget.partial) widget.studio('erase');
            }, selected: partial == widget.partial, extent: 72)
      else if (pen != null)
        for (final (color, label) in swatches)
          button(label,
            _InkDot(color: color, selected: pen.color.withAlpha(255) == color),
            () {
              InkProfiles.setColor(pen, color);
              widget.choose(pen);
            }),
      divider,
      button('撤销', const Icon(Icons.undo_rounded), widget.undo),
      button('重做', const Icon(Icons.redo_rounded), widget.redo),
    ];
    final more = SizedBox.square(
      dimension: 48,
      child: PopupMenuButton<String>(
        tooltip: '书写选项',
        color: colors.paper,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const .all(.circular(16)),
          side: BorderSide(color: colors.line),
        ),
        icon: Icon(Icons.tune_rounded, color: colors.ink, size: 21),
        onSelected: (choice) {
          switch (choice) {
            case 'pure':
              setState(() {
                _pure = !_pure;
                stows.hideWritingBar.value = _pure;
                _tucked = _pure;
              });
            case 'prediction':
              setState(() => stows.focusPrediction.value = !stows.focusPrediction.value);
            case 'paper':
            case 'gesture':
            case 'layers':
            case 'workshop':
            case 'links':
            case 'audio':
            case 'clip':
              widget.studio(choice);
            case 'calibrate':
              _configure(true);
            case 'pen':
              _configure(false);
            case 'hand':
              setState(() {
                _dragX = null;
                InkDock.save(null, _bottom);
                stows.focusLeftHanded.value = !left;
              });
            case 'strip':
              setState(() => _strip = !_strip);
            case 'zoom':
              setState(() {
                _strip = false;
                stows.focusMagnifier.value = !stows.focusMagnifier.value;
              });
            case 'pages':
              widget.pages();
            case 'practice':
              widget.onPractice?.call();
            case 'draft':
              widget.scratchpad();
            case 'hide':
              setState(() => _tucked = true);
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(value: 'strip', child: Text(_strip ? '关闭放大书写' : '放大书写')),
          PopupMenuItem(value: 'zoom',
            child: Text(stows.focusMagnifier.value ? '关闭放大镜' : '随笔放大镜')),
          const PopupMenuItem(value: 'draft', child: Text('页边草稿')),
          if (widget.onPractice != null && width < 350)
            const PopupMenuItem(value: 'practice', child: Text('遮住重做')),
          const PopupMenuItem(value: 'paper', child: Text('书写画布')),
          const PopupMenuItem(value: 'gesture', child: Text('手写与手势')),
          const PopupMenuItem(value: 'workshop', child: Text('学习与纸张工具')),
          const PopupMenuDivider(),
          const PopupMenuItem(value: 'layers', child: Text('手写图层')),
          const PopupMenuItem(value: 'links', child: Text('跨页关联')),
          const PopupMenuItem(value: 'clip', child: Text('摘录错题与 AI 整理')),
          const PopupMenuItem(value: 'audio', child: Text('课堂录音与回放')),
          const PopupMenuDivider(),
          const PopupMenuItem(value: 'calibrate', child: Text('校准钢笔压感')),
          PopupMenuItem(value: 'pen', child: Text(pen is Highlighter || pen is Pencil ? '调节笔宽' : '笔感与防抖')),
          PopupMenuItem(value: 'prediction', child: Text(stows.focusPrediction.value ? '关闭笔迹预测' : '开启笔迹预测')),
          PopupMenuItem(value: 'pure', child: Text(_pure ? '抬笔后显示笔具' : '书写后保持隐藏')),
          PopupMenuItem(value: 'pages', child: Text('页面 · ${widget.page}')),
          PopupMenuItem(value: 'hand', child: Text(left ? '改用右手布局' : '改用左手布局')),
          const PopupMenuItem(value: 'hide', child: Text('收起笔具')),
        ],
      ),
    );
    final leading = <Widget>[
      if (width >= 360)
        SizedBox(
          width: 22, height: 48,
          child: Icon(Icons.drag_indicator_rounded, color: colors.disabled, size: 16),
        ),
      button('退出专注书写', const Icon(Icons.close_rounded, size: 20), widget.exit),
      if (widget.onPractice != null && width >= 350)
        if (width >= 680)
          button('遮住重做', FittedBox(fit: .scaleDown,
            child: Text('遮住重做', style: TextStyle(
              fontSize: 13, fontWeight: .w500, color: colors.green,
            ))), widget.onPractice, extent: 72)
        else
          button('遮住重做', const Icon(Icons.visibility_off_outlined), widget.onPractice),
      divider,
    ];
    return DecoratedBox(
      decoration: colors.surface(12),
      child: Material(
        key: const ValueKey('focus-tools'),
        color: colors.paper,
        shape: RoundedRectangleBorder(
          borderRadius: const .all(.circular(16)),
          side: BorderSide(color: colors.line),
        ),
        clipBehavior: .antiAlias,
        child: Padding(
          padding: const .all(4),
          child: Row(
            mainAxisSize: .min,
            children: [
              if (!left) ...leading else more,
              Flexible(
                child: SingleChildScrollView(
                  reverse: left,
                  scrollDirection: .horizontal,
                  child: Row(
                    mainAxisSize: .min,
                    children: left ? palette.reversed.toList() : palette,
                  ),
                ),
              ),
              if (left) ...leading.reversed else more,
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final left = stows.focusLeftHanded.value;
    return Stack(
      children: [
        if (!widget.scratchpadOpen && !_strip && !_writing && !_tucked)
          Positioned(
            right: left ? null : 6, left: left ? 6 : null, top: 100, bottom: 84,
            child: Center(child: GestureDetector(
              // Only a finger opens the margin handle. Let the stylus start
              // a stroke right underneath it, even before the first frame.
              behavior: .translucent,
              supportedDevices: const {PointerDeviceKind.touch, PointerDeviceKind.mouse},
              onTap: widget.scratchpad,
              onHorizontalDragEnd: (details) => widget.scratchpad(),
              child: IgnorePointer(child: SizedBox(width: 36, height: 88,
                child: Center(child: Container(width: 4, height: 42,
                  decoration: BoxDecoration(
                    color: ColorScheme.of(context).onSurfaceVariant.withValues(alpha: 0.34),
                    borderRadius: const .all(.circular(4)),
                  ))))),
            )),
          ),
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
        if (!_tucked && !_writing && (_dragX ?? 0).abs() < 0.3 &&
            MediaQuery.sizeOf(context).width >= 860)
          Positioned(
            right: left ? null : 18, left: left ? 18 : null,
            top: _bottom && !_strip ? null : 6, bottom: _bottom && !_strip ? 6 : null,
            child: TextButton(
              onPressed: widget.pages,
              style: TextButton.styleFrom(
                foregroundColor: ColorScheme.of(context).onSurfaceVariant,
              ),
              child: Text(widget.page, style: const TextStyle(fontSize: 13)),
            ),
          ),
        if (_pure && _tucked)
          Positioned(
            top: _bottom ? null : 0, bottom: _bottom ? 0 : null, left: 0, right: 0,
            child: Center(child: Semantics(
              button: true, label: '显示笔具',
              child: GestureDetector(
                key: const ValueKey('focus-reveal'),
                behavior: .translucent,
                supportedDevices: const {PointerDeviceKind.touch, PointerDeviceKind.mouse},
                onTap: () { if (!_writing) setState(() => _tucked = false); },
                child: IgnorePointer(child: SizedBox(
                  width: 152, height: 46,
                  child: Center(child: Container(
                    width: 48, height: 4,
                    decoration: BoxDecoration(
                      borderRadius: const .all(.circular(3)),
                      color: ColorScheme.of(context).onSurface.withValues(alpha: 0.27),
                    ),
                  )),
                )),
              ),
            )),
          )
        else SafeArea(
          child: LayoutBuilder(builder: (context, bounds) {
            final dock = Alignment(
              _dragX ?? 0,
              _strip ? -1 : _dragY ?? (_bottom ? 1 : -1),
            );
            return Align(
              alignment: dock,
              child: Padding(
                padding: const .symmetric(horizontal: 10, vertical: 4),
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
                        if (!_strip) _bottom = (_dragY ?? dock.y) > 0;
                        InkDock.save(_dragX, _bottom);
                        widget.onDockChanged?.call();
                        _dragY = null;
                      }),
                      child: _tucked
                          ? FloatingActionButton.small(
                              tooltip: '显示笔具',
                              onPressed: () => setState(() => _tucked = false),
                              child: const Icon(Icons.edit_outlined),
                            )
                          : _panel(context, bounds.maxWidth),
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

class _Paper {
  new(BuildContext context) : dark = Theme.brightnessOf(context) == .dark;
  final bool dark;
  Color get paper => dark ? const Color(0xFF242927) : Colors.white;
  Color get ink => dark ? const Color(0xFFE3E9E6) : const Color(0xFF353B3A);
  Color get disabled => dark ? const Color(0xFF67716C) : const Color(0xFFB2BCB7);
  Color get green => dark ? const Color(0xFFADE1CA) : const Color(0xFF246958);
  Color get mint => dark ? const Color(0xFF274A40) : const Color(0xFFE3F3EB);
  Color get line => dark ? const Color(0xFF3C4440) : const Color(0xFFE6EAE8);

  BoxDecoration surface(double radius) => BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    boxShadow: const [
      BoxShadow(color: Color(0x0E172B23), blurRadius: 18, offset: Offset(0, 4)),
      BoxShadow(color: Color(0x09172B23), blurRadius: 4, offset: Offset(0, 1)),
    ],
  );
}

class _InkDot extends StatelessWidget {
  const new({required this.color, required this.selected});
  final Color color;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final palette = _Paper(context);
    return Semantics(
      selected: selected,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: .circle,
          border: Border.all(
            width: 1.5,
            color: selected
                ? (palette.dark ? palette.ink : palette.green) : Colors.transparent,
          ),
        ),
        child: Padding(
          padding: const .all(3),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color, shape: .circle,
              border: Border.all(color: palette.ink.withValues(alpha: 0.17)),
            ),
            child: const SizedBox.square(dimension: 17),
          ),
        ),
      ),
    );
  }
}

class _PenCase extends StatelessWidget {
  const new({required this.anchor, required this.active});
  final Offset anchor;
  final String active;

  @override
  Widget build(BuildContext context) {
    final colors = _Paper(context);
    final media = MediaQuery.of(context);
    final width = math.min(330.0, media.size.width - media.padding.horizontal - 24);
    final left = (anchor.dx - width / 2).clamp(
      media.padding.left + 12,
      math.max(media.padding.left + 12, media.size.width - media.padding.right - width - 12),
    ).toDouble();
    final above = anchor.dy > media.size.height / 2;
    final maxHeight = math.max(60.0, (above
        ? anchor.dy - media.padding.top
        : media.size.height - media.padding.bottom - anchor.dy) - 48);
    return Stack(children: [
      Positioned(
        left: left,
        top: above ? null : anchor.dy + 36,
        bottom: above ? media.size.height - anchor.dy + 36 : null,
        width: width,
        child: DecoratedBox(
          decoration: colors.surface(20),
          child: Material(
            color: colors.paper,
            shape: RoundedRectangleBorder(
              borderRadius: const .all(.circular(20)),
              side: BorderSide(color: colors.line),
            ),
            clipBehavior: .antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: SingleChildScrollView(
                padding: const .all(10),
                child: Column(
                  mainAxisSize: .min,
                  children: [
                    for (final row in const [0, 3])
                      Row(
                        children: [
                          for (final item in InkProfiles.tools.skip(row).take(3))
                            Expanded(child: _option(context, item.id, item.name, colors)),
                        ],
                      ),
                    Divider(height: 12, color: colors.line),
                    TextButton.icon(
                      onPressed: () => Navigator.pop(context, 'tune'),
                      icon: const Icon(Icons.tune_rounded, size: 18),
                      style: TextButton.styleFrom(
                        foregroundColor: colors.green,
                        minimumSize: const Size.fromHeight(48),
                      ),
                      label: Text(active == 'pencil' ? '调节笔宽' : '笔宽与笔感'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _option(BuildContext context, String id, String name, _Paper colors) {
    final chosen = active == id;
    return Padding(
      padding: const .all(2),
      child: Semantics(
        selected: chosen,
        button: true,
        child: Material(
          color: chosen ? colors.mint : Colors.transparent,
          borderRadius: const .all(.circular(13)),
          clipBehavior: .antiAlias,
          child: InkWell(
            key: ValueKey('ink-$id'),
            onTap: () => Navigator.pop(context, id),
            child: SizedBox(
              height: 88,
              child: Column(
                mainAxisAlignment: .center,
                children: [
                  _Nib(id: id, color: chosen ? colors.green : colors.ink, large: true),
                  const SizedBox(height: 6),
                  SizedBox(height: 22, child: FittedBox(
                    fit: .scaleDown,
                    child: Text(name, style: TextStyle(
                      fontSize: 13, fontWeight: chosen ? .w600 : .w500,
                      color: chosen ? colors.green : colors.ink,
                    )),
                  )),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Nib extends StatelessWidget {
  const new({required this.id, required this.color, this.large = false});
  final String id;
  final Color color;
  final bool large;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(large ? 46 : 25),
    painter: _NibPainter(id, color, large),
  );
}

class _NibPainter extends CustomPainter {
  const new(this.id, this.ink, this.large);
  final String id;
  final Color ink;
  final bool large;

  @override
  void paint(Canvas canvas, Size size) {
    final width = switch (id) {
      'pencil' => 6.2,
      'rapid' => 7.8,
      'signature' => 11.0,
      'highlighter' => 15.0,
      _ => 9.2,
    };
    final half = width / 2;
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.width / 46);
    canvas.rotate(large ? 0.42 : 0.70);
    final line = Paint()
      ..color = ink
      ..style = .stroke
      ..strokeJoin = .round
      ..strokeCap = .round
      ..strokeWidth = large ? 1.25 : 2.8;
    final body = Rect.fromLTRB(-half, -20, half, 5);
    final sleeve = RRect.fromRectAndRadius(body, const Radius.circular(2.2));
    if (large) {
      canvas.drawRRect(sleeve, Paint()..shader = LinearGradient(
        colors: [
          ink.withValues(alpha: 0.28), ink.withValues(alpha: 0.03),
          ink.withValues(alpha: 0.12), ink.withValues(alpha: 0.42),
        ],
        stops: const [0, 0.32, 0.68, 1],
      ).createShader(body));
    }
    canvas.drawRRect(sleeve, line);
    void band(double y) => canvas.drawLine(Offset(-half, y), Offset(half, y), line);
    band(-13);
    if (id == 'rapid' || id == 'pencil') {
      band(1);
      if (large) band(-2);
    }
    final tip = Path()..moveTo(-half * 0.8, 5);
    switch (id) {
      case 'fountain':
        tip..lineTo(-6, 10)..lineTo(0, 21)..lineTo(6, 10);
        canvas.drawLine(const Offset(0, 11), const Offset(0, 20), line);
        canvas.drawCircle(const Offset(0, 10), large ? 1.55 : 1.35, Paint()..color = ink);
      case 'highlighter':
        tip..lineTo(-5, 10)..lineTo(-5, 20)..lineTo(5, 15)..lineTo(5, 10);
        canvas.drawPath(Path()..moveTo(-5, 11)..lineTo(-5, 20)
            ..lineTo(5, 15)..lineTo(5, 11)..close(), Paint()..color = const Color(0xFFE7D267));
      case 'pencil':
        tip..lineTo(-1.8, 14)..lineTo(1.8, 14);
        canvas.drawLine(const Offset(0, 15), const Offset(0, 21), line);
        canvas.drawLine(const Offset(0, -21), const Offset(0, -23), line);
      case 'signature':
        tip..lineTo(-3.2, 14)..lineTo(0, 20)..lineTo(3.2, 14);
      default:
        tip..lineTo(-1, 16)..lineTo(1, 16);
        canvas.drawLine(const Offset(0, 16), const Offset(0, 20), line);
    }
    tip..lineTo(half * 0.8, 5)..close();
    canvas.drawPath(tip, line);
    if (large && id != 'highlighter') {
      canvas.drawPath(Path()..moveTo(half, -17)..relativeLineTo(2.7, 0)
          ..relativeLineTo(0, 12), line);
    }
  }

  @override
  bool shouldRepaint(covariant _NibPainter oldDelegate) =>
      id != oldDelegate.id || ink != oldDelegate.ink || large != oldDelegate.large;
}

class _EraserMark extends CustomPainter {
  const new(this.color, this.partial);
  final Color color;
  final bool partial;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = .stroke
      ..strokeWidth = 1.65
      ..strokeCap = .round
      ..strokeJoin = .round
      ..color = color;
    canvas.drawPath(Path()..moveTo(2, 13)..lineTo(12, 3)..quadraticBezierTo(13, 2, 14, 3)
        ..lineTo(19, 8)..quadraticBezierTo(20, 9, 19, 10)..lineTo(10, 19)
        ..lineTo(7, 19)..lineTo(2, 14)..close(), paint);
    canvas.drawLine(const Offset(7, 8), const Offset(14, 15), paint);
    if (partial) {
      canvas.drawLine(const Offset(15, 19), const Offset(16, 19), paint);
      canvas.drawLine(const Offset(19, 19), const Offset(20, 19), paint);
    } else {
      canvas.drawLine(const Offset(10, 19), const Offset(20, 19), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _EraserMark oldDelegate) =>
      color != oldDelegate.color || partial != oldDelegate.partial;
}
