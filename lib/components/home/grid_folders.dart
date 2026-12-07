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

  @override
  Widget build(BuildContext context) {
    /// The cards that come before the actual folders
    final extraCards = <_FolderCardType>[
      if (!isAtRoot) .backFolder,
      .newFolder,
    ];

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
          return _GridFolder(
            cardType: cardType,
            folderName: folderName,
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
  ValueNotifier<bool> expanded = ValueNotifier(false);

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;
    final cardElevatedColor = Color.alphaBlend(
      colorScheme.primary.withValues(alpha: 0.05),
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
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: const .all(.circular(kSaberCardRadius)),
              border: isDark
                  ? Border.all(
                      color: colorScheme.onSurface.withValues(alpha: 0.08),
                      width: 0.75,
                    )
                  : null,
              boxShadow: isDark ? null : kSaberSoftShadow,
            ),
            child: SizedBox(
              height: 60,
              child: Stack(
                alignment: .center,
                children: [
                  Padding(
                    padding: const .symmetric(horizontal: 16),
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
                                  ? colorScheme.primaryContainer
                                  : colorScheme.surfaceContainerHigh,
                              borderRadius: const .all(
                                .circular(kSaberCardRadius),
                              ),
                            ),
                            child: AdaptiveIcon(
                              icon: switch (widget.cardType) {
                                .backFolder => Icons.arrow_back_outlined,
                                .newFolder => Icons.create_new_folder_outlined,
                                .realFolder => Icons.folder_outlined,
                              },
                              cupertinoIcon: switch (widget.cardType) {
                                .backFolder => CupertinoIcons.back,
                                .newFolder =>
                                  CupertinoIcons.folder_badge_plus,
                                .realFolder => CupertinoIcons.folder,
                              },
                              size: 19,
                              color: widget.cardType == .realFolder
                                  ? colorScheme.primary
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
                                  ? .w500
                                  : .w400,
                              color: widget.cardType == .realFolder
                                  ? colorScheme.onSurface
                                  : colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.cardType == .realFolder)
                    Positioned.fill(
                      child: ValueListenableBuilder(
                        valueListenable: expanded,
                        builder: (context, expanded, child) => AnimatedOpacity(
                          opacity: expanded ? 1 : 0,
                          duration: kSaberAnimDuration,
                          curve: kSaberAnimCurve,
                          child: IgnorePointer(
                            ignoring: !expanded,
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
                            child: Row(
                              mainAxisAlignment: .center,
                              children: [
                                RenameFolderButton(
                                  folderName: widget.folderName!,
                                  doesFolderExist: widget.doesFolderExist,
                                  renameFolder: (String folderName) async {
                                    await widget.renameFolder(
                                      widget.folderName!,
                                      folderName,
                                    );
                                    expanded.value = false;
                                  },
                                ),
                                DeleteFolderButton(
                                  folderName: widget.folderName!,
                                  deleteFolder: (String folderName) async {
                                    await widget.deleteFolder(folderName);
                                    expanded.value = false;
                                  },
                                  isFolderEmpty: widget.isFolderEmpty,
                                ),
                              ],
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
      ),
    );
  }
}

enum _FolderCardType { backFolder, newFolder, realFolder }
