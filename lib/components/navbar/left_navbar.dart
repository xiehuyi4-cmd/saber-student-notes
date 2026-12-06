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
    final colorScheme = theme.colorScheme;
    final backgroundColor = switch (theme.platform) {
      .linux => Colors.transparent,
      _ => colorScheme.surfaceContainer,
    };

    const minExpandedWidth = 280.0;
    final routes = HomeRoutes.routes;

    return Semantics(
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: backgroundColor,
          border: BoxBorder.fromSTEB(
            end: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.75),
            ),
          ),
        ),
        child: SafeArea(
          right: false,
          child: Padding(
            padding: const .symmetric(horizontal: 10, vertical: 8),
            child: Column(
              crossAxisAlignment: .start,
              spacing: 6,
              children: [
                SizedBox(
                  height: 48,
                  child: Row(
                    mainAxisSize: .min,
                    children: [
                      Tooltip(
                        message: isFullyCollapsed ? '展开文件树' : '收起文件树',
                        child: IconButton(
                          onPressed: () {
                            if (expandAnimationController
                                .isForwardOrCompleted) {
                              expandAnimationController.reverse();
                            } else {
                              expandAnimationController.forward();
                            }
                          },
                          style: IconButton.styleFrom(
                            shape: const RoundedRectangleBorder(
                              borderRadius: .all(.circular(12)),
                            ),
                          ),
                          icon: RotationTransition(
                            turns: expandAnimation.drive(
                              Tween(begin: 0, end: 0.5),
                            ),
                            child: AdaptiveIcon(
                              icon: Icons.chevron_right,
                              cupertinoIcon: CupertinoIcons.chevron_right,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                      SizeTransition(
                        sizeFactor: expandAnimation,
                        axis: .horizontal,
                        alignment: .centerStart,
                        child: Padding(
                          padding: const .only(left: 6, right: 8),
                          child: Text(
                            'Saber',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: .w700,
                              letterSpacing: -0.3,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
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
                      CurveTween(curve: Curves.easeIn),
                    ),
                    axis: .horizontal,
                    alignment: .topStart,
                    child: SizedBox(
                      width: minExpandedWidth,
                      child: hasBeenExpanded.value
                          ? Offstage(
                              offstage: isFullyCollapsed,
                              child: const Padding(
                                padding: .only(top: 8),
                                child: FileTree(),
                              ),
                            )
                          : null,
                    ),
                  ),
                ),
              ],
            ),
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
    final colorScheme = ColorScheme.of(context);
    return Row(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: selected
                ? colorScheme.primaryContainer.withValues(alpha: 0.9)
                : null,
            borderRadius: const .all(.circular(12)),
          ),
          child: InkWell(
            onTap: onTap,
            borderRadius: const .all(.circular(12)),
            child: Padding(
              padding: const .symmetric(vertical: 10, horizontal: 14),
              child: IconTheme.merge(
                data: IconThemeData(
                  color: selected
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                  size: 21,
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
          child: SizeTransition(
            sizeFactor: expandAnimation,
            axis: .horizontal,
            alignment: .centerStart,
            child: GestureDetector(
              onTap: onTap,
              child: Padding(
                padding: const .directional(start: 10),
                child: Text(
                  route.destination.label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: selected ? .w600 : .w400,
                    color: selected
                        ? colorScheme.onSurface
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
