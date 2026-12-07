import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_to_regexp/path_to_regexp.dart';
import 'package:saber/components/theming/adaptive_icon.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/home/home.dart';

// workaround to assign strings as enum values
abstract class RoutePaths {
  static const home = '$prefixOfHome/:subpage';
  static const edit = '/edit';
  static const login = '/login';
  static const logs = '/logs';

  static const prefixOfHome = '/home';

  static String editFilePath(String filePath) {
    return '$edit?path=${Uri.encodeQueryComponent(filePath)}';
  }

  static String editImportPdf(String filePath, String pdfPath) {
    return '$edit'
        '?path=${Uri.encodeQueryComponent(filePath)}'
        '&pdfPath=${Uri.encodeQueryComponent(pdfPath)}';
  }
}

abstract class HomeRoutes {
  static String browseFilePath(String? filePath) {
    var path = _homeFunction({'subpage': HomePage.browseSubpage});
    if (filePath != '/' && filePath != '' && filePath != null) {
      path += '?path=${Uri.encodeQueryComponent(filePath)}';
    }
    return path;
  }

  static String studyPath({String? notePath}) {
    var path = _homeFunction({'subpage': HomePage.studySubpage});
    if (notePath != null && notePath.isNotEmpty) {
      path += '?path=${Uri.encodeQueryComponent(notePath)}';
    }
    return path;
  }

  static final PathFunction _homeFunction = pathToFunction(RoutePaths.home);

  static List<HomeRoute> get routes => <HomeRoute>[
    HomeRoute._(
      _homeFunction({'subpage': HomePage.recentSubpage}),
      destination: NavigationDestination(
        label: t.home.tabs.home,
        icon: const AdaptiveIcon(
          icon: Icons.home_outlined,
          cupertinoIcon: CupertinoIcons.house,
        ),
        selectedIcon: const AdaptiveIcon(
          icon: Icons.home_rounded,
          cupertinoIcon: CupertinoIcons.house_fill,
        ),
      ),
    ),
    HomeRoute._(
      _homeFunction({'subpage': HomePage.browseSubpage}),
      destination: NavigationDestination(
        label: t.home.tabs.browse,
        icon: const AdaptiveIcon(
          icon: Icons.folder_outlined,
          cupertinoIcon: CupertinoIcons.folder,
        ),
        selectedIcon: const AdaptiveIcon(
          icon: Icons.folder_rounded,
          cupertinoIcon: CupertinoIcons.folder_fill,
        ),
      ),
    ),
    HomeRoute._(
      _homeFunction({'subpage': HomePage.studySubpage}),
      destination: const NavigationDestination(
        label: '错题本',
        icon: AdaptiveIcon(
          icon: Icons.auto_stories_outlined,
          cupertinoIcon: CupertinoIcons.book,
        ),
        selectedIcon: AdaptiveIcon(
          icon: Icons.auto_stories_rounded,
          cupertinoIcon: CupertinoIcons.book_fill,
        ),
      ),
    ),
    HomeRoute._(
      _homeFunction({'subpage': HomePage.whiteboardSubpage}),
      destination: NavigationDestination(
        label: t.home.tabs.whiteboard,
        icon: const AdaptiveIcon(
          icon: Icons.draw_outlined,
          cupertinoIcon: CupertinoIcons.pencil_outline,
        ),
        selectedIcon: const AdaptiveIcon(
          icon: Icons.draw_rounded,
          cupertinoIcon: CupertinoIcons.pencil,
        ),
      ),
    ),
    HomeRoute._(
      _homeFunction({'subpage': HomePage.settingsSubpage}),
      destination: NavigationDestination(
        label: t.home.tabs.settings,
        icon: const AdaptiveIcon(
          icon: Icons.settings_outlined,
          cupertinoIcon: CupertinoIcons.settings,
        ),
        selectedIcon: const AdaptiveIcon(
          icon: Icons.settings_rounded,
          cupertinoIcon: CupertinoIcons.settings_solid,
        ),
      ),
    ),
  ];
}

class const HomeRoute._(
  final String path, {
  required final NavigationDestination destination,
});
