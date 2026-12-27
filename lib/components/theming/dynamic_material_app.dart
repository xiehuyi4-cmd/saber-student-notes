import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/launch_splash_overlay.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/components/theming/yaru_builder.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/i18n/extensions/redirecting_localization_delegate.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:window_manager/window_manager.dart';
import 'package:yaru/yaru.dart';

class DynamicMaterialApp extends StatefulHookWidget {
  const new({
    super.key,
    required this.title,
    required this.router,
    this.defaultSwatch = const Color(0xFF14675C),
  });

  /// Returns true when [color] falls in upstream Saber's legacy muddy yellow /
  /// amber accent range (`0xFFFFD32E`, `Colors.yellow`, or HSV hue 28°–68°).
  static bool isLegacyDefaultYellowAccent(Color? color) {
    if (color == null) return false;
    final argb = color.toARGB32();
    if (argb == 0xFFFFD32E || argb == 0xFFFFEB3B || argb == 0xFFFFC107) {
      return true;
    }
    final hsv = HSVColor.fromColor(color);
    return hsv.hue >= 28 && hsv.hue <= 68 && hsv.saturation >= 0.25;
  }

  final String title;
  final Color defaultSwatch;
  final GoRouter router;

  @override
  State<DynamicMaterialApp> createState() => DynamicMaterialAppState();

  static final useYaruTitlebar = Platform.isWindows;

  static final ValueNotifier<bool> _isFullscreen = ValueNotifier(false);
  static bool get isFullscreen => _isFullscreen.value;

  static void setFullscreen(bool value, {required bool updateSystem}) {
    _isFullscreen.value = value;
    if (!updateSystem) return;

    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      windowManager.setFullScreen(value);
    } else {
      SystemChrome.setEnabledSystemUIMode(
        value ? SystemUiMode.immersive : SystemUiMode.edgeToEdge,
      );
    }
  }

  static void addFullscreenListener(void Function() listener) {
    _isFullscreen.addListener(listener);
  }

  static void removeFullscreenListener(void Function() listener) {
    _isFullscreen.removeListener(listener);
  }
}

class DynamicMaterialAppState extends State<DynamicMaterialApp>
    with WindowListener {
  @override
  void initState() {
    windowManager.addListener(this);
    SystemChrome.setSystemUIChangeCallback(_onFullscreenChange);

    super.initState();
  }

  @override
  void onWindowEnterFullScreen() {
    DynamicMaterialApp.setFullscreen(true, updateSystem: false);
  }

  @override
  void onWindowLeaveFullScreen() {
    DynamicMaterialApp.setFullscreen(false, updateSystem: false);
  }

  Future<void> _onFullscreenChange(bool systemOverlaysAreVisible) async {
    DynamicMaterialApp.setFullscreen(
      !systemOverlaysAreVisible,
      updateSystem: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = useValueListenable(stows.appTheme);
    final platform = useValueListenable(stows.platform);
    final migrated = useValueListenable(stows.studentThemeV3Migrated);
    var chosenAccentColor = useValueListenable(stows.accentColor);
    if ((chosenAccentColor?.a ?? 0) < double.minPositive)
      chosenAccentColor = null; // discard transparent accent color
    if (!migrated &&
        DynamicMaterialApp.isLegacyDefaultYellowAccent(chosenAccentColor)) {
      chosenAccentColor = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (DynamicMaterialApp.isLegacyDefaultYellowAccent(
          stows.accentColor.value,
        )) {
          stows.accentColor.value = null;
        }
        stows.studentThemeV2Migrated.value = true;
        stows.studentThemeV3Migrated.value = true;
      });
    }
    useListenable(stows.hyperlegibleFont);

    // Use Yaru theme, with or without [chosenAccentColor]
    if (platform == .linux) {
      return YaruBuilder(
        primary: chosenAccentColor, // if null, falls back to system color
        platform: platform,
        builder: (context, theme) {
          return ExplicitlyThemedApp(
            title: widget.title,
            router: widget.router,
            themeMode: themeMode,
            theme: theme,
            darkTheme: theme,
            highContrastTheme: theme,
            highContrastDarkTheme: theme,
          );
        },
      );
    }

    // Use the user's explicit accent color if configured, otherwise always use
    // Saber's curated ink-green palette instead of Android wallpaper dynamic
    // colors (which frequently produce muddy yellow/brown surfaces on tablets).
    final effectiveAccent = chosenAccentColor ?? widget.defaultSwatch;
    return ExplicitlyThemedApp(
      title: widget.title,
      router: widget.router,
      themeMode: themeMode,
      theme: SaberTheme.createThemeFromSeed(effectiveAccent, .light, platform),
      darkTheme: SaberTheme.createThemeFromSeed(
        effectiveAccent,
        .dark,
        platform,
      ),
    );
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    SystemChrome.setSystemUIChangeCallback(null);

    super.dispose();
  }
}

