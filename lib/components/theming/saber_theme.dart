import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/prefs.dart';
import 'package:sbn/font_fallbacks.dart';
import 'package:yaru/yaru.dart';

abstract class SaberTheme {
  /// Warm archival paper & ink palette (deliberately avoiding pure `#000`/`#FFF`
  /// and sterile cool grey admin dashboards).
  static const lightCanvas = Color(0xFFF7F8F8);
  static const lightRail = Color(0xFFEFF2F2);
  static const lightSurface = Color(0xFFFEFEFD);
  static const lightInk = Color(0xFF1E2727);
  static const lightSecondaryInk = Color(0xFF646D70);

  static const darkCanvas = Color(0xFF181A1C);
  static const darkRail = Color(0xFF151719);
  static const darkSurface = Color(0xFF202326);
  static const darkInk = Color(0xDEFFFFFF); // ~87% white contrast
  static const darkSecondaryInk = Color(0x99FFFFFF); // ~60% white contrast

  static ThemeData createTheme(
    ColorScheme colorScheme,
    TargetPlatform platform,
  ) {
    colorScheme = _adjustColorScheme(colorScheme, platform);
    final isDark = colorScheme.brightness == .dark;
    final scaffoldBg = isDark ? darkCanvas : lightCanvas;

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBg,
      textTheme: _Components.textTheme(platform, colorScheme),
      platform: platform,
      progressIndicatorTheme: _Components.progressIndicatorTheme,
      cardColor: colorScheme.surface,
      cardTheme: _Components.cardTheme(colorScheme),
      cupertinoOverrideTheme: _Components.cupertinoOverrideTheme,
      appBarTheme: _Components.appBarThemeFor(colorScheme, scaffoldBg),
      dialogTheme: _Components.dialogTheme(colorScheme),
      bottomSheetTheme: _Components.bottomSheetTheme(colorScheme),
      snackBarTheme: _Components.snackBarTheme,
      inputDecorationTheme: _Components.inputDecorationTheme(colorScheme),
      filledButtonTheme: _Components.filledButtonTheme(colorScheme),
      outlinedButtonTheme: _Components.outlinedButtonTheme(colorScheme),
      textButtonTheme: _Components.textButtonTheme(colorScheme),
      segmentedButtonTheme: _Components.segmentedButtonTheme(colorScheme),
      chipTheme: _Components.chipTheme(colorScheme),
      dividerTheme: DividerThemeData(
        color: colorScheme.outlineVariant.withValues(alpha: isDark ? 0.55 : 0.7),
        thickness: 0.75,
        space: 1,
      ),
    );
  }

  static ThemeData createThemeFromSeed(
    Color seedColor,
    Brightness brightness,
    TargetPlatform platform, {
    @Deprecated(
      'High contrast is not implemented here. '
      'Use ColorScheme.withHighContrast() instead',
    )
    bool highContrast = false,
  }) {
    if (platform == .linux) {
      return getThemeFromYaru(seedColor, brightness, platform, highContrast);
    }

    final ColorScheme colorScheme;
    if (platform.isCupertino) {
      final bg = brightness == .light
          ? CupertinoColors.systemBackground.color
          : CupertinoColors.systemBackground.darkColor;
      colorScheme = ColorScheme.fromSeed(
        brightness: brightness,
        seedColor: seedColor,
        surface: bg,
        surfaceTint: bg,
        dynamicSchemeVariant: .neutral,
      );
    } else {
      colorScheme = ColorScheme.fromSeed(
        brightness: brightness,
        seedColor: seedColor,
      );
    }
    return createTheme(
      _refineCuratedAccent(colorScheme, seedColor),
      platform,
    );
  }

  /// Sharpens Saber's curated single accent (`0xFF2563EB` Cobalt or `0xFF1A1A1A`
  /// Monochrome Obsidian) while keeping arbitrary user-chosen colors faithful.
  static ColorScheme _refineCuratedAccent(
    ColorScheme scheme,
    Color seedColor,
  ) {
    final isDark = scheme.brightness == .dark;
    final argb = seedColor.toARGB32();
    if (argb == 0xFF14675C) {
      return scheme.brightness == Brightness.dark
          ? scheme.copyWith(primary: const Color(0xFF92D9C9),
              onPrimary: const Color(0xFF092F2A),
              primaryContainer: const Color(0xFF193F39),
              onPrimaryContainer: const Color(0xFFC0F5E8))
          : scheme.copyWith(primary: const Color(0xFF226A5D),
              onPrimary: Colors.white,
              primaryContainer: const Color(0xFFDDEFE9),
              onPrimaryContainer: const Color(0xFF114F47));
    }
    if (argb == 0xFF2563EB) {
      return isDark
          ? scheme.copyWith(
              primary: const Color(0xFF6B9BF5),
              onPrimary: darkCanvas,
              primaryContainer: const Color(0xFF212B3D),
              onPrimaryContainer: const Color(0xFFD6E4FF),
            )
          : scheme.copyWith(
              primary: const Color(0xFF2563EB),
              onPrimary: lightSurface,
              primaryContainer: const Color(0xFFEBF1FD),
              onPrimaryContainer: const Color(0xFF2563EB),
            );
    }
    if (argb == 0xFF18181B || argb == 0xFF1A1A1A) {
      return isDark
          ? scheme.copyWith(
              primary: darkInk,
              onPrimary: darkCanvas,
              primaryContainer: const Color(0xFF2A2D34),
              onPrimaryContainer: darkInk,
            )
          : scheme.copyWith(
              primary: lightInk,
              onPrimary: lightSurface,
              primaryContainer: const Color(0xFFECEEF1),
              onPrimaryContainer: lightInk,
            );
    }
    return scheme;
  }

  /// Builds a calm 5-step neutral grey hierarchy paired with one accent color,
  /// avoiding harsh pure black `#000` and pure white `#FFF`.
  static ColorScheme _adjustColorScheme(
    ColorScheme colorScheme,
    TargetPlatform platform,
  ) {
    final isDark = colorScheme.brightness == .dark;
    if (isDark) {
      final primaryTint = Color.alphaBlend(
        colorScheme.primary.withValues(alpha: 0.16),
        darkSurface,
      );
      final secondaryTint = Color.alphaBlend(
        colorScheme.primary.withValues(alpha: 0.10),
        darkSurface,
      );
      return colorScheme.copyWith(
        surface: darkSurface,
        surfaceTint: Colors.transparent,
        onSurface: darkInk,
        onSurfaceVariant: darkSecondaryInk,
        primaryContainer: primaryTint,
        onPrimaryContainer: Color.lerp(colorScheme.primary, darkInk, 0.55),
        secondaryContainer: secondaryTint,
        onSecondaryContainer: darkInk,
        surfaceContainerLowest: const Color(0xFF121214),
        surfaceContainerLow: const Color(0xFF191A1E),
        surfaceContainer: darkSurface,
        surfaceContainerHigh: const Color(0xFF25262B),
        surfaceContainerHighest: const Color(0xFF2F3138),
        outline: const Color(0xFF3E4049),
        outlineVariant: const Color(0xFF2A2C33),
      );
    }
    final primaryTint = Color.alphaBlend(
      colorScheme.primary.withValues(alpha: 0.085),
      lightSurface,
    );
    final secondaryTint = Color.alphaBlend(
      colorScheme.primary.withValues(alpha: 0.055),
      lightSurface,
    );
    return colorScheme.copyWith(
      surface: lightSurface,
      surfaceTint: Colors.transparent,
      onSurface: lightInk,
      onSurfaceVariant: lightSecondaryInk,
      primaryContainer: primaryTint,
      onPrimaryContainer: colorScheme.primary,
      secondaryContainer: secondaryTint,
      onSecondaryContainer: lightInk,
      surfaceContainerLowest: lightSurface,
      surfaceContainerLow: const Color(0xFFF2F4F4),
      surfaceContainer: lightSurface,
      surfaceContainerHigh: const Color(0xFFE8ECEC),
      surfaceContainerHighest: const Color(0xFFDFE4E5),
      outline: const Color(0xFFC6CECF),
      outlineVariant: const Color(0xFFE3E7E7),
    );
  }

  static ThemeData getThemeFromYaru(
    Color primaryColor,
    Brightness brightness,
    TargetPlatform platform,
    bool highContrast,
  ) {
    var base = brightness == .light
        ? createYaruLightTheme(
            primaryColor: primaryColor,
            fontFamily: stows.hyperlegibleFont.value
                ? 'AtkinsonHyperlegibleNext'
                : 'Adwaita Sans',
            fontFamilyFallback: saberSansSerifFontFallbacks,
          )
        : createYaruDarkTheme(
            primaryColor: primaryColor,
            fontFamily: stows.hyperlegibleFont.value
                ? 'AtkinsonHyperlegibleNext'
                : 'Adwaita Sans',
            fontFamilyFallback: saberSansSerifFontFallbacks,
          );
    base = base.copyWith(visualDensity: .defaultDensityForPlatform(platform));
    return getThemeFromYaruFixed(base, platform);
  }

  static ThemeData getThemeFromYaruFixed(
    ThemeData base,
    TargetPlatform platform,
  ) {
    final textTheme = _Components.textTheme(platform, base.colorScheme);
    final fontFamily = textTheme.bodyMedium!.fontFamily;
    final fontFamilyFallback = textTheme.bodyMedium!.fontFamilyFallback;
    final scaffoldBackgroundColor = base.colorScheme.isDark
        ? darkCanvas
        : lightCanvas;
    return base.copyWith(
      platform: platform,
      textTheme: textTheme,
      progressIndicatorTheme: _Components.progressIndicatorTheme,
      cardTheme: _Components.cardTheme(base.colorScheme),
      cupertinoOverrideTheme: _Components.cupertinoOverrideTheme,
      listTileTheme: base.listTileTheme.copyWith(
        // Yaru forces list tiles to use Ubuntu font, fix that
        titleTextStyle: base.listTileTheme.titleTextStyle?.copyWith(
          fontFamily: fontFamily,
          fontFamilyFallback: fontFamilyFallback,
        ),
        subtitleTextStyle: base.listTileTheme.subtitleTextStyle?.copyWith(
          fontFamily: fontFamily,
          fontFamilyFallback: fontFamilyFallback,
        ),
        leadingAndTrailingTextStyle: base
            .listTileTheme
            .leadingAndTrailingTextStyle
            ?.copyWith(
              fontFamily: fontFamily,
              fontFamilyFallback: fontFamilyFallback,
            ),
      ),
      scaffoldBackgroundColor: scaffoldBackgroundColor,
      appBarTheme: _Components.appBarTheme.copyWith(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: scaffoldBackgroundColor,
      ),
    );
  }
}

