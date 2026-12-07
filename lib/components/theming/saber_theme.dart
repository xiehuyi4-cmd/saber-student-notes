import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/prefs.dart';
import 'package:sbn/font_fallbacks.dart';
import 'package:yaru/yaru.dart';

abstract class SaberTheme {
  static ThemeData createTheme(
    ColorScheme colorScheme,
    TargetPlatform platform,
  ) {
    colorScheme = _adjustColorScheme(colorScheme, platform);
    final isDark = colorScheme.brightness == .dark;
    final scaffoldBg = isDark
        ? const Color(0xFF13161B)
        : const Color(0xFFF6F7F9);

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
        color: colorScheme.outlineVariant.withValues(alpha: 0.75),
        thickness: 1,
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
    return createTheme(colorScheme, platform);
  }

  /// Adjusts certain colors in the [ColorScheme] into a calm, airy
  /// minimalist paper-and-ink palette while preserving the user's accent color.
  static ColorScheme _adjustColorScheme(
    ColorScheme colorScheme,
    TargetPlatform platform,
  ) {
    final isDark = colorScheme.brightness == .dark;
    if (isDark) {
      const surface = Color(0xFF1B1F26);
      final primaryTint = Color.alphaBlend(
        colorScheme.primary.withValues(alpha: 0.22),
        surface,
      );
      final secondaryTint = Color.alphaBlend(
        colorScheme.primary.withValues(alpha: 0.14),
        surface,
      );
      return colorScheme.copyWith(
        surface: surface,
        surfaceTint: Colors.transparent,
        onSurface: const Color(0xFFEDF1F7),
        onSurfaceVariant: const Color(0xFF98A3B5),
        primaryContainer: primaryTint,
        onPrimaryContainer: Color.lerp(colorScheme.primary, Colors.white, 0.72),
        secondaryContainer: secondaryTint,
        onSecondaryContainer: const Color(0xFFE3EAF4),
        surfaceContainerLowest: const Color(0xFF15181E),
        surfaceContainerLow: const Color(0xFF1E232C),
        surfaceContainer: const Color(0xFF171B22),
        surfaceContainerHigh: const Color(0xFF252B36),
        surfaceContainerHighest: const Color(0xFF2D3442),
        outline: const Color(0xFF424B5C),
        outlineVariant: const Color(0xFF2E3543),
      );
    }
    const surface = Colors.white;
    final primaryTint = Color.alphaBlend(
      colorScheme.primary.withValues(alpha: 0.11),
      surface,
    );
    final secondaryTint = Color.alphaBlend(
      colorScheme.primary.withValues(alpha: 0.08),
      surface,
    );
    return colorScheme.copyWith(
      surface: surface,
      surfaceTint: Colors.transparent,
      onSurface: const Color(0xFF0F172A),
      onSurfaceVariant: const Color(0xFF5B6577),
      primaryContainer: primaryTint,
      onPrimaryContainer: colorScheme.primary,
      secondaryContainer: secondaryTint,
      onSecondaryContainer: const Color(0xFF1E293B),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: const Color(0xFFF7F8FA),
      surfaceContainer: Colors.white,
      surfaceContainerHigh: const Color(0xFFEEF1F6),
      surfaceContainerHighest: const Color(0xFFE5EAF1),
      outline: const Color(0xFFCBD4E1),
      outlineVariant: const Color(0xFFE4E8F0),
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
        ? const Color(0xFF232323)
        : const Color(0xFFfafafa);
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
    final textTheme = colorScheme.brightness == .dark
        ? typography.white
        : typography.black;

    if (stows.hyperlegibleFont.value) {
      return textTheme.withFont(
        fontFamily: 'AtkinsonHyperlegibleNext',
        fontFamilyFallback: saberSansSerifFontFallbacks,
      );
    } else if (platform == .linux) {
      // Flutter picks Roboto but Adwaita Sans is a better default
      return textTheme.withFont(fontFamily: 'Adwaita Sans');
    } else {
      return textTheme;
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
        side: BorderSide(
          color: colorScheme.onSurface.withValues(alpha: isDark ? 0.12 : 0.08),
          width: colorScheme.isHighContrast
              ? kSaberBorderWidthAccessible
              : kSaberBorderWidthInaccessible,
        ),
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
      fontSize: 19,
      fontWeight: .w600,
      letterSpacing: -0.2,
    ),
  );

  static DialogThemeData dialogTheme(ColorScheme colorScheme) =>
      DialogThemeData(
        elevation: 0,
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: .all(.circular(20)),
        ),
      );

  static BottomSheetThemeData bottomSheetTheme(ColorScheme colorScheme) =>
      BottomSheetThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: .vertical(top: .circular(22)),
        ),
      );

  static const snackBarTheme = SnackBarThemeData(
    behavior: .floating,
    shape: RoundedRectangleBorder(
      borderRadius: .all(.circular(12)),
    ),
  );

  static InputDecorationTheme inputDecorationTheme(ColorScheme colorScheme) =>
      InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerLow,
        contentPadding: const .symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: const .all(.circular(12)),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: const .all(.circular(12)),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: const .all(.circular(12)),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
      );

  static FilledButtonThemeData filledButtonTheme(ColorScheme colorScheme) =>
      FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          padding: const .symmetric(horizontal: 16, vertical: 11),
          shape: const RoundedRectangleBorder(
            borderRadius: .all(.circular(12)),
          ),
          textStyle: const TextStyle(fontSize: 13.5, fontWeight: .w600),
        ),
      );

  static OutlinedButtonThemeData outlinedButtonTheme(ColorScheme colorScheme) =>
      OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const .symmetric(horizontal: 15, vertical: 11),
          side: BorderSide(color: colorScheme.outlineVariant),
          foregroundColor: colorScheme.onSurface,
          shape: const RoundedRectangleBorder(
            borderRadius: .all(.circular(12)),
          ),
          textStyle: const TextStyle(fontSize: 13.5, fontWeight: .w500),
        ),
      );

  static TextButtonThemeData textButtonTheme(ColorScheme colorScheme) =>
      TextButtonThemeData(
        style: TextButton.styleFrom(
          padding: const .symmetric(horizontal: 12, vertical: 9),
          shape: const RoundedRectangleBorder(
            borderRadius: .all(.circular(10)),
          ),
          textStyle: const TextStyle(fontSize: 13.5, fontWeight: .w500),
        ),
      );

  static SegmentedButtonThemeData segmentedButtonTheme(
    ColorScheme colorScheme,
  ) => SegmentedButtonThemeData(
    style: ButtonStyle(
      shape: WidgetStateProperty.all(
        const RoundedRectangleBorder(borderRadius: .all(.circular(12))),
      ),
      side: WidgetStateProperty.all(
        BorderSide(color: colorScheme.outlineVariant),
      ),
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return colorScheme.primaryContainer;
        }
        return colorScheme.surface;
      }),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return colorScheme.onPrimaryContainer;
        }
        return colorScheme.onSurfaceVariant;
      }),
      textStyle: WidgetStateProperty.all(
        const TextStyle(fontSize: 13, fontWeight: .w600),
      ),
    ),
  );

  static ChipThemeData chipTheme(ColorScheme colorScheme) => ChipThemeData(
    backgroundColor: colorScheme.surface,
    selectedColor: colorScheme.primaryContainer,
    side: BorderSide(color: colorScheme.outlineVariant),
    shape: const RoundedRectangleBorder(borderRadius: .all(.circular(10))),
    labelStyle: TextStyle(fontSize: 12.5, color: colorScheme.onSurface),
    secondaryLabelStyle: TextStyle(
      fontSize: 12.5,
      fontWeight: .w600,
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
