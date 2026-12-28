import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/home/home_layout_button.dart';
import 'package:saber/components/home/sort_button.dart';
import 'package:saber/components/navbar/responsive_navbar.dart';
import 'package:saber/data/codecs/base64_codec.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/quota.dart';
import 'package:saber/data/sentry/sentry_consent.dart';
import 'package:saber/data/tools/handwriting_beautifier.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:sbn/canvas_background_pattern.dart';
import 'package:sbn/tool_id.dart';
import 'package:stow/stow.dart';
import 'package:stow_codecs/stow_codecs.dart';
import 'package:stow_plain/stow_plain.dart';
import 'package:stow_secure/stow_secure.dart';

/// If false, all stows are stuck at their default values.
var _isOnMainIsolate = false;

final stows = Stows();

class Stows {
  new() {
    recentColorsLength.addListener(() {
      // truncate if needed
      while (recentColorsLength.value < recentColorsPositioned.value.length) {
        // remove oldest color
        final removed = recentColorsChronological.value.removeAt(0);
        recentColorsPositioned.value.remove(removed);
      }
    });
  }

  /// Call this before [runApp] to set [_isOnMainIsolate] to true.
  static void markAsOnMainIsolate() {
    _isOnMainIsolate = true;
  }

  final log = Logger('Stows');

  final customDataDir = PlainStow<String?>(
    'customDataDir',
    null,
    volatile: !_isOnMainIsolate,
  );

  final allowInsecureConnections = SecureStow.bool(
    'allowInsecureConnections',
    false,
    volatile: !_isOnMainIsolate,
  );
  final url = SecureStow('url', '', volatile: !_isOnMainIsolate);
  final username = SecureStow('username', '', volatile: !_isOnMainIsolate);

  /// the password used to login to Nextcloud
  final ncPassword = SecureStow('ncPassword', '', volatile: !_isOnMainIsolate);

  /// the password used to encrypt/decrypt notes
  final encPassword = SecureStow(
    'encPassword',
    '',
    volatile: !_isOnMainIsolate,
  );

  /// Whether the user is logged in and has provided both passwords.
  /// Please ensure that the relevant Prefs are loaded before using this.
  bool get loggedIn =>
      username.value.isNotEmpty &&
      ncPassword.value.isNotEmpty &&
      encPassword.value.isNotEmpty;

  final key = SecureStow('key', '', volatile: !_isOnMainIsolate);
  final iv = SecureStow('iv', '', volatile: !_isOnMainIsolate);

  final pfp = PlainStow<Uint8List?>(
    'pfp',
    null,
    codec: const Base64StowCodec(),
    volatile: !_isOnMainIsolate,
  );
  final syncInBackground = PlainStow(
    'syncInBackground',
    true,
    volatile: !_isOnMainIsolate,
  );

  final appTheme = PlainStow(
    'appTheme',
    ThemeMode.system,
    codec: const EnumCodec(ThemeMode.values),
    volatile: !_isOnMainIsolate,
  );

  /// The type of platform to theme. Default value is [defaultTargetPlatform].
  final platform = PlainStow(
    'platform',
    defaultTargetPlatform,
    codec: const EnumCodec(TargetPlatform.values),
    volatile: !_isOnMainIsolate,
  );
  final layoutSize = PlainStow(
    'layoutSize',
    LayoutSize.auto,
    codec: LayoutSize.codec,
    volatile: !_isOnMainIsolate,
  );

  /// The accent color of the app. If null/0, Saber's curated default palette is used.
  final accentColor = PlainStow<Color?>(
    'accentColor',
    null,
    codec: const ColorCodec(),
    volatile: !_isOnMainIsolate,
  );
  /// One-time migration marker that clears upstream Saber's legacy yellow/amber
  /// accents so upgraded devices immediately adopt the porcelain-cobalt palette.
  final studentThemeV2Migrated = PlainStow(
    'studentThemeV2Migrated',
    false,
    volatile: !_isOnMainIsolate,
  );
  final studentThemeV3Migrated = PlainStow(
    'studentThemeV3Migrated',
    false,
    volatile: !_isOnMainIsolate,
  );

