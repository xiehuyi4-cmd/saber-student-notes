import 'dart:async';

import 'package:animations/animations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/inner_canvas.dart';
import 'package:saber/components/canvas/invert_widget.dart';
import 'package:saber/components/home/sync_indicator.dart';
import 'package:saber/components/student_ai/study_clipper.dart';
import 'package:saber/components/theming/tactile_press.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/extensions/color_extensions.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/is_this_a_test.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/student_batch_import.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

class PreviewCard extends StatefulWidget {
  new({
    required this.filePath,
    required this.toggleSelection,
    required this.selected,
    required this.isAnythingSelected,
  }) : super(key: ValueKey('PreviewCard$filePath'));

  final String filePath;
  final bool selected;
  final bool isAnythingSelected;
  final void Function(String, bool) toggleSelection;

  /// Formats a clean human-readable card subtitle (relative date, prefixed by
  /// subfolder name only when not at root — never showing raw "根目录").
  static String formatSubtitle(
    String filePath,
    DateTime? modifiedAt, {
    DateTime? now,
  }) {
    final lastSlash = filePath.lastIndexOf('/');
    final folder = lastSlash > 0 ? filePath.substring(1, lastSlash) : null;
    String? dateText;
    if (modifiedAt != null) {
      final ref = now ?? DateTime.now();
      final today = DateTime(ref.year, ref.month, ref.day);
      final target = DateTime(modifiedAt.year, modifiedAt.month, modifiedAt.day);
      final diffDays = today.difference(target).inDays;
      String pad(int v) => v.toString().padLeft(2, '0');
      if (diffDays == 0) {
        dateText = '今天 ${pad(modifiedAt.hour)}:${pad(modifiedAt.minute)}';
      } else if (diffDays == 1) {
        dateText = '昨天';
      } else if (modifiedAt.year == ref.year) {
        dateText = '${modifiedAt.month}月${modifiedAt.day}日';
      } else {
        dateText = '${modifiedAt.year}年${modifiedAt.month}月${modifiedAt.day}日';
      }
    }
    if (folder != null && dateText != null) return '$folder · $dateText';
    if (folder != null) return folder;
    return dateText ?? '最近编辑';
  }

  @override
  State<PreviewCard> createState() => _PreviewCardState();
}

class _PreviewCardState extends State<PreviewCard> {
  final expanded = ValueNotifier(false);
  final thumbnail = _ThumbnailState();

  @override
  void initState() {
    fileWriteSubscription = FileManager.fileWriteStream.stream.listen(
      fileWriteListener,
    );

    expanded.value = widget.selected;
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final imageFile = FileManager.getFile(
      '${widget.filePath}${Editor.extension}.p',
    );
    if (isThisATest) {
      // Avoid FileImages in tests
      thumbnail.image = imageFile.existsSync()
          ? MemoryImage(imageFile.readAsBytesSync())
          : null;
    } else {
      thumbnail.image = FileImage(imageFile);
      if (StudentBatchImport.isLegacyCroppedPdfThumbnailFile(imageFile)) {
        unawaited(_repairLegacyCoverIfNeeded());
      }
    }
  }

  Future<void> _repairLegacyCoverIfNeeded() async {
    final repaired = await StudentBatchImport.repairLegacyPdfThumbnail(
      widget.filePath,
    );
    if (!repaired || !mounted) return;
    thumbnail.image?.evict();
    thumbnail.markAsChanged();
  }

  StreamSubscription? fileWriteSubscription;
  void fileWriteListener(FileOperation event) {
    if (event.filePath != widget.filePath) return;
    if (event.type == .delete) {
      thumbnail.image = null;
    } else if (event.type == .write) {
      thumbnail.image?.evict();
      thumbnail.markAsChanged();
    } else {
      throw Exception('Unknown file operation type: ${event.type}');
    }
  }

  void _toggleCardSelection() {
    expanded.value = !expanded.value;
    widget.toggleSelection(widget.filePath, expanded.value);
  }

