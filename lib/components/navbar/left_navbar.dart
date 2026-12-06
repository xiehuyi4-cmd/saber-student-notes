import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/files/file_tree.dart';
import 'package:saber/components/theming/adaptive_icon.dart';
import 'package:saber/data/routes.dart';

class const LeftNavbar({
  super.key,
  final int selectedIndex = 0,
  final ValueChanged<int>? onDestinationSelected,
}) extends HookWidget {
  @override
  Widget build(BuildContext context) {
    final expandAnimationController = useAnimationController(
      duration: const Duration(milliseconds: 200),
    );
    final expandAnimation = expandAnimationController.drive(
      CurveTween(curve: Curves.easeInOut),
    );

    final isFullyCollapsed = useListenableSelector(
      expandAnimation,
      () => expandAnimation.value <= 0,
    );
    final hasBeenExpanded = useRef(false);
    hasBeenExpanded.value |= !isFullyCollapsed;

    final theme = Theme.of(context);
    final backgroundColor = switch (theme.platform) {
      .linux => Colors.transparent,
      _ => theme.colorScheme.surfaceContainer,
    };

    /// May be wider depending on the destination labels
    const minExpandedWidth = 300.0;

    final routes = HomeRoutes.routes;

    return Semantics(
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: backgroundColor,
          border: BoxBorder.fromSTEB(
            end: BorderSide(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.8),
            ),
          ),
        ),
        child: Padding(
          padding: const .symmetric(horizontal: 10),
          child: Column(
            crossAxisAlignment: .start,
            spacing: 10,
            children: [
              const SizedBox(height: kToolbarHeight - 2),
              TextButton(
                onPressed: () {
                  if (expandAnimationController.isForwardOrCompleted) {
                    expandAnimationController.reverse();
                  } else {
                    expandAnimationController.forward();
                  }
                },
                child: RotationTransition(
                  turns: expandAnimation.drive(Tween(begin: 0, end: 0.5)),
                  child: const AdaptiveIcon(
                    icon: Icons.chevron_right,
                    cupertinoIcon: CupertinoIcons.chevron_right,
                  ),
                ),
              ),
              const SizedBox(),
              for (int i = 0; i < routes.length; ++i)
                _RouteTile(
                  route: routes[i],
                  selected: i == selectedIndex,
                  onTap: () => onDestinationSelected?.call(i),
                  expandAnimation: expandAnimation,
                ),

              Expanded(
                child: SizeTransition(
                  sizeFactor: expandAnimation.drive(
                    // Extra easing to hide FileTree loading
                    CurveTween(curve: Curves.easeIn),
                  ),
                  axis: .horizontal,
                  alignment: .topStart,
                  child: SizedBox(
                    width: minExpandedWidth,
                    child: hasBeenExpanded.value
                        ? Offstage(
                            offstage: isFullyCollapsed,
                            child: const FileTree(),
                          )
                        : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class const _RouteTile({
  required final HomeRoute route,
  required final bool selected,
  required final VoidCallback onTap,
  required final Animation<double> expandAnimation,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Row(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: selected
                ? colorScheme.primaryContainer.withValues(alpha: 0.9)
                : null,
            borderRadius: const .all(.circular(14)),
          ),
          child: InkWell(
            onTap: onTap,
            borderRadius: const .all(.circular(14)),
            child: Padding(
              padding: const .symmetric(vertical: 8, horizontal: 16),
              child: IconTheme.merge(
                data: IconThemeData(
                  color: selected
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                  size: 22,
                ),
                child: Semantics(
                  label: route.destination.label,
                  selected: selected,
                  child: route.destination.icon,
                ),
              ),
            ),
          ),
        ),
        ExcludeSemantics(
          // semantics redundant with icon label above
          child: SizeTransition(
            sizeFactor: expandAnimation,
            axis: .horizontal,
            alignment: .centerStart,
            child: GestureDetector(
              onTap: onTap,
              child: Padding(
                padding: const .directional(start: 8),
                child: Text(route.destination.label),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
