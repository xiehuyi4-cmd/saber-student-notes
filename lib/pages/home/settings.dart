import 'dart:io';

import 'package:collapsible/collapsible.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/trash_dialog.dart';
import 'package:saber/components/navbar/responsive_navbar.dart';
import 'package:saber/components/settings/app_info.dart';
import 'package:saber/components/settings/local_study_profile.dart';
import 'package:saber/components/settings/settings_button.dart';
import 'package:saber/components/settings/settings_color.dart';
import 'package:saber/components/settings/settings_directory_selector.dart';
import 'package:saber/components/settings/settings_dropdown.dart';
import 'package:saber/components/settings/settings_selection.dart';
import 'package:saber/components/settings/settings_sentry.dart';
import 'package:saber/components/settings/settings_subtitle.dart';
import 'package:saber/components/settings/settings_switch.dart';
import 'package:saber/components/settings/update_manager.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/components/theming/adaptive_toggle_buttons.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/components/theming/uni_icon.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/is_this_a_test.dart';
import 'package:saber/data/locales.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/sentry/sentry_init.dart';
import 'package:saber/data/student_backup.dart';
import 'package:saber/data/tools/handwriting_beautifier.dart';
import 'package:saber/data/tools/shape_pen.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:stow/stow.dart';

class SettingsPage extends StatefulWidget {
  const new({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();

  static Future<bool?> showResetDialog({
    required BuildContext context,
    required Stow pref,
    required String prefTitle,
  }) async {
    if (pref.value == pref.defaultValue) return null;
    return await showDialog(
      context: context,
      builder: (context) => AdaptiveAlertDialog(
        title: Text(t.settings.reset.title),
        content: Text(prefTitle),
        actions: [
          CupertinoDialogAction(
            onPressed: () {
              Navigator.of(context).pop(false);
            },
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () {
              pref.value = pref.defaultValue;
              Navigator.of(context).pop(true);
            },
            child: Text(t.settings.reset.button),
          ),
        ],
      ),
    );
  }
}

abstract class _SettingsStows {
  static final appTheme = TransformedStow(
    stows.appTheme,
    (ThemeMode value) => value.index,
    (int value) => ThemeMode.values[value],
  );

  static final platform = TransformedStow(
    stows.platform,
    (TargetPlatform value) => value.index,
    (int value) => TargetPlatform.values[value],
  );

  static final layoutSize = TransformedStow(
    stows.layoutSize,
    (LayoutSize value) => value.index,
    (int value) => LayoutSize.values[value],
  );

  static final editorToolbarAlignment = TransformedStow(
    stows.editorToolbarAlignment,
    (AxisDirection value) => value.index,
    (int value) => AxisDirection.values[value],
  );

  static final handwritingBeautifyLevel = TransformedStow(
    stows.handwritingBeautifyLevel,
    (HandwritingBeautifyLevel value) => value.index,
    (int value) => HandwritingBeautifyLevel.values[value],
  );
}

class _SettingsPageState extends State<SettingsPage> {
  late TargetPlatform platform;

  @override
  void initState() {
    stows.locale.addListener(onChanged);
    UpdateManager.status.addListener(onChanged);
    super.initState();
  }

  void onChanged() {
    setState(() {});
  }

  // In tests, pretend the current platform is the defaultTargetPlatform
  bool get usesCupertinoByDefault =>
      switch (isThisATest ? platform : defaultTargetPlatform) {
        .iOS => true,
        .macOS => true,
        _ => false,
      };
  bool get usesYaruByDefault =>
      switch (isThisATest ? platform : defaultTargetPlatform) {
        .linux => true,
        _ => false,
      };
  bool get usesMaterialByDefault =>
      !usesCupertinoByDefault && !usesYaruByDefault;

  static const cupertinoDirectionIcons = [
    CupertinoIcons.arrow_up_to_line,
    CupertinoIcons.arrow_right_to_line,
    CupertinoIcons.arrow_down_to_line,
    CupertinoIcons.arrow_left_to_line,
  ];
  static const materialDirectionIcons = [
    Icons.north,
    Icons.east,
    Icons.south,
    Icons.west,
  ];

  Future<void> _exportFullBackup() async {
    try {
      final result = await StudentBackup.createBackupZip();
      final now = DateTime.now();
      String pad(int n) => n.toString().padLeft(2, '0');
      final fileName =
          'Saber-备份-${now.year}${pad(now.month)}${pad(now.day)}-${pad(now.hour)}${pad(now.minute)}.zip';
      if (!mounted) return;
      await FileManager.exportFile(
        fileName,
        result.bytes,
        isImage: false,
        context: context,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '已打包备份：${result.noteFileCount} 个笔记文件，${result.reviewFileCount} 个错题文件',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('备份失败：$e')));
      }
    }
  }

