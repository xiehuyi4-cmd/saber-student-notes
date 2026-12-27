import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_to_regexp/path_to_regexp.dart';
import 'package:saber/components/navbar/bottom_navbar.dart';
import 'package:saber/components/navbar/left_navbar.dart';
import 'package:saber/components/navbar/top_adwaita_navbar.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/home/home.dart';
import 'package:saber/pages/home/whiteboard.dart';
import 'package:stow_codecs/stow_codecs.dart';

class ResponsiveNavbar extends HookWidget {
  const new({super.key, required this.body, this.selectedIndex = 0});

  final Widget body;
  final int selectedIndex;

  static var isLargeScreen = true;

  Future<void> onDestinationSelected(BuildContext context, int index) async {
    final routes = HomeRoutes.routes;
    if (index < 0 || index >= routes.length || index == selectedIndex) return;

    // If leaving whiteboard with pending edits, save silently first and then
    // navigate immediately in one tap without showing a blocking SnackBar.
    final whiteboardPath = pathToFunction(RoutePaths.home)({
      'subpage': HomePage.whiteboardSubpage,
    });
    final safePrevIndex = selectedIndex.clamp(0, routes.length - 1);
    final prevRoute = routes[safePrevIndex];
    if (prevRoute.path == whiteboardPath) {
      switch (Whiteboard.savingState) {
        case null:
        case .saved:
          break;
        case .waitingToSave:
        case .saving:
          final saved = await Whiteboard.saveBeforeLeaving();
          if (!saved || !context.mounted) return;
      }
    }

    final route = routes[index];
    context.go(route.path);
  }

  @override
  Widget build(BuildContext context) {
    useListenable(stows.locale); // update navbar text

    final theme = Theme.of(context);

    final screenSize = MediaQuery.sizeOf(context);
    isLargeScreen = useListenableSelector(
      stows.layoutSize,
      () => switch (stows.layoutSize.value) {
        .auto => screenSize.width >= 600,
        .phone => false,
        .tablet => true,
      },
    );

    if (isLargeScreen && theme.platform == .linux) {
      return Scaffold(
        appBar: TopAdwaitaNavbar(
          selectedIndex: selectedIndex,
          onDestinationSelected: (i) => onDestinationSelected(context, i),
        ),
        body: body,
      );
    }

    if (isLargeScreen) {
      return Scaffold(
        body: Row(
          crossAxisAlignment: .stretch,
          children: [
            LeftNavbar(
              selectedIndex: selectedIndex,
              onDestinationSelected: (i) => onDestinationSelected(context, i),
            ),
            Expanded(child: body),
          ],
        ),
      );
    }

    final navbarClearance = BottomNavbar.clearanceHeightOf(context);
    final mediaQuery = MediaQuery.of(context);
    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: Stack(
        children: [
          MediaQuery(
            data: mediaQuery.copyWith(
              padding: mediaQuery.padding + .only(bottom: navbarClearance),
              viewPadding:
                  mediaQuery.viewPadding + .only(bottom: navbarClearance),
            ),
            child: body,
          ),
          PositionedDirectional(
            bottom: 0,
            start: 0,
            end: 0,
            child: BottomNavbar(
              selectedIndex: selectedIndex,
              onDestinationSelected: (i) => onDestinationSelected(context, i),
            ),
          ),
        ],
      ),
    );
  }
}

enum LayoutSize {
  auto,
  phone,
  tablet;

  static const codec = EnumCodec(values);
}