  Timer? _refreshThumbnailTimer;
  void _refreshThumbnailAfterDelay() {
    _refreshThumbnailTimer?.cancel();
    _refreshThumbnailTimer = Timer(const Duration(milliseconds: 500), () {
      thumbnail.image?.evict();
      thumbnail.markAsChanged();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final transitionDuration = Duration(
      milliseconds: disableAnimations ? 0 : 300,
    );
    final invert = theme.brightness == .dark && stows.editorAutoInvert.value;

    final borderWidth = MediaQuery.highContrastOf(context)
        ? kSaberBorderWidthAccessible
        : kSaberBorderWidthInaccessible;

    final Widget card = MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.isAnythingSelected ? _toggleCardSelection : null,
        onSecondaryTap: _toggleCardSelection,
        onLongPress: _toggleCardSelection,
        child: Column(
          mainAxisSize: stows.homeLayout.value.fillVertical ? .max : .min,
          children: [
            Flexible(
              fit: stows.homeLayout.value.fillVertical ? .tight : .loose,
              child: Stack(
                children: [
                  Positioned.fill(
                    top: kSaberCardRadius,
                    left: borderWidth,
                    right: borderWidth,
                    child: ColoredBox(
                      color: InnerCanvas.defaultBackgroundColor.withInversion(
                        invert,
                      ),
                    ),
                  ),
                  ListenableBuilder(
                    listenable: thumbnail,
                    builder: (context, _) => AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: ConstrainedBox(
                        key: ValueKey(thumbnail.updateCount),
                        constraints: const BoxConstraints(
                          minWidth: double.infinity,
                          minHeight: 100,
                        ),
                        child: Padding(
                          padding: EdgeInsets.only(
                            top: borderWidth,
                            left: borderWidth,
                            right: borderWidth,
                          ),
                          child: ClipRRect(
                            borderRadius: .only(
                              topLeft: .circular(
                                kSaberCardRadius - borderWidth,
                              ),
                              topRight: .circular(
                                kSaberCardRadius - borderWidth,
                              ),
                            ),
                            child: InvertWidget(
                              invert: invert,
                              child: thumbnail.doesImageExist
                                  ? Image(
                                      image: thumbnail.image!,
                                      alignment: .topCenter,
                                      fit: .cover,
                                    )
                                  : const _FallbackThumbnail(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    left: -1,
                    top: -1,
                    right: -1,
                    bottom: -1,
                    child: ValueListenableBuilder(
                      valueListenable: expanded,
                      builder: (context, expanded, child) => AnimatedOpacity(
                        opacity: expanded ? 1 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: IgnorePointer(
                          ignoring: !expanded,
                          child: child!,
                        ),
                      ),
                      child: GestureDetector(
                        onTap: _toggleCardSelection,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: .topCenter,
                              end: .bottomCenter,
                              colors: [
                                colorScheme.surface.withValues(alpha: 0.2),
                                colorScheme.surface.withValues(alpha: 0.8),
                                colorScheme.surface.withValues(alpha: 1),
                              ],
                            ),
                          ),
                          child: ColoredBox(
                            color: colorScheme.primary.withValues(alpha: 0.05),
                          ),
                        ),
                      ),
                    ),
                  ),
                  SyncIndicator(filePath: widget.filePath),
                  Positioned(
                    top: 8,
                    left: 8,
                    child: ValueListenableBuilder(
                      valueListenable: stows.pinnedNotes,
                      builder: (context, pinned, _) {
                        if (!pinned.contains(widget.filePath)) {
                          return const SizedBox.shrink();
                        }
                        return Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: colorScheme.primaryContainer.withValues(alpha: 0.92),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.push_pin,
                            size: 14,
                            color: colorScheme.onPrimaryContainer,
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const .fromLTRB(16, 16, 12, 16),
              child: Row(
                crossAxisAlignment: .center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Text(
                          widget.filePath.substring(
                            widget.filePath.lastIndexOf('/') + 1,
                          ),
                          maxLines: 2,
                          overflow: .ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: .w500,
                            letterSpacing: -0.15,
                            height: 1.4,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          PreviewCard.formatSubtitle(
                            widget.filePath,
                            _readModifiedTime(),
                          ),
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
                  if (!widget.isAnythingSelected) ...[
                    const SizedBox(width: 8),
                    Tooltip(
                      message: '从该笔记摘录错题',
                      child: IconButton(
                        style: IconButton.styleFrom(
                          tapTargetSize: .shrinkWrap,
                          minimumSize: const Size(32, 32),
                          fixedSize: const Size(32, 32),
                          padding: .zero,
                          backgroundColor: colorScheme.surfaceContainerHigh
                              .withValues(alpha: 0.7),
                          shape: const RoundedRectangleBorder(
                            borderRadius: .all(.circular(kSaberCardRadius)),
                          ),
                        ),
                        icon: Icon(
                          Icons.bookmark_add_outlined,
                          size: 16,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        onPressed: () => unawaited(
                          StudyClipper.clipFromNote(context, widget.filePath),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );

    final isDark = theme.brightness == .dark;
    return ValueListenableBuilder(
      valueListenable: expanded,
      builder: (context, expanded, _) {
        return TactilePress(
          pressedScale: 0.985,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: const .all(.circular(kSaberCardRadius)),
              boxShadow: isDark ? null : kSaberSoftShadow,
            ),
            child: OpenContainer(
              clipBehavior: Clip.none,
              closedColor: colorScheme.surface,
              closedShape: RoundedRectangleBorder(
                side: expanded
                    ? BorderSide(color: colorScheme.primary, width: 1.5)
                    : isDark
                    ? BorderSide(
                        color: colorScheme.onSurface.withValues(alpha: 0.08),
                        width: 0.75,
                      )
                    : BorderSide.none,
                borderRadius: const .all(.circular(kSaberCardRadius)),
              ),
              closedElevation: 0,
              closedBuilder: (context, action) => card,
              openColor: colorScheme.surface,
              openBuilder: (context, action) => Editor(path: widget.filePath),
              transitionDuration: transitionDuration,
              routeSettings: RouteSettings(
                name: RoutePaths.editFilePath(widget.filePath),
              ),
              onClosed: (_) => _refreshThumbnailAfterDelay(),
            ),
          ),
        );
      },
    );
  }

  DateTime? _readModifiedTime() {
    try {
      final f = FileManager.getFile('${widget.filePath}${Editor.extension}');
      if (f.existsSync()) return f.lastModifiedSync();
      final legacy = FileManager.getFile(
        '${widget.filePath}${Editor.extensionOldJson}',
      );
      if (legacy.existsSync()) return legacy.lastModifiedSync();
    } catch (_) {
      // Ignore file stat issues on restricted storage or mocks.
    }
    return null;
  }

  @override
  void dispose() {
    _refreshThumbnailTimer?.cancel();
    fileWriteSubscription?.cancel();
    super.dispose();
  }
}

class const _FallbackThumbnail() extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return ColoredBox(
      color: InnerCanvas.defaultBackgroundColor,
      child: Center(
        child: Column(
          mainAxisSize: .min,
          children: [
            Icon(
              Icons.description_outlined,
              size: 28,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.35),
            ),
            const SizedBox(height: 6),
            Text(
              t.home.noPreviewAvailable,
              style: TextTheme.of(context).labelSmall?.copyWith(
                color: Stroke.defaultColor.withValues(alpha: 0.45),
              ),
              textAlign: .center,
            ),
          ],
        ),
      ),
    );
  }
}

class _ThumbnailState extends ChangeNotifier {
  var updateCount = 0;
  ImageProvider? _image;

  void markAsChanged() {
    ++updateCount;
    notifyListeners();
  }

  ImageProvider? get image => _image;
  set image(ImageProvider? image) {
    _image = image;
    markAsChanged();
  }

  bool get doesImageExist => switch (image) {
    (final FileImage fileImage) => fileImage.file.existsSync(),
    null => false,
    _ => true,
  };
}