abstract class _Components {
  static TextTheme textTheme(TargetPlatform platform, ColorScheme colorScheme) {
    final typography = Typography.material2021(
      platform: platform,
      colorScheme: colorScheme,
    );
    final raw = colorScheme.brightness == .dark
        ? typography.white
        : typography.black;

    final base = raw.copyWith(
      headlineMedium: raw.headlineMedium?.copyWith(
        fontSize: 24,
        fontWeight: .w600,
        letterSpacing: -0.4,
        height: 1.3,
        color: colorScheme.onSurface,
      ),
      titleLarge: raw.titleLarge?.copyWith(
        fontSize: 18,
        fontWeight: .w600,
        letterSpacing: -0.25,
        height: 1.35,
        color: colorScheme.onSurface,
      ),
      titleMedium: raw.titleMedium?.copyWith(
        fontSize: 15.5,
        fontWeight: .w500,
        letterSpacing: -0.15,
        height: 1.4,
        color: colorScheme.onSurface,
      ),
      bodyLarge: raw.bodyLarge?.copyWith(
        fontSize: 15,
        fontWeight: .w400,
        height: 1.6,
        letterSpacing: 0.1,
        color: colorScheme.onSurface,
      ),
      bodyMedium: raw.bodyMedium?.copyWith(
        fontSize: 14,
        fontWeight: .w400,
        height: 1.6,
        letterSpacing: 0.1,
        color: colorScheme.onSurface,
      ),
      bodySmall: raw.bodySmall?.copyWith(
        fontSize: 12.5,
        fontWeight: .w400,
        height: 1.5,
        color: colorScheme.onSurfaceVariant,
      ),
      labelMedium: raw.labelMedium?.copyWith(
        fontSize: 12,
        fontWeight: .w500,
        color: colorScheme.onSurfaceVariant,
      ),
    );

    if (stows.hyperlegibleFont.value) {
      return base.withFont(
        fontFamily: 'AtkinsonHyperlegibleNext',
        fontFamilyFallback: saberSansSerifFontFallbacks,
      );
    } else if (platform == .linux) {
      // Flutter picks Roboto but Adwaita Sans is a better default
      return base.withFont(fontFamily: 'Adwaita Sans');
    } else {
      return base;
    }
  }

