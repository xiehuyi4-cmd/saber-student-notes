import 'dart:async';

import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/inner_canvas.dart';
import 'package:saber/components/canvas/invert_widget.dart';
import 'package:saber/components/home/preview_card.dart';
import 'package:saber/components/theming/tactile_press.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/extensions/change_notifier_extensions.dart';
import 'package:saber/data/extensions/color_extensions.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/is_this_a_test.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/editor/editor.dart';

class MasonryFiles extends StatefulWidget {
  const new({
    super.key,
    required this.files,
    required this.selectedFiles,
    required this.crossAxisCount,
    this.showUnfiledAtRoot = false,
    this.onQuickMove,
    this.onQuickRename,
    this.onQuickDelete,
  });

  final List<String> files;
  final int crossAxisCount;
  final ValueNotifier<List<String>> selectedFiles;
  final bool showUnfiledAtRoot;
  final void Function(String filePath)? onQuickMove;
  final void Function(String filePath)? onQuickRename;
  final void Function(String filePath)? onQuickDelete;

  @override
  State<MasonryFiles> createState() => _MasonryFilesState();
}

class _MasonryFilesState extends State<MasonryFiles> {
  final isAnythingSelected = ValueNotifier(false);

  void _syncSelectionFlag() {
    isAnythingSelected.value = widget.selectedFiles.value.isNotEmpty;
  }

  @override
  void initState() {
    super.initState();
    _syncSelectionFlag();
    widget.selectedFiles.addListener(_syncSelectionFlag);
  }

  @override
  void didUpdateWidget(covariant MasonryFiles oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedFiles != widget.selectedFiles) {
      oldWidget.selectedFiles.removeListener(_syncSelectionFlag);
      widget.selectedFiles.addListener(_syncSelectionFlag);
    }
    _syncSelectionFlag();
  }

  void toggleSelection(String filePath, bool selected) {
    if (selected) {
      if (!widget.selectedFiles.value.contains(filePath)) {
        widget.selectedFiles.value.add(filePath);
      }
    } else {
      widget.selectedFiles.value.remove(filePath);
    }
    isAnythingSelected.value = widget.selectedFiles.value.isNotEmpty;
    widget.selectedFiles.notifyListenersPlease();
  }

  Widget itemBuilder(BuildContext context, int index) {
    if (index >= widget.files.length) {
      return const SizedBox.shrink();
    }

    final file = widget.files[index];
    return ValueListenableBuilder(
      valueListenable: isAnythingSelected,
      builder: (context, isAnythingSelected, _) {
        return Align(
          alignment: .bottomCenter,
          child: PreviewCard(
            filePath: file,
            toggleSelection: toggleSelection,
            selected: widget.selectedFiles.value.contains(file),
            isAnythingSelected: isAnythingSelected,
            showUnfiledAtRoot: widget.showUnfiledAtRoot,
            onQuickMove: widget.onQuickMove != null
                ? () => widget.onQuickMove!(file)
                : null,
            onQuickRename: widget.onQuickRename != null
                ? () => widget.onQuickRename!(file)
                : null,
            onQuickDelete: widget.onQuickDelete != null
                ? () => widget.onQuickDelete!(file)
                : null,
          ),
        );
      },
    );
  }

  Widget compactListItemBuilder(BuildContext context, int index) {
    if (index >= widget.files.length) {
      return const SizedBox.shrink();
    }

    final file = widget.files[index];
    return ValueListenableBuilder(
      valueListenable: isAnythingSelected,
      builder: (context, isAnythingSelected, _) {
        return _CompactNoteRow(
          key: ValueKey('CompactNoteRow$file'),
          filePath: file,
          selected: widget.selectedFiles.value.contains(file),
          isAnythingSelected: isAnythingSelected,
          showUnfiledAtRoot: widget.showUnfiledAtRoot,
          toggleSelection: toggleSelection,
          onQuickMove: widget.onQuickMove != null
              ? () => widget.onQuickMove!(file)
              : null,
          onQuickRename: widget.onQuickRename != null
              ? () => widget.onQuickRename!(file)
              : null,
          onQuickDelete: widget.onQuickDelete != null
              ? () => widget.onQuickDelete!(file)
              : null,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    isAnythingSelected.value = widget.selectedFiles.value.isNotEmpty;

    return SliverPadding(
      padding: const .symmetric(horizontal: 24, vertical: 8),
      sliver: switch (stows.homeLayout.value) {
        .masonryGrid => SliverMasonryGrid.count(
          crossAxisCount: widget.crossAxisCount,
          mainAxisSpacing: 16,
          crossAxisSpacing: 16,
          childCount: widget.files.length,
          itemBuilder: itemBuilder,
        ),
        .simpleGrid => SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: widget.crossAxisCount,
            mainAxisSpacing: 16,
            crossAxisSpacing: 16,
            childAspectRatio: 0.76,
          ),
          itemCount: widget.files.length,
          itemBuilder: itemBuilder,
        ),
        .compactList => SliverList.separated(
          key: const ValueKey('notes-compact-list'),
          itemCount: widget.files.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: compactListItemBuilder,
        ),
      },
    );
  }

  @override
  void dispose() {
    widget.selectedFiles.removeListener(_syncSelectionFlag);
    isAnythingSelected.dispose();
    super.dispose();
  }
}

class _CompactNoteRow extends StatefulWidget {
  const new({
    super.key,
    required this.filePath,
    required this.selected,
    required this.isAnythingSelected,
    required this.showUnfiledAtRoot,
    required this.toggleSelection,
    this.onQuickMove,
    this.onQuickRename,
    this.onQuickDelete,
  });

