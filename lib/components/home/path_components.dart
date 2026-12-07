import 'package:material_ui/material_ui.dart';
import 'package:saber/data/constants.dart';

class PathComponents extends StatelessWidget {
  new(String? path, {super.key, required this.onPathComponentTap})
    : components = _splitPath(path);

  final List<String> components;
  final void Function(String? path) onPathComponentTap;

  @override
  Widget build(BuildContext context) {
    if (components.isEmpty) {
      return const SizedBox.shrink();
    }

    final colorScheme = ColorScheme.of(context);
    final separatorColor = colorScheme.onSurfaceVariant.withValues(alpha: 0.55);

    return Padding(
      padding: const .symmetric(horizontal: 24, vertical: 4),
      child: Wrap(
        spacing: 4,
        runSpacing: 6,
        crossAxisAlignment: .center,
        children: [
          _BreadcrumbPill(
            key: const ValueKey('breadcrumb-root'),
            label: '全部笔记',
            isCurrent: false,
            onTap: () => onPathComponentTap(null),
          ),
          for (var i = 0; i < components.length; i++) ...[
            Icon(
              Icons.chevron_right_rounded,
              size: 16,
              color: separatorColor,
            ),
            _BreadcrumbPill(
              label: components[i],
              isCurrent: i == components.length - 1,
              onTap: i == components.length - 1
                  ? null
                  : () {
                      final targetPath =
                          '/${components.sublist(0, i + 1).join('/')}';
                      onPathComponentTap(targetPath);
                    },
            ),
          ],
        ],
      ),
    );
  }

  static List<String> _splitPath(String? path) {
    return (path ?? '')
        .split(RegExp(r'[\\/]'))
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
  }
}

class _BreadcrumbPill extends StatelessWidget {
  const new({
    super.key,
    required this.label,
    required this.isCurrent,
    required this.onTap,
  });

  final String label;
  final bool isCurrent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final bgColor = isCurrent
        ? colorScheme.primaryContainer.withValues(alpha: 0.55)
        : colorScheme.surfaceContainerHigh.withValues(alpha: 0.65);
    final textStyle = TextStyle(
      fontSize: 13,
      fontWeight: isCurrent ? .w600 : .w500,
      color: isCurrent ? colorScheme.onSurface : colorScheme.onSurfaceVariant,
    );

    if (isCurrent || onTap == null) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: const .all(.circular(kSaberCardRadius)),
        ),
        child: Padding(
          padding: const .symmetric(horizontal: 10, vertical: 5),
          child: Text(label, style: textStyle),
        ),
      );
    }

    return Material(
      color: bgColor,
      borderRadius: const .all(.circular(kSaberCardRadius)),
      child: InkWell(
        onTap: onTap,
        borderRadius: const .all(.circular(kSaberCardRadius)),
        child: Padding(
          padding: const .symmetric(horizontal: 10, vertical: 5),
          child: Text(label, style: textStyle),
        ),
      ),
    );
  }
}
