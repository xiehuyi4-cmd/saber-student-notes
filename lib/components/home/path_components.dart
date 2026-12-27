import 'package:material_ui/material_ui.dart';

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
      padding: EdgeInsets.symmetric(
        horizontal: MediaQuery.sizeOf(context).width >= 640 ? 40 : 16,
      ),
      child: Wrap(
        spacing: 4,
        runSpacing: 6,
        crossAxisAlignment: .center,
        children: [
          _PathLink(
            key: const ValueKey('breadcrumb-root'),
            label: '全部笔记',
            isCurrent: false,
            onTap: () => onPathComponentTap(null),
          ),
          for (var i = 0; i < components.length; i++) ...[
            Icon(Icons.chevron_right_rounded, size: 16, color: separatorColor),
            _PathLink(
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

class _PathLink extends StatelessWidget {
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
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: const BorderRadius.all(Radius.circular(8)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 3),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w400,
              color: isCurrent
                  ? colorScheme.onSurface
                  : colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