  /// Local offline study profile preferences (replaces Nextcloud account card).
  final localProfileName = PlainStow(
    'localProfileName',
    '我的学习笔记',
    volatile: !_isOnMainIsolate,
  );
  final localProfileBio = PlainStow(
    'localProfileBio',
    '离线专注 · 数据安全保存在本机',
    volatile: !_isOnMainIsolate,
  );
  final localProfileAvatarPath = PlainStow<String?>(
    'localProfileAvatarPath',
    null,
    volatile: !_isOnMainIsolate,
  );
  final hyperlegibleFont = PlainStow(
    'hyperlegibleFont',
    false,
    volatile: !_isOnMainIsolate,
  );

  final editorToolbarAlignment = PlainStow(
    'editorToolbarAlignment',
    AxisDirection.down,
    codec: const EnumCodec(AxisDirection.values),
    volatile: !_isOnMainIsolate,
  );
  final editorToolbarShowInFullscreen = PlainStow(
    'editorToolbarShowInFullscreen',
    true,
    volatile: !_isOnMainIsolate,
  );
  final inkProfiles = PlainStow('inkProfiles', '', volatile: !_isOnMainIsolate);
  final inkDock = PlainStow('inkDock', '', volatile: !_isOnMainIsolate);
  final deskSessions = PlainStow('deskSessions', '', volatile: !_isOnMainIsolate);
  final quickWheel = PlainStow('quickWheel', true, volatile: !_isOnMainIsolate);
  final pressInk = PlainStow('pressInk', true, volatile: !_isOnMainIsolate);
  final sideDouble = PlainStow('sideDouble', false, volatile: !_isOnMainIsolate);
  final tiltInk = PlainStow('tiltInk', false, volatile: !_isOnMainIsolate);
  // A previous version persisted the default-on ring. Opt back in explicitly.
  final hoverTip = PlainStow('penHoverPreview2', false, volatile: !_isOnMainIsolate);
  final palmGuard = PlainStow('palmGuard', true, volatile: !_isOnMainIsolate);
  final hideWritingBar = PlainStow('hideWritingBar', true, volatile: !_isOnMainIsolate);
  final liftPaper = PlainStow('liftPaper', false, volatile: !_isOnMainIsolate);
  final immersiveInk = PlainStow('immersiveInk', false, volatile: !_isOnMainIsolate);
  final paperCalibration = PlainStow('paperCalibration', 0.0, volatile: !_isOnMainIsolate);
  final nativeInk = PlainStow('nativeInk', true, volatile: !_isOnMainIsolate);
  final reviewGestures = PlainStow('reviewGestures', true, volatile: !_isOnMainIsolate);
  final loopSelect = PlainStow('loopSelect', false, volatile: !_isOnMainIsolate);
  final moveAcross = PlainStow('moveAcross', true, volatile: !_isOnMainIsolate);
  final redoGesture = PlainStow('redoGesture', true, volatile: !_isOnMainIsolate);
  final keepVersions = PlainStow('keepVersions', true, volatile: !_isOnMainIsolate);
  final alwaysPen = PlainStow('alwaysPen', false, volatile: !_isOnMainIsolate);
  final segmentCut = PlainStow('segmentCut', false, volatile: !_isOnMainIsolate);
  final stylusCalibration = PlainStow(
    'stylusCalibration', '', volatile: !_isOnMainIsolate,
  );
  final focusLeftHanded = PlainStow(
    'focusLeftHanded', false, volatile: !_isOnMainIsolate,
  );
  final focusMagnifier = PlainStow(
    'focusMagnifier', false, volatile: !_isOnMainIsolate,
  );
  final focusPrediction = PlainStow(
    'focusPrediction', true, volatile: !_isOnMainIsolate,
  );
  final focusCalibratedIntro = PlainStow(
    'focusCalibratedIntro', false, volatile: !_isOnMainIsolate,
  );
  final editorFingerDrawing = PlainStow(
    'editorFingerDrawing',
    true,
    volatile: !_isOnMainIsolate,
  );
  final editorAutoInvert = PlainStow(
    'editorAutoInvert',
    true,
    volatile: !_isOnMainIsolate,
  );
  final preferGreyscale = PlainStow(
    'preferGreyscale',
    false,
    volatile: !_isOnMainIsolate,
  );
  final editorPromptRename = PlainStow(
    'editorPromptRename',
    isDesktop,
    volatile: !_isOnMainIsolate,
  );
  final autosaveDelay = PlainStow(
    'autosaveDelay',
    3000,
    volatile: !_isOnMainIsolate,
  );
  final shapeRecognitionDelay = PlainStow(
    'shapeRecognitionDelay',
    500,
    volatile: !_isOnMainIsolate,
  );
  final autoStraightenLines = PlainStow(
    'autoStraightenLines',
    true,
    volatile: !_isOnMainIsolate,
  );
  /// Goodnotes-style hold-at-end on regular pens to snap into clean geometric
  /// shapes (lines, rectangles, circles, triangles) without switching tools.
  final holdToShape = PlainStow(
    'holdToShape',
    true,
    volatile: !_isOnMainIsolate,
  );