  Future<void> _restoreFullBackup() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('从备份 ZIP 恢复'),
        content: const Text('恢复会将备份中的全部笔记和错题导入本机；同名文件会被备份版本覆盖，确认继续吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('选择备份文件'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['zip'],
      );
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      if (bytes.isEmpty) {
        throw StateError('无法读取所选 ZIP 文件');
      }
      final restored = await StudentBackup.restoreBackupZip(bytes);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '恢复完成：已导入 ${restored.restoredNotes} 个笔记文件，${restored.restoredReview} 个错题文件',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('恢复失败：$e')));
      }
    }
  }

  List<Widget> _sections(bool dark, List<Widget> rows) {
    final result = <Widget>[];
    var items = <Widget>[];
    void finish() {
      if (items.isEmpty) return;
      result.add(
        Material(
          color: dark ? const Color(0xff222527) : Colors.white,
          borderRadius: const BorderRadius.all(Radius.circular(12)),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: items,
          ),
        ),
      );
      items = <Widget>[];
    }

    for (final entry in rows) {
      if (entry is SettingsSubtitle) {
        finish();
        result.add(entry);
      } else {
        items.add(entry);
      }
    }
    finish();
    result.add(
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 22),
        child: Center(child: AppInfo()),
      ),
    );
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    platform = Theme.of(context).platform;
    final cupertino = platform.isCupertino;

    final requiresManualUpdates = FlavorConfig.appStore.isEmpty;

    final materialIcon = switch (defaultTargetPlatform) {
      .windows => FontAwesomeIcons.windows,
      _ => Icons.android,
    };

    final dark = Theme.of(context).brightness == Brightness.dark;
    final paper = dark ? const Color(0xff181a1c) : const Color(0xfff7f8f8);
    return Scaffold(
      backgroundColor: paper,
      body: LayoutBuilder(
        builder: (context, bounds) {
          final wide = bounds.maxWidth >= 640;
          final gutter = ((bounds.maxWidth - 850) / 2).clamp(
            wide ? 40.0 : 12.0,
            double.infinity,
          );
          return CustomScrollView(
            slivers: [
              SliverAppBar(
                toolbarHeight: wide ? 88 : 64,
                pinned: true,
                scrolledUnderElevation: 0,
                backgroundColor: paper,
                titleSpacing: gutter,
                title: Text(
                  t.home.titles.settings,
                  style: TextStyle(
                    fontSize: wide ? 28 : 22,
                    fontWeight: .w600,
                    letterSpacing: -0.4,
                    color: colorScheme.onSurface,
                  ),
                ),
                actions: [
                  if (UpdateManager.status.value != .upToDate)
                    IconButton(
                      tooltip: t.home.tooltips.showUpdateDialog,
                      icon: const Icon(Icons.system_update),
                      onPressed: () {
                        UpdateManager.showUpdateDialog(
                          context,
                          userTriggered: true,
                        );
                      },
                    ),
                  SizedBox(width: gutter),
                ],
              ),
              SliverSafeArea(
                top: false,
                sliver: SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  sliver: SliverList.list(
                    children: _sections(dark, [
                      LocalStudyProfileCard(onBackup: _exportFullBackup),
                      SettingsSubtitle(
                        subtitle: t.settings.prefCategories.general,
                      ),
                      SettingsDropdown(
                        title: t.settings.prefLabels.locale,
                        icon: cupertino ? CupertinoIcons.globe : Icons.language,
                        pref: stows.locale,
                        options: [
                          ToggleButtonsOption(
                            '',
                            Text(t.settings.systemLanguage),
                          ),
                          ...AppLocaleUtils.supportedLocales.map((locale) {
                            final localeCode = locale.toLanguageTag();
                            final localeName = localeNames[localeCode];
                            assert(
                              localeName != null,
                              'Missing locale name for $localeCode',
                            );
                            return ToggleButtonsOption(
                              localeCode,
                              Text(localeName ?? localeCode),
                            );
                          }),
                        ],
                      ),
                      SettingsSelection(
                        title: t.settings.prefLabels.appTheme,
                        iconBuilder: (i) {
                          if (i == ThemeMode.system.index)
                            return Icons.brightness_auto;
                          if (i == ThemeMode.light.index)
                            return Icons.light_mode;
                          if (i == ThemeMode.dark.index) return Icons.dark_mode;
                          return null;
                        },
                        pref: _SettingsStows.appTheme,
                        optionsWidth: 60,
                        options: [
                          ToggleButtonsOption(
                            ThemeMode.system.index,
                            Icon(
                              Icons.brightness_auto,
                              semanticLabel: t.settings.themeModes.system,
                            ),
                          ),
                          ToggleButtonsOption(
                            ThemeMode.light.index,
                            Icon(
                              Icons.light_mode,
                              semanticLabel: t.settings.themeModes.light,
                            ),
                          ),
                          ToggleButtonsOption(
                            ThemeMode.dark.index,
                            Icon(
                              Icons.dark_mode,
                              semanticLabel: t.settings.themeModes.dark,
                            ),
                          ),
                        ],
                      ),
                      SettingsSelection(
                        title: t.settings.prefLabels.platform,
                        iconBuilder: (i) => switch (stows.platform.value) {
                          .iOS || .macOS => Icons.apple,
                          .linux => FontAwesomeIcons.ubuntu,
                          _ => materialIcon,
                        },
                        pref: _SettingsStows.platform,
                        optionsWidth: 60,
                        options: [
                          ToggleButtonsOption(
                            () {
                              if (usesMaterialByDefault)
                                return defaultTargetPlatform.index;
                              return TargetPlatform.android.index;
                            }(),
                            UniIcon(materialIcon, semanticLabel: 'Material'),
                          ),
                          ToggleButtonsOption(
                            () {
                              // Hack to allow screenshot golden tests
                              if (kDebugMode &&
                                  stows.platform.value.isCupertino)
                                return stows.platform.value.index;
                              if (usesCupertinoByDefault)
                                return defaultTargetPlatform.index;
                              return TargetPlatform.iOS.index;
                            }(),
                            const Icon(Icons.apple, semanticLabel: 'Cupertino'),
                          ),
                          ToggleButtonsOption(
                            () {
                              if (usesYaruByDefault)
                                return defaultTargetPlatform.index;
                              return TargetPlatform.linux.index;
                            }(),
                            const UniIcon(
                              FontAwesomeIcons.ubuntu,
                              semanticLabel: 'Yaru',
                            ),
                          ),
                        ],
                      ),
                      SettingsSelection(
                        title: t.settings.prefLabels.layoutSize,
                        subtitle: switch (stows.layoutSize.value) {
                          .auto => t.settings.layoutSizes.auto,
                          .phone => t.settings.layoutSizes.phone,
                          .tablet => t.settings.layoutSizes.tablet,
                        },
                        afterChange: (_) => setState(() {}),
                        iconBuilder: (i) => switch (LayoutSize.values[i]) {
                          .auto => Icons.aspect_ratio,
                          .phone => Icons.smartphone,
                          .tablet => Icons.tablet,
                        },
                        pref: _SettingsStows.layoutSize,
                        optionsWidth: 60,
                        options: [
                          ToggleButtonsOption(
                            LayoutSize.auto.index,
                            Icon(
                              Icons.aspect_ratio,
                              semanticLabel: t.settings.layoutSizes.auto,
                            ),
                          ),
                          ToggleButtonsOption(
                            LayoutSize.phone.index,
                            Icon(
                              Icons.smartphone,
                              semanticLabel: t.settings.layoutSizes.phone,
                            ),
                          ),
                          ToggleButtonsOption(
                            LayoutSize.tablet.index,
                            Icon(
                              Icons.tablet,
                              semanticLabel: t.settings.layoutSizes.tablet,
                            ),
                          ),
                        ],
                      ),
                      SettingsColor(
                        title: t.settings.prefLabels.customAccentColor,
                        icon: Icons.colorize,
                        pref: stows.accentColor,
                      ),
                      SettingsSwitch(
                        title: t.settings.prefLabels.hyperlegibleFont,
                        subtitle: t.settings.prefDescriptions.hyperlegibleFont,
                        iconBuilder: (b) {
                          if (b)
                            return cupertino
                                ? CupertinoIcons.textformat
                                : Icons.font_download;
                          return cupertino
                              ? CupertinoIcons.textformat_alt
                              : Icons.font_download_off;
                        },
                        pref: stows.hyperlegibleFont,
                      ),

                      SettingsSubtitle(
                        subtitle: t.settings.prefCategories.writing,
                      ),
                      SettingsSwitch(
                        title: t.settings.prefLabels.preferGreyscale,
                        subtitle: t.settings.prefDescriptions.preferGreyscale,
                        iconBuilder: (b) {
                          return b
                              ? Icons.monochrome_photos
                              : Icons.enhance_photo_translate;
                        },
                        pref: stows.preferGreyscale,
                      ),
                      SettingsSwitch(
                        title: t.settings.prefLabels.autoClearWhiteboardOnExit,
                        subtitle: t
                            .settings
                            .prefDescriptions
                            .autoClearWhiteboardOnExit,
                        icon: Icons.cleaning_services,
                        pref: stows.autoClearWhiteboardOnExit,
                      ),
                      SettingsSwitch(
                        title: t.settings.prefLabels.disableEraserAfterUse,
                        subtitle:
                            t.settings.prefDescriptions.disableEraserAfterUse,
                        icon: FontAwesomeIcons.eraser,
                        pref: stows.disableEraserAfterUse,
                      ),
                      ValueListenableBuilder(
                        valueListenable: stows.hideFingerDrawingToggle,
                        builder: (context, _, _) {
                          return SettingsSwitch(
                            title:
                                t.settings.prefLabels.hideFingerDrawingToggle,
                            subtitle: () {
                              if (!stows.hideFingerDrawingToggle.value) {
                                return t
                                    .settings
                                    .prefDescriptions
                                    .hideFingerDrawing
                                    .shown;
                              } else if (stows.editorFingerDrawing.value) {
                                return t
                                    .settings
                                    .prefDescriptions
                                    .hideFingerDrawing
                                    .fixedOn;
                              } else {
                                return t
                                    .settings
                                    .prefDescriptions
                                    .hideFingerDrawing
                                    .fixedOff;
                              }
                            }(),
                            icon: CupertinoIcons.hand_draw_fill,
                            pref: stows.hideFingerDrawingToggle,
                          );
                        },
                      ),
                      ValueListenableBuilder(
                        valueListenable: stows.hideFingerDrawingToggle,
                        builder: (context, hideFingerDrawing, _) {
                          return Collapsible(
                            collapsed: hideFingerDrawing,
                            axis: .vertical,
                            child: SettingsSwitch(
                              title: t
                                  .settings
                                  .prefLabels
                                  .autoDisableFingerDrawingWhenStylusDetected,
                              subtitle: t
                                  .settings
                                  .prefDescriptions
                                  .autoDisableFingerDrawingWhenStylusDetected,
                              icon: CupertinoIcons.pencil,
                              pref: stows
                                  .autoDisableFingerDrawingWhenStylusDetected,
                            ),
                          );
                        },
                      ),

                      SettingsSubtitle(
                        subtitle: t.settings.prefCategories.editor,
                      ),
                      SettingsSelection(
                        title: t.settings.prefLabels.editorToolbarAlignment,
                        subtitle:
                            t.settings.axisDirections[_SettingsStows
                                .editorToolbarAlignment
                                .value],
                        iconBuilder: (num i) {
                          if (i is! int || i >= materialDirectionIcons.length)
                            return null;
                          return cupertino
                              ? cupertinoDirectionIcons[i]
                              : materialDirectionIcons[i];
                        },
                        pref: _SettingsStows.editorToolbarAlignment,
                        optionsWidth: 60,
                        options: [
                          for (final AxisDirection direction
                              in AxisDirection.values)
                            ToggleButtonsOption(
                              direction.index,
                              Icon(
                                cupertino
                                    ? cupertinoDirectionIcons[direction.index]
                                    : materialDirectionIcons[direction.index],
                                semanticLabel:
                                    t.settings.axisDirections[direction.index],
                              ),
                            ),
                        ],
                        afterChange: (_) => setState(() {}),
                      ),
                      SettingsSwitch(
                        title:
                            t.settings.prefLabels.editorToolbarShowInFullscreen,
                        icon: cupertino
                            ? CupertinoIcons.fullscreen
                            : Icons.fullscreen,
                        pref: stows.editorToolbarShowInFullscreen,
                      ),
                      SettingsSwitch(
                        title: t.settings.prefLabels.editorAutoInvert,
                        iconBuilder: (b) {
                          return b
                              ? Icons.invert_colors_on
                              : Icons.invert_colors_off;
                        },
                        pref: stows.editorAutoInvert,
                      ),
                      SettingsSwitch(
                        title: t.settings.prefLabels.editorPromptRename,
                        subtitle:
                            t.settings.prefDescriptions.editorPromptRename,
                        iconBuilder: (b) {
                          if (b)
                            return cupertino
                                ? CupertinoIcons.keyboard
                                : Icons.keyboard;
                          return cupertino
                              ? CupertinoIcons.keyboard_chevron_compact_down
                              : Icons.keyboard_hide;
                        },
                        pref: stows.editorPromptRename,
                      ),
                      SettingsSwitch(
                        title:
                            t.settings.prefLabels.recentColorsDontSavePresets,
                        icon: Icons.palette,
                        pref: stows.recentColorsDontSavePresets,
                      ),
                      SettingsSelection(
                        title: t.settings.prefLabels.recentColorsLength,
                        icon: Icons.history,
                        pref: stows.recentColorsLength,
                        options: const [
                          ToggleButtonsOption(5, Text('5')),
                          ToggleButtonsOption(10, Text('10')),
                        ],
                      ),
                      SettingsSwitch(
                        title: t.settings.prefLabels.printPageIndicators,
                        subtitle:
                            t.settings.prefDescriptions.printPageIndicators,
                        icon: Icons.numbers,
                        pref: stows.printPageIndicators,
                      ),
                      SettingsSubtitle(
                        subtitle: t.settings.prefCategories.performance,
                      ),
                      SettingsSelection(
                        title: t.settings.prefLabels.maxImageSize,
                        subtitle: t.settings.prefDescriptions.maxImageSize,
                        icon: Icons.photo_size_select_large,
                        pref: stows.maxImageSize,
                        options: const <ToggleButtonsOption<double>>[
                          ToggleButtonsOption(500, Text('500')),
                          ToggleButtonsOption(1000, Text('1000')),
                          ToggleButtonsOption(2000, Text('2000')),
                        ],
                      ),
                      SettingsSelection(
                        title: t.settings.prefLabels.autosave,
                        subtitle: t.settings.prefDescriptions.autosave,
                        icon: Icons.save,
                        pref: stows.autosaveDelay,
                        options: [
                          const ToggleButtonsOption(3000, Text('3s')),
                          const ToggleButtonsOption(5000, Text('5s')),
                          const ToggleButtonsOption(10000, Text('10s')),
                          ToggleButtonsOption(
                            -1,
                            Text(t.settings.autosaveDisabled),
                          ),
                        ],
                      ),
                      SettingsSelection(
                        title: t.settings.prefLabels.shapeRecognitionDelay,
                        subtitle:
                            t.settings.prefDescriptions.shapeRecognitionDelay,
                        icon: FontAwesomeIcons.shapes,
                        pref: stows.shapeRecognitionDelay,
                        options: [
                          const ToggleButtonsOption(500, Text('0.5s')),
                          const ToggleButtonsOption(1000, Text('1s')),
                          ToggleButtonsOption(
                            -1,
                            Text(t.settings.shapeRecognitionDisabled),
                          ),
                        ],
                        afterChange: (ms) {
                          ShapePen.debounceDuration =
                              ShapePen.getDebounceFromPref();
                        },
                      ),
                      SettingsSwitch(
                        title: t.settings.prefLabels.autoStraightenLines,
                        subtitle:
                            t.settings.prefDescriptions.autoStraightenLines,
                        icon: Icons.straighten,
                        pref: stows.autoStraightenLines,
                      ),
                      SettingsSwitch(
                        title: '画完停顿自动规整图形',
                        subtitle:
                            '用普通笔画出直线、圆、矩形或三角形后，笔尖停顿片刻即自动吸附为标准图形（无需切换图形笔）',
                        icon: Icons.auto_fix_normal_outlined,
                        pref: stows.holdToShape,
                      ),
                      SettingsSwitch(
                        title: '涂抹擦除（Goodnotes 手势）',
                        subtitle: '用普通笔在错字上来回涂抹即可直接擦除底层笔迹，无需切换橡皮擦，支持单步撤销',
                        icon: Icons.cleaning_services_outlined,
                        pref: stows.scribbleToErase,
                      ),
                      SettingsSelection(
                        title: '手写字体美化',
                        subtitle:
                            stows.handwritingBeautifyLevel.value.description,
                        afterChange: (_) => setState(() {}),
                        icon: Icons.auto_fix_high_outlined,
                        pref: _SettingsStows.handwritingBeautifyLevel,
                        optionsWidth: 78,
                        options: [
                          for (final level in HandwritingBeautifyLevel.values)
                            ToggleButtonsOption(level.index, Text(level.label)),
                        ],
                      ),
                      SettingsSubtitle(
                        subtitle: t.settings.prefCategories.advanced,
                      ),
                      SettingsButton(
                        title: '回收站（恢复误删笔记）',
                        subtitle: '查看、还原或清空已删除的笔记',
                        icon: Icons.delete_outline,
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => const TrashDialog(),
                        ),
                      ),
                      SettingsButton(
                        title: '跨设备同步',
                        subtitle: '可选，用 Nextcloud 同步笔记。错题记录可通过 ZIP 迁移',
                        icon: Icons.cloud_sync_outlined,
                        onPressed: () => context.push(RoutePaths.login),
                      ),
                      SettingsButton(
                        title: '一键备份全部笔记与错题 (.zip)',
                        subtitle: '导出所有手写笔记、PDF 资源与错题复习记录到本地或云盘',
                        icon: Icons.archive_outlined,
                        onPressed: _exportFullBackup,
                      ),
                      SettingsButton(
                        title: '从备份 ZIP 恢复笔记与错题',
                        subtitle: '导入先前导出的 Saber 全量备份压缩包',
                        icon: Icons.restore_page_outlined,
                        onPressed: _restoreFullBackup,
                      ),
                      SettingsButton(
                        title: '检查应用更新（GitHub Release）',
                        subtitle: '从 xiehuyi4-cmd/saber-student-notes 检查最新版本',
                        icon: Icons.system_update,
                        onPressed: () => UpdateManager.showUpdateDialog(
                          context,
                          userTriggered: true,
                        ),
                      ),
                      if (isSentryAvailable) const SettingsSentryConsent(),
                      if (Platform.isAndroid)
                        SettingsDirectorySelector(
                          title: t.settings.prefLabels.customDataDir,
                          icon: Icons.folder,
                        ),
                      if (Platform.isWindows ||
                          Platform.isLinux ||
                          Platform.isMacOS)
                        SettingsButton(
                          title: t.settings.openDataDir,
                          icon: Icons.folder_open,
                          onPressed: () {
                            if (Platform.isWindows) {
                              Process.run('explorer', [
                                FileManager.documentsDirectory,
                              ]);
                            } else if (Platform.isLinux) {
                              Process.run('xdg-open', [
                                FileManager.documentsDirectory,
                              ]);
                            } else if (Platform.isMacOS) {
                              Process.run('open', [
                                FileManager.documentsDirectory,
                              ]);
                            }
                          },
                        ),
                      if (requiresManualUpdates ||
                          stows.shouldCheckForUpdates.value !=
                              stows.shouldCheckForUpdates.defaultValue) ...[
                        SettingsSwitch(
                          title: t.settings.prefLabels.shouldCheckForUpdates,
                          icon: Icons.system_update,
                          pref: stows.shouldCheckForUpdates,
                          afterChange: (_) => setState(() {}),
                        ),
                        Collapsible(
                          collapsed: !stows.shouldCheckForUpdates.value,
                          axis: .vertical,
                          child: SettingsSwitch(
                            title: t
                                .settings
                                .prefLabels
                                .shouldAlwaysAlertForUpdates,
                            subtitle: t
                                .settings
                                .prefDescriptions
                                .shouldAlwaysAlertForUpdates,
                            icon: Icons.system_security_update_warning,
                            pref: stows.shouldAlwaysAlertForUpdates,
                          ),
                        ),
                      ],
                      SettingsButton(
                        title: t.logs.viewLogs,
                        subtitle: t.logs.debuggingInfo,
                        icon: Icons.receipt_long,
                        onPressed: () => context.push(RoutePaths.logs),
                      ),
                    ]),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    stows.locale.removeListener(onChanged);
    UpdateManager.status.removeListener(onChanged);
    super.dispose();
  }
}
