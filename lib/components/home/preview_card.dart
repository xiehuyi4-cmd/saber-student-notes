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
import 'package:saber/data/student_folder_style.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

class PreviewCard extends StatefulWidget {
  new({
    required this.filePath,
    required this.toggleSelection,
    required this.selected,
    required this.isAnythingSelected,
    this.showUnfiledAtRoot = false,
    this.onQuickMove,
    this.onQuickRename,
    this.onQuickDelete,
  }) : super(key: ValueKey('PreviewCard$filePath'));

  final String filePath;
  final bool selected;
  final bool isAnythingSelected;
  final bool showUnfiledAtRoot;
  final void Function(String, bool) toggleSelection;
  final VoidCallback? onQuickMove;
  final VoidCallback? onQuickRename;
  final VoidCallback? onQuickDelete;

  static bool isPinned(String filePath) =>
      stows.pinnedNotes.value.contains(filePath);

  static void togglePin(String filePath) {
    final current = List<String>.from(stows.pinnedNotes.value);
    if (current.contains(filePath)) {
      current.remove(filePath);
    } else {
      current.insert(0, filePath);
    }
    stows.pinnedNotes.value = current;
  }

  static DateTime? readModifiedTime(String filePath) {
    try {
      final f = FileManager.getFile('$filePath${Editor.extension}');
      if (f.existsSync()) return f.lastModifiedSync();
      final legacy = FileManager.getFile('$filePath${Editor.extensionOldJson}');
      if (legacy.existsSync()) return legacy.lastModifiedSync();
    } catch (_) {
      // Ignore file stat issues on restricted storage or mocks.
    }
    return null;
  }

