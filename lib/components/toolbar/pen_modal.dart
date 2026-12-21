import 'package:flutter_svg/flutter_svg.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/toolbar/pen_feel_dialog.dart';
import 'package:saber/components/toolbar/size_picker.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/extensions/axis_extensions.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/memory_tape.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pencil.dart';
import 'package:saber/data/tools/shape_pen.dart';
import 'package:saber/i18n/strings.g.dart';

class PenModal<T extends Pen> extends StatefulWidget {
  const new({super.key, required this.getTool, required this.setTool});

  /// Gets the current/last-used tool of type [T],
  /// e.g. [Pen.currentPen] or [Highlighter.currentHighlighter].
  final T Function() getTool;

  /// Sets a pen to be the current pen.
  final void Function(Pen) setTool;

  @override
  State<PenModal<T>> createState() => _PenModalState<T>();
}

class _PenModalState<T extends Pen> extends State<PenModal<T>> {
  @override
  Widget build(BuildContext context) {
    final axis = stows.editorToolbarAlignment.value.axis.opposite;
    final pen = widget.getTool();

    return Flex(
      direction: axis,
      mainAxisAlignment: .center,
      spacing: 8,
      children: [
        SizePicker(axis: axis, pen: pen),

        if (pen is Highlighter) ...[
          ValueListenableBuilder<bool>(
            valueListenable: stows.straightHighlighter,
            builder: (context, straight, _) => FilterChip(
              key: const ValueKey('highlighter_straight_toggle'),
              visualDensity: .compact,
              selected: straight,
              label: const Text('自动拉直', style: TextStyle(fontSize: 12)),
              onSelected: (next) {
                stows.straightHighlighter.value = next;
                setState(() {});
              },
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: MemoryTape.isTapeModeEnabled,
            builder: (context, tapeEnabled, _) => FilterChip(
              key: const ValueKey('memory_tape_toggle'),
              visualDensity: .compact,
              avatar: Icon(
                tapeEnabled ? Icons.visibility_off_outlined : Icons.layers_outlined,
                size: 15,
              ),
              selected: tapeEnabled,
              label: const Text('记忆胶带', style: TextStyle(fontSize: 12)),
              onSelected: (next) {
                MemoryTape.isTapeModeEnabled.value = next;
                if (next) {
                  pen.color = MemoryTape.encodeTapeColor(pen.color);
                } else {
                  pen.color = MemoryTape.decodeNormalHighlighterColor(
                    pen.color,
                    Highlighter.alpha,
                  );
                }
                setState(() {});
              },
            ),
          ),
        ],

        if (pen is! Highlighter && pen is! Pencil) ...[
          _PenSelector(
            isSelected: Pen.currentPen.icon == Pen.fountainPenIcon,
            onPressed: () => setState(() {
              widget.setTool(Pen.fountainPen());
            }),
            tooltip: t.editor.pens.fountainPen,
            icon: SvgPicture.asset(
              'assets/images/scribble_fountain.svg',
              width: 32,
              height: 32 / 508 * 374,
              theme: SvgTheme(
                currentColor: Pen.currentPen.icon == Pen.fountainPenIcon
                    ? (Theme.brightnessOf(context) == .dark
                          ? const Color(0xFFEAE3D5)
                          : const Color(0xFF24221F))
                    : ColorScheme.of(context).onSurface.withValues(alpha: 0.72),
              ),
            ),
          ),
          _PenSelector(
            isSelected: Pen.currentPen.icon == Pen.ballpointPenIcon,
            onPressed: () => setState(() {
              widget.setTool(Pen.ballpointPen());
            }),
            tooltip: t.editor.pens.ballpointPen,
            icon: SvgPicture.asset(
              'assets/images/scribble_ballpoint.svg',
              width: 32,
              height: 32 / 508 * 374,
              theme: SvgTheme(
                currentColor: Pen.currentPen.icon == Pen.ballpointPenIcon
                    ? (Theme.brightnessOf(context) == .dark
                          ? const Color(0xFFEAE3D5)
                          : const Color(0xFF24221F))
                    : ColorScheme.of(context).onSurface.withValues(alpha: 0.72),
              ),
            ),
          ),
          _PenSelector(
            isSelected: Pen.currentPen.icon == ShapePen.shapePenIcon,
            onPressed: () => setState(() {
              widget.setTool(ShapePen());
            }),
            tooltip: t.editor.pens.shapePen,
            icon: const FaIcon(ShapePen.shapePenIcon),
          ),
          if (pen is! ShapePen)
            if (axis == .horizontal)
              Tooltip(
                message: '手写美化与笔锋设置',
                child: Material(
                  color: Theme.brightnessOf(context) == .dark
                      ? const Color(0xFF2E2A23)
                      : const Color(0xFFF3EAD9),
                  borderRadius: const .all(.circular(kSaberCardRadius)),
                  child: InkWell(
                    key: const ValueKey('pen_feel_open_button'),
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (_) => PenFeelDialog(pen: pen),
                    ),
                    borderRadius: const .all(.circular(kSaberCardRadius)),
                    child: Padding(
                      padding: const .symmetric(horizontal: 10, vertical: 7),
                      child: Row(
                        mainAxisSize: .min,
                        children: [
                          Icon(
                            Icons.auto_fix_high_outlined,
                            size: 16,
                            color: Theme.brightnessOf(context) == .dark
                                ? const Color(0xFFE5B47A)
                                : const Color(0xFF8C531E),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '笔锋美化',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: .w600,
                              color: Theme.brightnessOf(context) == .dark
                                  ? const Color(0xFFE5B47A)
                                  : const Color(0xFF8C531E),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            else
              IconButton(
                key: const ValueKey('pen_feel_open_button'),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => PenFeelDialog(pen: pen),
                ),
                tooltip: '手写美化与笔锋设置',
                icon: const Icon(Icons.auto_fix_high_outlined),
              ),
        ],
      ],
    );
  }
}

class const _PenSelector({
  required final bool isSelected,
  required final void Function() onPressed,
  required final String tooltip,
  required final Widget icon,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.brightnessOf(context) == .dark;
    final activeInk = isDark
        ? const Color(0xFFEAE3D5)
        : const Color(0xFF24221F);
    final idleInk = isDark
        ? const Color(0xFFB8B3AA)
        : const Color(0xFF4A4640);
    return IconButton(
      onPressed: onPressed,
      isSelected: isSelected,
      style: IconButton.styleFrom(
        foregroundColor: isSelected ? activeInk : idleInk,
        backgroundColor: isSelected
            ? activeInk.withValues(alpha: isDark ? 0.16 : 0.10)
            : Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: .all(.circular(10)),
        ),
      ),
      tooltip: tooltip,
      icon: icon,
    );
  }
}