  static const progressIndicatorTheme = ProgressIndicatorThemeData(
    // ignore: deprecated_member_use
    year2023: false,
    stopIndicatorColor: Colors.transparent,
  );

  static CardThemeData cardTheme(ColorScheme colorScheme) {
    final isDark = colorScheme.brightness == .dark;
    return CardThemeData(
      elevation: 0,
      color: colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: const .all(.circular(kSaberCardRadius)),
        side: colorScheme.isHighContrast
            ? BorderSide(
                color: colorScheme.onSurface,
                width: kSaberBorderWidthAccessible,
              )
            : isDark
            ? BorderSide(
                color: colorScheme.onSurface.withValues(alpha: 0.08),
                width: 0.75,
              )
            : BorderSide.none,
      ),
    );
  }

  static const cupertinoOverrideTheme = NoDefaultCupertinoThemeData(
    applyThemeToAll: true,
  );

  static const appBarTheme = AppBarTheme(
    centerTitle: false,
    elevation: 0,
    scrolledUnderElevation: 0,
    surfaceTintColor: Colors.transparent,
  );

  static AppBarTheme appBarThemeFor(
    ColorScheme colorScheme,
    Color backgroundColor,
  ) => AppBarTheme(
    centerTitle: false,
    elevation: 0,
    scrolledUnderElevation: 0,
    surfaceTintColor: Colors.transparent,
    backgroundColor: backgroundColor,
    foregroundColor: colorScheme.onSurface,
    titleTextStyle: TextStyle(
      color: colorScheme.onSurface,
      fontSize: 20,
      fontWeight: .w600,
      letterSpacing: -0.3,
    ),
  );

  static DialogThemeData dialogTheme(ColorScheme colorScheme) =>
      DialogThemeData(
        elevation: 0,
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: .all(.circular(16)),
        ),
      );

  static BottomSheetThemeData bottomSheetTheme(ColorScheme colorScheme) =>
      BottomSheetThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: .vertical(top: .circular(16)),
        ),
      );

  static const snackBarTheme = SnackBarThemeData(
    behavior: .floating,
    shape: RoundedRectangleBorder(
      borderRadius: .all(.circular(kSaberCardRadius)),
    ),
  );

  static InputDecorationTheme inputDecorationTheme(ColorScheme colorScheme) =>
      InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerHigh.withValues(alpha: 0.75),
        contentPadding: const .symmetric(horizontal: 16, vertical: 12),
        border: const OutlineInputBorder(
          borderRadius: .all(.circular(kSaberCardRadius)),
          borderSide: .none,
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: .all(.circular(kSaberCardRadius)),
          borderSide: .none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: const .all(.circular(kSaberCardRadius)),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.4),
        ),
      );

  static FilledButtonThemeData filledButtonTheme(ColorScheme colorScheme) =>
      FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          padding: const .symmetric(horizontal: 16, vertical: 12),
          shape: const RoundedRectangleBorder(
            borderRadius: .all(.circular(kSaberCardRadius)),
          ),
          textStyle: const TextStyle(fontSize: 14, fontWeight: .w500),
        ),
      );

  static OutlinedButtonThemeData outlinedButtonTheme(ColorScheme colorScheme) =>
      OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const .symmetric(horizontal: 16, vertical: 12),
          side: BorderSide(color: colorScheme.outlineVariant),
          foregroundColor: colorScheme.onSurface,
          shape: const RoundedRectangleBorder(
            borderRadius: .all(.circular(kSaberCardRadius)),
          ),
          textStyle: const TextStyle(fontSize: 14, fontWeight: .w500),
        ),
      );

  static TextButtonThemeData textButtonTheme(ColorScheme colorScheme) =>
      TextButtonThemeData(
        style: TextButton.styleFrom(
          padding: const .symmetric(horizontal: 12, vertical: 10),
          shape: const RoundedRectangleBorder(
            borderRadius: .all(.circular(kSaberCardRadius)),
          ),
          textStyle: const TextStyle(fontSize: 14, fontWeight: .w500),
        ),
      );

  static SegmentedButtonThemeData segmentedButtonTheme(
    ColorScheme colorScheme,
  ) => SegmentedButtonThemeData(
    style: ButtonStyle(
      shape: WidgetStateProperty.all(
        const RoundedRectangleBorder(
          borderRadius: .all(.circular(kSaberCardRadius)),
        ),
      ),
      side: WidgetStateProperty.all(BorderSide.none),
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return colorScheme.primaryContainer;
        }
        return colorScheme.surfaceContainerHigh.withValues(alpha: 0.7);
      }),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return colorScheme.onPrimaryContainer;
        }
        return colorScheme.onSurfaceVariant;
      }),
      textStyle: WidgetStateProperty.all(
        const TextStyle(fontSize: 13, fontWeight: .w500),
      ),
    ),
  );

  static ChipThemeData chipTheme(ColorScheme colorScheme) => ChipThemeData(
    backgroundColor: colorScheme.surfaceContainerHigh.withValues(alpha: 0.75),
    selectedColor: colorScheme.primaryContainer,
    side: BorderSide.none,
    shape: const RoundedRectangleBorder(
      borderRadius: .all(.circular(kSaberCardRadius)),
    ),
    labelStyle: TextStyle(fontSize: 12.5, color: colorScheme.onSurface),
    secondaryLabelStyle: TextStyle(
      fontSize: 12.5,
      fontWeight: .w500,
      color: colorScheme.onPrimaryContainer,
    ),
    checkmarkColor: colorScheme.onPrimaryContainer,
  );
}

extension SaberThemePlatform on TargetPlatform {
  bool get isCupertino => switch (this) {
    .iOS => true,
    .macOS => true,
    _ => false,
  };

  bool get isMaterialNative => switch (this) {
    .android => true,
    .fuchsia => true,
    _ => false,
  };
}