  /// Goodnotes-style scribble-to-erase on regular pens: scribbling back and
  /// forth over existing ink erases covered strokes in one step.
  final scribbleToErase = PlainStow(
    'scribbleToErase',
    true,
    volatile: !_isOnMainIsolate,
  );

  /// Post-stroke handwriting polish level (hook trimming, corner-preserving
  /// stabilization, and pressure smoothing).
  final handwritingBeautifyLevel = PlainStow(
    'handwritingBeautifyLevel',
    HandwritingBeautifyLevel.natural,
    codec: const EnumCodec(HandwritingBeautifyLevel.values),
    volatile: !_isOnMainIsolate,
  );

  /// Glass-screen stylus pressure curve mapping.
  final stylusPressureCurve = PlainStow(
    'stylusPressureCurve',
    StylusPressureCurve.balanced,
    codec: const EnumCodec(StylusPressureCurve.values),
    volatile: !_isOnMainIsolate,
  );

  /// Nib profile for Chinese calligraphy & STEM formula writing.
  final calligraphyNibProfile = PlainStow(
    'calligraphyNibProfile',
    CalligraphyNibProfile.roundPen,
    codec: const EnumCodec(CalligraphyNibProfile.values),
    volatile: !_isOnMainIsolate,
  );

  /// Automatically straightens highlighter strokes horizontally on lift-off.
  final straightHighlighter = PlainStow(
    'straightHighlighter',
    false,
    volatile: !_isOnMainIsolate,
  );

  final printPageIndicators = PlainStow(
    'printPageIndicators',
    false,
    volatile: !_isOnMainIsolate,
  );

  final maxImageSize = PlainStow<double>(
    'maxImageSize',
    1000,
    volatile: !_isOnMainIsolate,
  );

  final autoClearWhiteboardOnExit = PlainStow(
    'autoClearWhiteboardOnExit',
    false,
    volatile: !_isOnMainIsolate,
  );

  final disableEraserAfterUse = PlainStow(
    'disableEraserAfterUse',
    false,
    volatile: !_isOnMainIsolate,
  );
  final hideFingerDrawingToggle = PlainStow(
    'hideFingerDrawingToggle',
    false,
    volatile: !_isOnMainIsolate,
  );

  /// People don't know to turn off finger drawing when using a stylus,
  /// so we can do it automatically.
  final autoDisableFingerDrawingWhenStylusDetected = PlainStow(
    'autoDisableFingerDrawingWhenStylusDetected',
    true,
    volatile: !_isOnMainIsolate,
  );

  final recentColorsChronological = PlainStow(
    'recentColorsChronological',
    <String>[],
    volatile: !_isOnMainIsolate,
  );
  final recentColorsPositioned = PlainStow(
    'recentColorsPositioned',
    <String>[],
    volatile: !_isOnMainIsolate,
  );
  final pinnedColors = PlainStow(
    'pinnedColors',
    <String>[],
    volatile: !_isOnMainIsolate,
  );
  final recentColorsDontSavePresets = PlainStow(
    'dontSavePresetColors',
    false,
    volatile: !_isOnMainIsolate,
  );
  final recentColorsLength = PlainStow(
    'recentColorsLength',
    5,
    volatile: !_isOnMainIsolate,
  );

