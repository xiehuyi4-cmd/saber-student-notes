import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/adaptive_icon.dart';
import 'package:saber/i18n/strings.g.dart';

class SelectionBar extends StatelessWidget {
  final VoidCallback duplicateSelection;
  final VoidCallback deleteSelection;
  final ValueChanged<double>? scaleSelection;
  final ValueChanged<Color>? setColor;
  final VoidCallback? recognizeSelection;

  static const quickColors = <Color>[
    Color(0xFF111111),
    Color(0xFFD32F2F),
    Color(0xFF1565C0),
    Color(0xFF2E7D32),
    Color(0xFF6A1B9A),
  ];

  const new({
    super.key,
    required this.duplicateSelection,
    required this.deleteSelection,
    this.scaleSelection,
    this.setColor,
    this.recognizeSelection,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Wrap(
      alignment: .center,
      crossAxisAlignment: .center,
      spacing: 2,
      runSpacing: 2,
      children: [
        if (recognizeSelection != null)
          IconButton(
            key: const ValueKey('selection-recognize-btn'),
            onPressed: recognizeSelection,
            style: TextButton.styleFrom(
              foregroundColor: colorScheme.primary,
              backgroundColor: Colors.transparent,
              shape: const CircleBorder(),
            ),
            tooltip: '识别手写文字与公式',
            icon: const Icon(Icons.auto_fix_high_outlined),
          ),
        IconButton(
          onPressed: duplicateSelection,
          style: TextButton.styleFrom(
            foregroundColor: colorScheme.secondary,
            backgroundColor: Colors.transparent,
            shape: const CircleBorder(),
          ),
          tooltip: t.editor.selectionBar.duplicate,
          icon: const AdaptiveIcon(
            icon: Icons.content_copy,
            cupertinoIcon: CupertinoIcons.doc_on_clipboard,
          ),
        ),
        if (scaleSelection != null) ...[
          IconButton(
            onPressed: () => scaleSelection!(0.85),
            style: TextButton.styleFrom(
              foregroundColor: colorScheme.secondary,
              backgroundColor: Colors.transparent,
              shape: const CircleBorder(),
            ),
            tooltip: '缩小选区',
            icon: const Icon(Icons.zoom_out),
          ),
          IconButton(
            onPressed: () => scaleSelection!(1.15),
            style: TextButton.styleFrom(
              foregroundColor: colorScheme.secondary,
              backgroundColor: Colors.transparent,
              shape: const CircleBorder(),
            ),
            tooltip: '放大选区',
            icon: const Icon(Icons.zoom_in),
          ),
        ],
        if (setColor != null)
          for (final color in quickColors)
            Tooltip(
              message: '一键改色',
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => setColor!(color),
                child: Padding(
                  padding: const .all(5),
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: color,
                      shape: .circle,
                      border: Border.all(
                        color: colorScheme.outlineVariant,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        IconButton(
          onPressed: deleteSelection,
          style: TextButton.styleFrom(
            foregroundColor: colorScheme.secondary,
            backgroundColor: Colors.transparent,
            shape: const CircleBorder(),
          ),
          tooltip: t.editor.selectionBar.delete,
          icon: const AdaptiveIcon(
            icon: Icons.delete,
            cupertinoIcon: CupertinoIcons.delete,
          ),
        ),
      ],
    );
  }
}
