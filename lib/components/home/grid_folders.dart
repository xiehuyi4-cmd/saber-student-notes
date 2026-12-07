import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/delete_folder_button.dart';
import 'package:saber/components/home/new_folder_dialog.dart';
import 'package:saber/components/home/rename_folder_button.dart';
import 'package:saber/components/theming/adaptive_icon.dart';
import 'package:saber/components/theming/tactile_press.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/extensions/list_extensions.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/student_folder_style.dart';
import 'package:saber/i18n/strings.g.dart';

class GridFolders extends StatelessWidget {
  const new({
    super.key,
    required this.isAtRoot,
    required this.onTap,
    required this.crossAxisCount,
    required this.createFolder,
    required this.renameFolder,
    required this.isFolderEmpty,
    required this.deleteFolder,
    required this.doesFolderExist,
    required this.folders,
    this.showNewFolderCard = true,
    this.currentDirPath = '',
    this.folderCounts = const <String, int>{},
  });

  final bool isAtRoot;
  final Function(String) onTap;
  final int crossAxisCount;

  final void Function(String) createFolder;
  final bool Function(String) doesFolderExist;
  final Future<void> Function(String oldName, String newName) renameFolder;
  final Future<bool> Function(String) isFolderEmpty;
  final Future<void> Function(String) deleteFolder;

  final List<String> folders;
  final bool showNewFolderCard;
  final String currentDirPath;
  final Map<String, int> folderCounts;

  @override
  Widget build(BuildContext context) {
    /// The cards that come before the actual folders
    final extraCards = <_FolderCardType>[
      if (!isAtRoot) .backFolder,
      if (showNewFolderCard) .newFolder,
    ];
    final parentNorm = StudentFolderStyle.normalizeFolderPath(currentDirPath);

    return SliverPadding(
      padding: const .symmetric(horizontal: 24, vertical: 8),
      sliver: SliverAlignedGrid.count(
        itemCount: folders.length + extraCards.length,
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
        itemBuilder: (context, index) {
          final cardType = extraCards.getOrNull(index) ?? .realFolder;
          final folderName = cardType == .realFolder
              ? folders[index - extraCards.length]
              : null;
          final fullPath = folderName != null
              ? StudentFolderStyle.normalizeFolderPath(
                  parentNorm.isEmpty ? '/$folderName' : '$parentNorm/$folderName',
                )
              : null;
          final count = folderName != null
              ? (folderCounts[fullPath] ?? folderCounts[folderName])
              : null;
          return _GridFolder(
            cardType: cardType,
            folderName: folderName,
            currentDirPath: parentNorm,
            fullFolderPath: fullPath,
            noteCount: count,
            createFolder: createFolder,
            doesFolderExist: doesFolderExist,
            renameFolder: renameFolder,
            isFolderEmpty: isFolderEmpty,
            deleteFolder: deleteFolder,
            onTap: onTap,
          );
        },
      ),
    );
  }
}

class _GridFolder extends StatefulWidget {
  const new({
    required this.cardType,
    required this.folderName,
    required this.currentDirPath,
    required this.fullFolderPath,
    required this.noteCount,
    required this.createFolder,
    required this.doesFolderExist,
    required this.renameFolder,
    required this.isFolderEmpty,
    required this.deleteFolder,
    required this.onTap,
  }) : assert(
         (folderName == null) ^ (cardType == .realFolder),
         'Real folders must specify a folder name',
       );

  final _FolderCardType cardType;
  final String? folderName;
  final String currentDirPath;
  final String? fullFolderPath;
  final int? noteCount;
  final void Function(String) createFolder;
  final bool Function(String) doesFolderExist;
  final Future<void> Function(String oldName, String newName) renameFolder;
  final Future<bool> Function(String) isFolderEmpty;
  final Future<void> Function(String) deleteFolder;
  final Function(String) onTap;

  @override
  State<_GridFolder> createState() => _GridFolderState();
}

class _GridFolderState extends State<_GridFolder> {
  final expanded = ValueNotifier(false);

  @override
  void dispose() {
    expanded.dispose();
    super.dispose();
  }