  final lastTool = PlainStow(
    'lastTool',
    ToolId.fountainPen,
    codec: ToolId.codec,
    volatile: !_isOnMainIsolate,
  );
  static StrokeOptions _strokeOptionsFromJson(Object json) =>
      StrokeOptions.fromJson(json as Map<String, dynamic>);
  final lastFountainPenOptions = PlainStow.json(
        'lastFountainPenProperties',
        Pen.fountainPenOptions,
        fromJson: _strokeOptionsFromJson,
        volatile: !_isOnMainIsolate,
      ),
      lastBallpointPenOptions = PlainStow.json(
        'lastBallpointPenProperties',
        Pen.ballpointPenOptions,
        fromJson: _strokeOptionsFromJson,
        volatile: !_isOnMainIsolate,
      ),
      lastHighlighterOptions = PlainStow.json(
        'lastHighlighterProperties',
        Pen.highlighterOptions,
        fromJson: _strokeOptionsFromJson,
        volatile: !_isOnMainIsolate,
      ),
      lastPencilOptions = PlainStow.json(
        'lastPencilProperties',
        Pen.pencilOptions,
        fromJson: _strokeOptionsFromJson,
        volatile: !_isOnMainIsolate,
      ),
      lastShapePenOptions = PlainStow.json(
        'lastShapePenProperties',
        Pen.shapePenOptions,
        fromJson: _strokeOptionsFromJson,
        volatile: !_isOnMainIsolate,
      );
  final lastFountainPenColor = PlainStow(
        'lastFountainPenColor',
        Colors.black.toARGB32(),
        volatile: !_isOnMainIsolate,
      ),
      lastBallpointPenColor = PlainStow(
        'lastBallpointPenColor',
        Colors.black.toARGB32(),
        volatile: !_isOnMainIsolate,
      ),
      lastHighlighterColor = PlainStow(
        'lastHighlighterColor',
        Colors.yellow.withAlpha(Highlighter.alpha).toARGB32(),
        volatile: !_isOnMainIsolate,
      ),
      lastPencilColor = PlainStow(
        'lastPencilColor',
        Colors.black.toARGB32(),
        volatile: !_isOnMainIsolate,
      ),
      lastShapePenColor = PlainStow(
        'lastShapePenColor',
        Colors.black.toARGB32(),
        volatile: !_isOnMainIsolate,
      );
  final pinnedNotes = PlainStow<List<String>>(
    'pinnedNotes',
    [],
    volatile: !_isOnMainIsolate,
  );
  /// JSON map of normalized folder path -> ARGB int for subtle subject dots.
  final folderColorsJson = PlainStow(
    'folderColorsJson',
    '{}',
    volatile: !_isOnMainIsolate,
  );
  final quickPenPresets = PlainStow<List<String>>(
    'quickPenPresets',
    [],
    volatile: !_isOnMainIsolate,
  );
  final noteBookmarks = PlainStow<List<String>>(
    'noteBookmarks',
    [],
    volatile: !_isOnMainIsolate,
  );

  /// Lightweight O(1) JSON cache mapping normalized note path ->
  /// `{"p": lastPageIndex, "t": totalPages}` for Home progress rings.
  final noteProgressJson = PlainStow(
    'noteProgressJson',
    '{}',
    volatile: !_isOnMainIsolate,
  );

  /// Recently active Editor document tabs for instant 1-tap switching.
  final openDocumentTabs = PlainStow<List<String>>(
    'openDocumentTabs',
    [],
    volatile: !_isOnMainIsolate,
  );
  final scratchpadLayout = PlainStow<String>(
    'scratchpadLayout',
    'auto',
    volatile: !_isOnMainIsolate,
  );
  final lastBackgroundPattern = PlainStow(
    'lastBackgroundPattern',
    CanvasBackgroundPattern.none,
    codec: const EnumCodec(CanvasBackgroundPattern.values),
    volatile: !_isOnMainIsolate,
  );
  static const defaultLineHeight = 40;
  static const defaultLineThickness = 3;
  final lastLineHeight = PlainStow(
    'lastLineHeight',
    defaultLineHeight,
    volatile: !_isOnMainIsolate,
  );
  final lastLineThickness = PlainStow(
    'lastLineThickness',
    defaultLineThickness,
    volatile: !_isOnMainIsolate,
  );
  final lastZoomLock = PlainStow(
        'lastZoomLock',
        false,
        volatile: !_isOnMainIsolate,
      ),
      lastSingleFingerPanLock = PlainStow(
        'lastSingleFingerPanLock',
        false,
        volatile: !_isOnMainIsolate,
      ),
      lastAxisAlignedPanLock = PlainStow(
        'lastAxisAlignedPanLock',
        false,
        volatile: !_isOnMainIsolate,
      );