  final String filePath;
  final bool selected;
  final bool isAnythingSelected;
  final bool showUnfiledAtRoot;
  final void Function(String, bool) toggleSelection;
  final VoidCallback? onQuickMove;
  final VoidCallback? onQuickRename;
  final VoidCallback? onQuickDelete;

  @override
  State<_CompactNoteRow> createState() => _CompactNoteRowState();
}

class _CompactNoteRowState extends State<_CompactNoteRow> {
  ImageProvider? _thumbnailImage;
  StreamSubscription<FileOperation>? _fileWriteSubscription;

  @override
  void initState() {
    super.initState();
    _loadThumbnail();
    _fileWriteSubscription = FileManager.fileWriteStream.stream.listen((event) {
      if (event.filePath != widget.filePath) return;
      _thumbnailImage?.evict();
      _loadThumbnail();
      if (mounted) setState(() {});
    });
  }

  void _loadThumbnail() {
    final imageFile = FileManager.getFile(
      '${widget.filePath}${Editor.extension}.p',
    );
    if (!imageFile.existsSync()) {
      _thumbnailImage = null;
      return;
    }
    if (isThisATest) {
      _thumbnailImage = MemoryImage(imageFile.readAsBytesSync());
    } else {
      _thumbnailImage = FileImage(imageFile);
    }
  }

  void _toggleSelection() {
    widget.toggleSelection(widget.filePath, !widget.selected);
  }

  Future<void> _openEditor() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Editor(path: widget.filePath),
        settings: RouteSettings(name: RoutePaths.editFilePath(widget.filePath)),
      ),
    );
    if (!mounted) return;
    _thumbnailImage?.evict();
    _loadThumbnail();
    setState(() {});
  }

  @override
  void dispose() {
    _fileWriteSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == .dark;
    final invert = isDark && stows.editorAutoInvert.value;
    final title = widget.filePath.substring(
      widget.filePath.lastIndexOf('/') + 1,
    );
    final subtitle = PreviewCard.formatSubtitle(
      widget.filePath,
      PreviewCard.readModifiedTime(widget.filePath),
      showUnfiledAtRoot: widget.showUnfiledAtRoot,
    );

    final rowBg = widget.selected
        ? Color.alphaBlend(
            colorScheme.primary.withValues(alpha: isDark ? 0.14 : 0.06),
            colorScheme.surface,
          )
        : colorScheme.surface;

    return TactilePress(
      pressedScale: 0.99,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: rowBg,
          borderRadius: const .all(.circular(kSaberCardRadius)),
          border: widget.selected
              ? Border.all(color: colorScheme.primary, width: 1.5)
              : isDark
              ? Border.all(
                  color: colorScheme.onSurface.withValues(alpha: 0.08),
                  width: 0.75,
                )
              : null,
          boxShadow: isDark ? null : kSaberSoftShadow,
        ),
        child: Material(
          type: .transparency,
          child: InkWell(
            onTap: widget.isAnythingSelected ? _toggleSelection : _openEditor,
            onLongPress: _toggleSelection,
            onSecondaryTap: _toggleSelection,
            borderRadius: const .all(.circular(kSaberCardRadius)),
            child: Padding(
              padding: const .symmetric(horizontal: 12, vertical: 10),
              child: Row(
                crossAxisAlignment: .center,
                children: [
                  _MiniCoverThumbnail(
                    image: _thumbnailImage,
                    invert: invert,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      mainAxisSize: .min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: .ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: .w500,
                                  letterSpacing: -0.15,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                            ),
                            ValueListenableBuilder<List<String>>(
                              valueListenable: stows.pinnedNotes,
                              builder: (context, pinned, _) {
                                if (!pinned.contains(widget.filePath)) {
                                  return const SizedBox.shrink();
                                }
                                return Padding(
                                  padding: const .only(left: 6),
                                  child: Icon(
                                    Icons.push_pin_rounded,
                                    size: 13,
                                    color: colorScheme.primary,
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: .w400,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (widget.isAnythingSelected)
                    Icon(
                      widget.selected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 20,
                      color: widget.selected
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                    )
                  else
                    PreviewCardQuickMenu(
                      menuKey: ValueKey('list-quick-menu-${widget.filePath}'),
                      filePath: widget.filePath,
                      onSelect: _toggleSelection,
                      onQuickMove: widget.onQuickMove,
                      onQuickRename: widget.onQuickRename,
                      onQuickDelete: widget.onQuickDelete,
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

class _MiniCoverThumbnail extends StatelessWidget {
  const new({required this.image, required this.invert});

  final ImageProvider? image;
  final bool invert;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final bgColor = image != null
        ? InnerCanvas.defaultBackgroundColor.withInversion(invert)
        : colorScheme.surfaceContainerHigh.withValues(alpha: 0.65);

    return SizedBox(
      width: 44,
      height: 56,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: const .all(.circular(8)),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.55),
            width: 0.75,
          ),
        ),
        child: ClipRRect(
          borderRadius: const .all(.circular(7.25)),
          child: image != null
              ? InvertWidget(
                  invert: invert,
                  child: Image(
                    image: image!,
                    fit: .cover,
                    alignment: .topCenter,
                    errorBuilder: (_, _, _) => Center(
                      child: Icon(
                        Icons.description_outlined,
                        size: 20,
                        color: colorScheme.onSurfaceVariant.withValues(
                          alpha: 0.65,
                        ),
                      ),
                    ),
                  ),
                )
              : Center(
                  child: Icon(
                    Icons.description_outlined,
                    size: 20,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.65),
                  ),
                ),
        ),
      ),
    );
  }
}