class const _WindowsTitleBarWrapper({required final Widget? child})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: YaruWindowTitleBar(
        title: Row(
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: SvgPicture.asset('assets/icon/icon.svg'),
            ),
            const SizedBox(width: 8),
            const Text('Saber'),
          ],
        ),
        centerTitle: false,
        buttonPadding: const EdgeInsets.only(bottom: 1),
      ),
      body: child,
    );
  }
}

@visibleForTesting
class ExplicitlyThemedApp extends StatelessWidget {
  @protected
  const new({
    super.key,
    required this.title,
    required this.router,
    required this.themeMode,
    required this.theme,
    required this.darkTheme,
    this.highContrastTheme,
    this.highContrastDarkTheme,
  });

  final String title;
  final GoRouter router;
  final ThemeMode themeMode;
  final ThemeData theme;
  final ThemeData? darkTheme, highContrastTheme, highContrastDarkTheme;

  static final _materialAppKey = GlobalKey<State<MaterialApp>>();

  @override
  Widget build(BuildContext context) {
    final highContrastTheme =
        this.highContrastTheme ??
        theme.copyWith(colorScheme: theme.colorScheme.withHighContrast());
    final highContrastDarkTheme =
        this.highContrastDarkTheme ??
        darkTheme?.copyWith(
          colorScheme: darkTheme?.colorScheme.withHighContrast(),
        );

    return MaterialApp.router(
      key: _materialAppKey,
      title: title,
      routeInformationProvider: router.routeInformationProvider,
      routeInformationParser: router.routeInformationParser,
      routerDelegate: router.routerDelegate,
      locale: TranslationProvider.of(context).flutterLocale,
      supportedLocales: AppLocaleUtils.supportedLocales,
      localizationsDelegates: const [
        RedirectingLocalizationDelegate<CupertinoLocalizations>(
          GlobalCupertinoLocalizations.delegate,
        ),
        RedirectingLocalizationDelegate<MaterialLocalizations>(
          GlobalMaterialLocalizations.delegate,
        ),
        RedirectingLocalizationDelegate<WidgetsLocalizations>(
          GlobalWidgetsLocalizations.delegate,
        ),
        RedirectingLocalizationDelegate<FlutterQuillLocalizations>(
          FlutterQuillLocalizations.delegate,
        ),
      ],
      themeMode: themeMode,
      theme: theme,
      darkTheme: darkTheme,
      highContrastTheme: highContrastTheme,
      highContrastDarkTheme: highContrastDarkTheme,
      debugShowCheckedModeBanner: false,
      builder: _mergeBuilders([
        if (DynamicMaterialApp.useYaruTitlebar)
          (_, child) => _WindowsTitleBarWrapper(child: child),
        // ignore: deprecated_member_use (It's marked as deprecated since it's a temporary migration helper.)
        (_, child) => MaterialUiCompatibilityBridge(child: child!),
        (_, child) => LaunchSplashOverlay(child: child!),
      ]),
    );
  }
}

extension on ColorScheme {
  ColorScheme withHighContrast() => ColorScheme.fromSeed(
    brightness: brightness,
    seedColor: primary,
    surface: brightness == .light ? Colors.white : Colors.black,
    contrastLevel: 1,
  );
}

/// Merges multiple [TransitionBuilder]s into a single [TransitionBuilder].
///
/// The first builder is applied to the child first, then
/// the second builder is applied to the result of the first, and so on.
TransitionBuilder _mergeBuilders(List<TransitionBuilder> builders) {
  return builders.fold(
    (_, child) => child!,
    (mergedBuilders, next) =>
        (context, child) => next(context, mergedBuilders(context, child)),
  );
}