  final homeLayout = PlainStow(
    'homeLayout',
    HomeLayout.masonryGrid,
    codec: HomeLayout.codec,
    volatile: !_isOnMainIsolate,
  );
  final browseSortMetric = PlainStow(
    'browseSortMetric',
    SortMetric.nameAToZ,
    codec: SortMetric.codec,
    volatile: !_isOnMainIsolate,
  );
  final recentFiles = PlainStow(
    'recentFiles',
    <String>[],
    volatile: !_isOnMainIsolate,
  );

  /// File paths that have been deleted locally
  final fileSyncAlreadyDeleted = PlainStow(
    'fileSyncAlreadyDeleted',
    <String>{},
    volatile: !_isOnMainIsolate,
  );

  /// File paths that are known to be corrupted on Nextcloud
  final fileSyncCorruptFiles = PlainStow(
    'fileSyncCorruptFiles',
    <String>{},
    volatile: !_isOnMainIsolate,
  );

  /// Set when we want to resync everything.
  /// Files on the server older than this date will be
  /// reuploaded with the local version.
  /// By default, we resync everything uploaded before v0.18.4, since uploads before then resulted in 0B files.
  final fileSyncResyncEverythingDate = PlainStow(
    'fileSyncResyncEverythingDate',
    DateTime.parse('2023-12-10T10:06:31.000Z'),
    codec: const DateTimeCodec(),
    volatile: !_isOnMainIsolate,
  );

  /// The last storage quota that was fetched from Nextcloud
  final lastStorageQuota = PlainStow<Quota?>(
    'lastStorageQuota',
    null,
    codec: const QuotaCodec(),
    volatile: !_isOnMainIsolate,
  );

  final shouldCheckForUpdates = PlainStow(
    'shouldCheckForUpdates',
    FlavorConfig.shouldCheckForUpdatesByDefault && !Platform.isLinux,
    volatile: !_isOnMainIsolate,
  );
  final shouldAlwaysAlertForUpdates = PlainStow(
    'shouldAlwaysAlertForUpdates',
    kDebugMode ? true : false,
    volatile: !_isOnMainIsolate,
  );

  final locale = PlainStow('locale', '', volatile: !_isOnMainIsolate);

  final sentryConsent = PlainStow(
    'sentryConsent',
    SentryConsent.unknown,
    codec: SentryConsent.codec,
    volatile: !_isOnMainIsolate,
  );

  @pragma('vm:platform-const')
  static final isDesktop =
      Platform.isLinux || Platform.isWindows || Platform.isMacOS;
}

/// An [Stow] that transforms the value of another [Stow].
class TransformedStow<T_in, T_out> extends Stow<dynamic, T_out, dynamic> {
  final Stow<dynamic, T_in, dynamic> parent;
  final T_out Function(T_in) transform;
  final T_in Function(T_out) reverseTransform;

  @override
  T_out get value => transform(parent.value);

  @override
  set value(T_out value) => parent.value = reverseTransform(value);

  new(this.parent, this.transform, this.reverseTransform)
    : super(parent.key, transform(parent.defaultValue), volatile: true) {
    parent.addListener(notifyListeners);
  }

  @override
  Future<dynamic> protectedRead() async => null;

  @override
  Future<void> protectedWrite(dynamic value) async {}

  @override
  String toString() {
    return 'TransformedPref<$T_in, $T_out>(from ${parent.key}, $value)';
  }

  @override
  void dispose() {
    parent.removeListener(notifyListeners);
    super.dispose();
  }
}