  Widget _buildFolderCard(BuildContext context, Color? subjectColor) {
    final colorScheme = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;
    final cardElevatedColor = Color.alphaBlend(
      colorScheme.primary.withValues(alpha: 0.05),
      colorScheme.surface,
    );
    final accentColor = subjectColor ?? colorScheme.primary;
    final realFolderTint = Color.alphaBlend(
      accentColor.withValues(alpha: isDark ? 0.20 : 0.11),
      colorScheme.surface,
    );

    return TactilePress(
      pressedScale: 0.98,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () {
            if (expanded.value) return;
            switch (widget.cardType) {
              case .newFolder:
                showDialog(
                  context: context,
                  builder: (context) => NewFolderDialog(
                    createFolder: widget.createFolder,
                    doesFolderExist: widget.doesFolderExist,
                  ),
                );
              case .backFolder:
                widget.onTap('..');
              case .realFolder:
                widget.onTap(widget.folderName!);
            }
          },
          onLongPress: widget.cardType == .realFolder
              ? () => expanded.value = !expanded.value
              : null,
          onSecondaryTap: widget.cardType == .realFolder
              ? () => expanded.value = !expanded.value
              : null,
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .start,
            children: [
              if (widget.cardType == .realFolder)
                Padding(
                  padding: const .only(left: 12),
                  child: SizedBox(
                    width: 34,
                    height: 6,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: accentColor.withValues(
                          alpha: isDark ? 0.55 : 0.36,
                        ),
                        borderRadius: const .vertical(top: .circular(5)),
                      ),
                    ),
                  ),
                ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: widget.cardType == .realFolder
                      ? Color.alphaBlend(
                          accentColor.withValues(alpha: isDark ? 0.08 : 0.045),
                          colorScheme.surface,
                        )
                      : colorScheme.surface,
                  borderRadius: const .all(.circular(kSaberCardRadius)),
                  border: Border.all(
                    color: widget.cardType == .realFolder
                        ? accentColor.withValues(alpha: isDark ? 0.22 : 0.18)
                        : colorScheme.outlineVariant.withValues(
                            alpha: isDark ? 0.45 : 0.75,
                          ),
                    width: 0.75,
                  ),
                  boxShadow: isDark ? null : kSaberSoftShadow,
                ),
                child: SizedBox(
                  height: 60,
                  child: Stack(
                    alignment: .center,
                    children: [
                      Padding(
                        padding: const .symmetric(horizontal: 14),
                        child: Row(
                          crossAxisAlignment: .center,
                          children: [
                            Tooltip(
                              message: switch (widget.cardType) {
                                .backFolder => t.home.backFolder,
                                .newFolder => t.home.newFolder.newFolder,
                                .realFolder => '',
                              },
                              child: Container(
                                width: 36,
                                height: 36,
                                alignment: .center,
                                decoration: BoxDecoration(
                                  color: widget.cardType == .realFolder
                                      ? realFolderTint
                                      : colorScheme.surfaceContainerHigh,
                                  borderRadius: const .all(.circular(10)),
                                ),
                                child: AdaptiveIcon(
                                  icon: switch (widget.cardType) {
                                    .backFolder => Icons.arrow_back_outlined,
                                    .newFolder =>
                                      Icons.create_new_folder_outlined,
                                    .realFolder => Icons.folder_rounded,
                                  },
                                  cupertinoIcon: switch (widget.cardType) {
                                    .backFolder => CupertinoIcons.back,
                                    .newFolder =>
                                      CupertinoIcons.folder_badge_plus,
                                    .realFolder => CupertinoIcons.folder_fill,
                                  },
                                  size: 19,
                                  color: widget.cardType == .realFolder
                                      ? accentColor
                                      : colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                switch (widget.cardType) {
                                  .backFolder => t.home.backFolder,
                                  .newFolder => t.home.newFolder.newFolder,
                                  .realFolder => widget.folderName!,
                                },
                                maxLines: 1,
                                overflow: .ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: widget.cardType == .realFolder
                                      ? .w600
                                      : .w400,
                                  color: widget.cardType == .realFolder
                                      ? colorScheme.onSurface
                                      : colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            if (widget.cardType == .realFolder &&
                                widget.noteCount != null) ...[
                              const SizedBox(width: 8),
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: accentColor.withValues(
                                    alpha: isDark ? 0.22 : 0.11,
                                  ),
                                  borderRadius: const .all(.circular(8)),
                                ),
                                child: Padding(
                                  padding: const .symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  child: Text(
                                    '${widget.noteCount}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: .w600,
                                      color: accentColor,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                  if (widget.cardType == .realFolder)
                    Positioned.fill(
                      child: ValueListenableBuilder(
                        valueListenable: expanded,
                        builder: (context, isExpanded, child) => AnimatedOpacity(
                          opacity: isExpanded ? 1 : 0,
                          duration: kSaberAnimDuration,
                          curve: kSaberAnimCurve,
                          child: IgnorePointer(
                            ignoring: !isExpanded,
                            child: child!,
                          ),
                        ),
                        child: GestureDetector(
                          onTap: () => expanded.value = !expanded.value,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: cardElevatedColor.withValues(alpha: 0.96),
                              borderRadius: const .all(
                                .circular(kSaberCardRadius),
                              ),
                            ),
                            child: Padding(
                              padding: const .symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              child: FittedBox(
                                fit: .scaleDown,
                                child: Column(
                                  mainAxisSize: .min,
                                  mainAxisAlignment: .center,
                                  children: [
                                    IconButtonTheme(
                                      data: IconButtonThemeData(
                                        style: IconButton.styleFrom(
                                          tapTargetSize: .shrinkWrap,
                                          minimumSize: const Size(28, 28),
                                          fixedSize: const Size(28, 28),
                                          iconSize: 17,
                                          padding: .zero,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: .min,
                                        mainAxisAlignment: .center,
                                        children: [
                                          RenameFolderButton(
                                            folderName: widget.folderName!,
                                            doesFolderExist:
                                                widget.doesFolderExist,
                                            renameFolder: (String newName) async {
                                              final oldFull =
                                                  widget.fullFolderPath;
                                              await widget.renameFolder(
                                                widget.folderName!,
                                                newName,
                                              );
                                              if (oldFull != null) {
                                                final newFull =
                                                    StudentFolderStyle.normalizeFolderPath(
                                                      widget
                                                              .currentDirPath
                                                              .isEmpty
                                                          ? '/$newName'
                                                          : '${widget.currentDirPath}/$newName',
                                                    );
                                                StudentFolderStyle.renameFolderKey(
                                                  oldFull,
                                                  newFull,
                                                );
                                              }
                                              expanded.value = false;
                                            },
                                          ),
                                          const SizedBox(width: 8),
                                          DeleteFolderButton(
                                            folderName: widget.folderName!,
                                            deleteFolder: (String folderName) async {
                                              await widget.deleteFolder(
                                                folderName,
                                              );
                                              expanded.value = false;
                                            },
                                            isFolderEmpty: widget.isFolderEmpty,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      mainAxisSize: .min,
                                      mainAxisAlignment: .center,
                                      children: [
                                        for (
                                          var i = 0;
                                          i < StudentFolderStyle.palette.length;
                                          i++
                                        ) ...[
                                          if (i > 0) const SizedBox(width: 6),
                                          _SubjectColorDot(
                                            preset:
                                                StudentFolderStyle.palette[i],
                                            selected:
                                                accentColor.toARGB32() ==
                                                StudentFolderStyle
                                                    .palette[i]
                                                    .color
                                                    .toARGB32(),
                                            onTap: () {
                                              final full =
                                                  widget.fullFolderPath;
                                              if (full != null) {
                                                StudentFolderStyle.setColor(
                                                  full,
                                                  StudentFolderStyle
                                                      .palette[i]
                                                      .color,
                                                );
                                              }
                                            },
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.cardType != .realFolder || widget.fullFolderPath == null) {
      return _buildFolderCard(context, null);
    }
    final defaultPrimary = ColorScheme.of(context).primary;
    return ValueListenableBuilder<String>(
      valueListenable: stows.folderColorsJson,
      builder: (context, _, _) {
        final subjectColor = StudentFolderStyle.dotColorFor(
          widget.fullFolderPath!,
          defaultPrimary,
        );
        return _buildFolderCard(context, subjectColor);
      },
    );
  }
}

class _SubjectColorDot extends StatelessWidget {
  const new({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final ({String name, Color color}) preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surface = ColorScheme.of(context).surface;
    return Tooltip(
      message: preset.name,
      child: GestureDetector(
        behavior: .opaque,
        onTap: onTap,
        child: SizedBox(
          width: 16,
          height: 16,
          child: Center(
            child: SizedBox(
              width: 14,
              height: 14,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: preset.color,
                  shape: .circle,
                  border: selected
                      ? Border.all(color: surface, width: 2)
                      : null,
                  boxShadow: selected
                      ? [
                          BoxShadow(
                            color: preset.color.withValues(alpha: 0.45),
                            spreadRadius: 1,
                          ),
                        ]
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _FolderCardType { backFolder, newFolder, realFolder }