  /// Formats a clean human-readable card subtitle (relative date, prefixed by
  /// subfolder name only when not at root — never showing raw "根目录").
  ///
  /// When [showUnfiledAtRoot] is true and the note is at root, prefixes with
  /// `'未归类'`.
  static String formatSubtitle(
    String filePath,
    DateTime? modifiedAt, {
    DateTime? now,
    bool showUnfiledAtRoot = false,
  }) {
    final lastSlash = filePath.lastIndexOf('/');
    final folder = lastSlash > 0 ? filePath.substring(1, lastSlash) : null;
    String? dateText;
    if (modifiedAt != null) {
      final ref = now ?? DateTime.now();
      final today = DateTime(ref.year, ref.month, ref.day);
      final target = DateTime(
        modifiedAt.year,
        modifiedAt.month,
        modifiedAt.day,
      );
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
    if (showUnfiledAtRoot) {
      return dateText != null ? '未归类 · $dateText' : '未归类';
    }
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
  void didUpdateWidget(covariant PreviewCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected &&
        expanded.value != widget.selected) {
      expanded.value = widget.selected;
    }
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
                        constraints: BoxConstraints(
                          minWidth: double.infinity,
                          minHeight: stows.homeLayout.value.fillVertical
                              ? 64
                              : 100,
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
                                  : _FallbackThumbnail(
                                      title: widget.filePath.substring(
                                        widget.filePath.lastIndexOf('/') + 1,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Tactile bound book-spine crease along the left cover edge
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: 10,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: const .only(
                            topLeft: .circular(kSaberCardRadius),
                          ),
                          gradient: LinearGradient(
                            begin: .centerLeft,
                            end: .centerRight,
                            colors: [
                              Colors.black.withValues(alpha: 0.08),
                              Colors.white.withValues(alpha: 0.16),
                              Colors.black.withValues(alpha: 0.04),
                              Colors.transparent,
                            ],
                            stops: const [0.0, 0.28, 0.52, 1.0],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Delicate subject bookmark ribbon tucked at top-right
                  if (StudentFolderStyle.parentFolderOf(
                    widget.filePath,
                  ).isNotEmpty)
                    Positioned(
                      top: 0,
                      right: 12,
                      child: IgnorePointer(
                        child: SizedBox(
                          width: 6,
                          height: 18,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: StudentFolderStyle.dotColorFor(
                                StudentFolderStyle.parentFolderOf(
                                  widget.filePath,
                                ),
                                colorScheme.primary,
                              ).withValues(alpha: 0.85),
                              borderRadius: const .vertical(
                                bottom: .circular(3),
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
              padding: const .fromLTRB(12, 10, 8, 12),
              child: Row(
                crossAxisAlignment: .center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      mainAxisSize: .min,
                      children: [
                        Text(
                          widget.filePath.substring(
                            widget.filePath.lastIndexOf('/') + 1,
                          ),
                          maxLines: 2,
                          overflow: .ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: .w500,
                            letterSpacing: -0.15,
                            height: 1.35,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          PreviewCard.formatSubtitle(
                            widget.filePath,
                            PreviewCard.readModifiedTime(widget.filePath),
                            showUnfiledAtRoot: widget.showUnfiledAtRoot,
                          ),
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: .w400,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!widget.isAnythingSelected) ...[
                    const SizedBox(width: 4),
                    PreviewCardQuickMenu(
                      menuKey: ValueKey('card-quick-menu-${widget.filePath}'),
                      filePath: widget.filePath,
                      onSelect: _toggleCardSelection,
                      onQuickMove: widget.onQuickMove,
                      onQuickRename: widget.onQuickRename,
                      onQuickDelete: widget.onQuickDelete,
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
              boxShadow: isDark ? null : kSaberBookShadow,
            ),
            child: OpenContainer(
              clipBehavior: Clip.none,
              closedColor: colorScheme.surface,
              closedShape: RoundedRectangleBorder(
                side: expanded
                    ? BorderSide(color: colorScheme.primary, width: 1.5)
                    : isDark
                    ? BorderSide(
                        color: colorScheme.onSurface.withValues(alpha: 0.09),
                        width: 0.75,
                      )
                    : BorderSide(
                        color: colorScheme.outlineVariant.withValues(
                          alpha: 0.75,
                        ),
                        width: 0.75,
                      ),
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

  @override
  void dispose() {
    _refreshThumbnailTimer?.cancel();
    fileWriteSubscription?.cancel();
    expanded.dispose();
    thumbnail.dispose();
    super.dispose();
  }
}

enum _CardQuickAction { togglePin, move, clip, rename, delete, select }

/// Understated overflow action menu shared by grid [PreviewCard]s and compact
/// list rows.
class PreviewCardQuickMenu extends StatelessWidget {
  const new({
    super.key,
    required this.menuKey,
    required this.filePath,
    required this.onSelect,
    this.onQuickMove,
    this.onQuickRename,
    this.onQuickDelete,
  });

  final Key menuKey;
  final String filePath;
  final VoidCallback onSelect;
  final VoidCallback? onQuickMove;
  final VoidCallback? onQuickRename;
  final VoidCallback? onQuickDelete;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return PopupMenuButton<_CardQuickAction>(
      key: menuKey,
      tooltip: '更多操作',
      padding: .zero,
      elevation: 4,
      color: colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: .all(.circular(kSaberCardRadius)),
      ),
      onSelected: (action) {
        switch (action) {
          case .togglePin:
            PreviewCard.togglePin(filePath);
          case .move:
            if (onQuickMove != null) {
              onQuickMove!();
            } else {
              onSelect();
            }
          case .clip:
            unawaited(StudyClipper.clipFromNote(context, filePath));
          case .rename:
            if (onQuickRename != null) {
              onQuickRename!();
            } else {
              onSelect();
            }
          case .delete:
            if (onQuickDelete != null) {
              onQuickDelete!();
            } else {
              onSelect();
            }
          case .select:
            onSelect();
        }
      },
      itemBuilder: (context) {
        final pinned = PreviewCard.isPinned(filePath);
        return [
          PopupMenuItem<_CardQuickAction>(
            value: _CardQuickAction.togglePin,
            height: 40,
            child: _QuickMenuEntry(
              icon: pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
              label: pinned ? '取消置顶' : '置顶笔记',
              color: pinned ? colorScheme.primary : colorScheme.onSurface,
            ),
          ),
          PopupMenuItem<_CardQuickAction>(
            value: _CardQuickAction.move,
            height: 40,
            child: _QuickMenuEntry(
              icon: Icons.drive_file_move_outlined,
              label: '移动到文件夹',
              color: colorScheme.onSurface,
            ),
          ),
          PopupMenuItem<_CardQuickAction>(
            value: _CardQuickAction.clip,
            height: 40,
            child: _QuickMenuEntry(
              icon: Icons.bookmark_add_outlined,
              label: '摘录错题',
              color: colorScheme.onSurface,
            ),
          ),
          if (onQuickRename != null)
            PopupMenuItem<_CardQuickAction>(
              value: _CardQuickAction.rename,
              height: 40,
              child: _QuickMenuEntry(
                icon: Icons.drive_file_rename_outline,
                label: '重命名',
                color: colorScheme.onSurface,
              ),
            ),
          if (onQuickDelete != null)
            PopupMenuItem<_CardQuickAction>(
              value: _CardQuickAction.delete,
              height: 40,
              child: _QuickMenuEntry(
                icon: Icons.delete_outline,
                label: '删除',
                color: colorScheme.error,
              ),
            ),
          const PopupMenuDivider(height: 8),
          PopupMenuItem<_CardQuickAction>(
            value: _CardQuickAction.select,
            height: 40,
            child: _QuickMenuEntry(
              icon: Icons.check_circle_outline_rounded,
              label: '选择 / 更多操作',
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ];
      },
      child: SizedBox(
        width: 30,
        height: 30,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.6),
            borderRadius: const .all(.circular(kSaberCardRadius)),
          ),
          child: Icon(
            Icons.more_horiz_rounded,
            size: 18,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _QuickMenuEntry extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: .min,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 10),
        Text(
          label,
          style: TextStyle(fontSize: 13.5, fontWeight: .w500, color: color),
        ),
      ],
    );
  }
}

class _FallbackThumbnail extends StatelessWidget {
  const new({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final trimmed = title.trim();
    final monogram = trimmed.isEmpty
        ? 'S'
        : String.fromCharCode(trimmed.runes.first).toUpperCase();

    return ColoredBox(
      color: const Color(0xFFFBF9F4),
      child: CustomPaint(
        painter: _MiniPaperCoverPainter(
          dotColor: const Color(0xFF1C1B19).withValues(alpha: 0.08),
          ruleColor: colorScheme.primary.withValues(alpha: 0.14),
        ),
        child: Center(
          child: Column(
            mainAxisSize: .min,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer.withValues(alpha: 0.55),
                  borderRadius: const .all(.circular(10)),
                ),
                child: Padding(
                  padding: const .symmetric(horizontal: 14, vertical: 8),
                  child: Text(
                    monogram,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: .w600,
                      color: colorScheme.primary.withValues(alpha: 0.85),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                t.home.noPreviewAvailable,
                style: TextTheme.of(context).labelSmall?.copyWith(
                  color: const Color(0xFF6B6861).withValues(alpha: 0.7),
                  fontSize: 10.5,
                ),
                textAlign: .center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniPaperCoverPainter extends CustomPainter {
  const new({required this.dotColor, required this.ruleColor});

  final Color dotColor;
  final Color ruleColor;

  @override
  void paint(Canvas canvas, Size size) {
    final dotPaint = Paint()..color = dotColor;
    const step = 18.0;
    for (var y = 14.0; y < size.height - 8; y += step) {
      for (var x = 22.0; x < size.width - 8; x += step) {
        canvas.drawCircle(Offset(x, y), 0.75, dotPaint);
      }
    }
    final rulePaint = Paint()
      ..color = ruleColor
      ..strokeWidth = 1.0;
    canvas.drawLine(
      const Offset(14, 0),
      Offset(14, size.height),
      rulePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _MiniPaperCoverPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor || oldDelegate.ruleColor != ruleColor;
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
