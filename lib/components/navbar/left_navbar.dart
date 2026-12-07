import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/files/file_tree.dart';
import 'package:saber/components/theming/adaptive_icon.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/components/theming/tactile_press.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/student_ai/study_review_store.dart';

class const LeftNavbar({
  super.key,
  final int selectedIndex = 0,
  final ValueChanged<int>? onDestinationSelected,
}) extends HookWidget {
  /// Returns a crisp compact label for the collapsed navigation rail so
  /// 4-character labels like "全部笔记" / "全部文件" never truncate with "…".
  static String compactLabelFor(String label) => switch (label) {
    '全部笔记' || '全部筆記' => '笔记',
    '全部文件' => '文件',
    'All files' => 'Files',
    'All notes' => 'Notes',
    'Recent notes' => 'Recent',
    _ => label,
  };

  @override
  Widget build(BuildContext context) {
    final expandAnimationController = useAnimationController(
      duration: const Duration(milliseconds: 220),
    );
    final expandAnimation = expandAnimationController.drive(
      CurveTween(curve: Curves.easeInOutCubic),
    );

    final isFullyCollapsed = useListenableSelector(
      expandAnimation,
      () => expandAnimation.value <= 0.05,
    );
    final hasBeenExpanded = useRef(false);
    hasBeenExpanded.value |= !isFullyCollapsed;

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == .dark;
    final backgroundColor = switch (theme.platform) {
      .linux => Colors.transparent,
      _ => isDark ? SaberTheme.darkRail : SaberTheme.lightRail,
    };

    const minExpandedWidth = 264.0;
    final routes = HomeRoutes.routes;
    final studyPath = HomeRoutes.studyPath();

    return Semantics(
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: backgroundColor,
          border: Border(
            right: BorderSide(
              color: colorScheme.outlineVariant.withValues(
                alpha: isDark ? 0.55 : 0.75,
              ),
              width: 0.75,
            ),
          ),
        ),
        child: SafeArea(
          right: false,
          child: Padding(
            padding: const .symmetric(horizontal: 8, vertical: 16),
            child: Column(
              crossAxisAlignment: .start,
              spacing: 8,
              children: [
                SizedBox(
                  height: 48,
                  child: Row(
                    mainAxisSize: .min,
                    children: [
                      SizedBox(
                        width: 60,
                        child: Center(
                          child: Tooltip(
                            message: isFullyCollapsed ? '展开侧栏与目录' : '收起侧栏',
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
                                fixedSize: const Size(38, 38),
                                minimumSize: const Size(38, 38),
                                padding: .zero,
                                backgroundColor: colorScheme
                                    .surfaceContainerHigh
                                    .withValues(alpha: 0.65),
                                shape: const RoundedRectangleBorder(
                                  borderRadius: .all(.circular(11)),
                                ),
                              ),
                              icon: RotationTransition(
                                turns: expandAnimation.drive(
                                  Tween(begin: 0, end: 0.5),
                                ),
                                child: AdaptiveIcon(
                                  icon: Icons.chevron_right_rounded,
                                  cupertinoIcon: CupertinoIcons.chevron_right,
                                  size: 19,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizeTransition(
                        sizeFactor: expandAnimation,
                        axis: .horizontal,
                        alignment: .centerStart,
                        child: Padding(
                          padding: const .only(left: 4, right: 12),
                          child: Text(
                            'Saber',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: .w700,
                              letterSpacing: -0.4,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                for (int i = 0; i < routes.length; ++i)
                  _RouteTile(
                    route: routes[i],
                    selected: i == selectedIndex,
                    isCollapsed: isFullyCollapsed,
                    showPendingBadge: routes[i].path == studyPath,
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
                              child: Column(
                                crossAxisAlignment: .stretch,
                                children: [
                                  Padding(
                                    padding: const .fromLTRB(8, 8, 8, 6),
                                    child: Divider(
                                      height: 1,
                                      thickness: 0.75,
                                      color: colorScheme.outlineVariant
                                          .withValues(alpha: 0.65),
                                    ),
                                  ),
                                  const Expanded(child: FileTree()),
                                ],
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
  required final bool isCollapsed,
  required final bool showPendingBadge,
  required final VoidCallback onTap,
  required final Animation<double> expandAnimation,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final iconWidget =
        (selected ? route.destination.selectedIcon : null) ??
        route.destination.icon;
    final compactLabel = LeftNavbar.compactLabelFor(route.destination.label);

    Widget buildIconWithOptionalBadge() {
      final styledIcon = IconTheme.merge(
        data: IconThemeData(
          color: selected
              ? colorScheme.primary
              : colorScheme.onSurfaceVariant,
          size: 20,
        ),
        child: iconWidget,
      );
      if (!showPendingBadge) return styledIcon;
      return ValueListenableBuilder<int>(
        valueListenable: StudyReviewStore.pendingCount,
        builder: (context, count, child) {
          if (count <= 0) return child!;
          return Stack(
            clipBehavior: .none,
            children: [
              child!,
              Positioned(
                top: -6,
                right: -10,
                child: Container(
                  constraints: const BoxConstraints(
                    minWidth: 16,
                    minHeight: 16,
                  ),
                  padding: const .symmetric(horizontal: 4),
                  alignment: .center,
                  decoration: BoxDecoration(
                    color: colorScheme.primary,
                    borderRadius: const .all(.circular(9)),
                    border: Border.all(color: colorScheme.surface, width: 1.5),
                  ),
                  child: Text(
                    count > 99 ? '99+' : '$count',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: .w700,
                      color: colorScheme.onPrimary,
                      height: 1,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
        child: styledIcon,
      );
    }

    return TactilePress(
      child: AnimatedContainer(
        duration: kSaberAnimDuration,
        curve: kSaberAnimCurve,
        decoration: BoxDecoration(
          color: !isCollapsed && selected
              ? colorScheme.primaryContainer
              : Colors.transparent,
          borderRadius: const .all(.circular(kSaberCardRadius)),
        ),
        child: Material(
          type: .transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: const .all(.circular(kSaberCardRadius)),
            child: Stack(
              alignment: .centerLeft,
              children: [
                if (selected)
                  Positioned(
                    left: 0,
                    top: 12,
                    bottom: 12,
                    child: SizedBox(
                      width: 3,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colorScheme.primary,
                          borderRadius: const .all(.circular(2)),
                        ),
                      ),
                    ),
                  ),
                Row(
                  mainAxisSize: .min,
                  children: [
                    SizedBox(
                      width: 60,
                      child: Padding(
                        padding: const .symmetric(vertical: 8),
                        child: Semantics(
                          label: route.destination.label,
                          selected: selected,
                          child: Column(
                            mainAxisSize: .min,
                            crossAxisAlignment: .center,
                            children: [
                              AnimatedContainer(
                                duration: kSaberAnimDuration,
                                curve: kSaberAnimCurve,
                                width: 48,
                                height: 32,
                                alignment: .center,
                                decoration: BoxDecoration(
                                  color: isCollapsed && selected
                                      ? colorScheme.primaryContainer
                                      : Colors.transparent,
                                  borderRadius: const .all(
                                    .circular(kSaberCardRadius),
                                  ),
                                ),
                                child: buildIconWithOptionalBadge(),
                              ),
                              SizeTransition(
                                sizeFactor: ReverseAnimation(expandAnimation),
                                axis: .vertical,
                                alignment: .topCenter,
                                child: SizedBox(
                                  width: 60,
                                  child: Padding(
                                    padding: const .only(top: 6),
                                    child: Text(
                                      compactLabel,
                                      maxLines: 1,
                                      overflow: .ellipsis,
                                      textAlign: .center,
                                      style: TextStyle(
                                        fontSize: 11,
                                        height: 1.15,
                                        letterSpacing: 0.1,
                                        fontWeight: selected ? .w600 : .w400,
                                        color: selected
                                            ? colorScheme.primary
                                            : colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    ExcludeSemantics(
                      child: SizeTransition(
                        sizeFactor: expandAnimation,
                        axis: .horizontal,
                        alignment: .centerStart,
                        child: Padding(
                          padding: const .only(left: 4, right: 16),
                          child: Text(
                            route.destination.label,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: selected ? .w600 : .w400,
                              color: selected
                                  ? colorScheme.primary
                                  : colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
