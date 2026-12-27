import 'dart:async';

import 'package:animations/animations.dart';
import 'package:material_ui/material_ui.dart';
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

    final dark = theme.brightness == Brightness.dark;
    final accent = dark ? const Color(0xff92cdbc) : const Color(0xff246958);
    final title = widget.filePath.substring(
      widget.filePath.lastIndexOf('/') + 1,
    );
    final fill = stows.homeLayout.value.fillVertical;
    final border = MediaQuery.highContrastOf(context) ? 1.6 : .75;
    const radius = BorderRadius.all(Radius.circular(6));

    final cover = ListenableBuilder(
      listenable: thumbnail,
      builder: (context, _) => AnimatedSwitcher(
        duration: Duration(milliseconds: disableAnimations ? 0 : 140),
        child: InvertWidget(
          key: ValueKey(thumbnail.updateCount),
          invert: invert,
          child: thumbnail.doesImageExist
              ? Image(
                  image: thumbnail.image!,
                  width: double.infinity,
                  alignment: Alignment.topCenter,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => _FallbackThumbnail(title: title),
                )
              : _FallbackThumbnail(title: title),
        ),
      ),
    );
    final subtitle = PreviewCard.formatSubtitle(
      widget.filePath,
      PreviewCard.readModifiedTime(widget.filePath),
      showUnfiledAtRoot: widget.showUnfiledAtRoot,
    );

    return TactilePress(
      pressedScale: .985,
      child: OpenContainer(
        clipBehavior: Clip.none,
        closedColor: Colors.transparent,
        closedShape: const RoundedRectangleBorder(borderRadius: radius),
        closedElevation: 0,
        openColor: colorScheme.surface,
        openBuilder: (context, action) => Editor(path: widget.filePath),
        transitionDuration: transitionDuration,
        routeSettings: RouteSettings(
          name: RoutePaths.editFilePath(widget.filePath),
        ),
        onClosed: (_) => _refreshThumbnailAfterDelay(),
        closedBuilder: (context, action) => MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.isAnythingSelected ? _toggleCardSelection : null,
            onSecondaryTap: _toggleCardSelection,
            onLongPress: _toggleCardSelection,
            child: Column(
              mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  fit: fill ? FlexFit.tight : FlexFit.loose,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: expanded,
                    builder: (context, selected, child) => DecoratedBox(
                      decoration: BoxDecoration(
                        color: InnerCanvas.defaultBackgroundColor.withInversion(
                          invert,
                        ),
                        borderRadius: radius,
                        boxShadow: dark
                            ? null
                            : const [
                                BoxShadow(
                                  color: Color(0x100e2821),
                                  offset: Offset(0, 3),
                                  blurRadius: 9,
                                ),
                                BoxShadow(
                                  color: Color(0x0c0e2821),
                                  offset: Offset(0, 1),
                                  blurRadius: 2,
                                ),
                              ],
                      ),
                      child: ClipRRect(
                        borderRadius: radius,
                        child: Stack(
                          alignment: Alignment.topCenter,
                          fit: fill ? StackFit.expand : StackFit.loose,
                          children: [
                            child!,
                            Positioned.fill(
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? accent.withValues(alpha: .1)
                                        : null,
                                    borderRadius: radius,
                                    border: Border.all(
                                      width: selected ? 2 : border,
                                      color: selected
                                          ? accent
                                          : colorScheme.onSurface.withValues(
                                              alpha: dark ? .2 : .1,
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            SyncIndicator(filePath: widget.filePath),
                            if (widget.isAnythingSelected)
                              Positioned(
                                left: 10,
                                top: 10,
                                child: Icon(
                                  selected
                                      ? Icons.check_circle_rounded
                                      : Icons.radio_button_unchecked_rounded,
                                  color: accent,
                                  size: 23,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    child: fill
                        ? cover
                        : LayoutBuilder(
                            builder: (context, box) => ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: box.maxWidth * .78,
                                maxHeight: box.maxWidth * 1.36,
                                minWidth: box.maxWidth,
                              ),
                              child: cover,
                            ),
                          ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 9),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                ValueListenableBuilder(
                                  valueListenable: stows.pinnedNotes,
                                  builder: (context, pinned, _) =>
                                      pinned.contains(widget.filePath)
                                      ? Padding(
                                          padding: const EdgeInsets.only(
                                            right: 4,
                                          ),
                                          child: Icon(
                                            Icons.push_pin_rounded,
                                            size: 14,
                                            color: accent,
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                                Expanded(
                                  child: Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w500,
                                      height: 1.35,
                                      color: colorScheme.onSurface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.32,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!widget.isAnythingSelected)
                        PreviewCardQuickMenu(
                          menuKey: ValueKey(
                            'card-quick-menu-${widget.filePath}',
                          ),
                          filePath: widget.filePath,
                          onSelect: _toggleCardSelection,
                          onQuickMove: widget.onQuickMove,
                          onQuickRename: widget.onQuickRename,
                          onQuickDelete: widget.onQuickDelete,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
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
        width: 40,
        height: 42,
        child: Icon(
          Icons.more_horiz_rounded,
          size: 21,
          color: colorScheme.onSurfaceVariant,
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
    return AspectRatio(
      aspectRatio: .82,
      child: ColoredBox(
        color: const Color(0xfffefefc),
        child: CustomPaint(
          painter: const _MiniPaperCoverPainter(
            dotColor: Color(0x1c24453d),
            ruleColor: Color(0x25246958),
          ),
          child: Center(
            child: Semantics(
              label: '$title　${t.home.noPreviewAvailable}',
              child: const Icon(
                Icons.description_outlined,
                size: 27,
                color: Color(0x70246958),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniPaperCoverPainter extends CustomPainter {
  const new({
    required this.dotColor,
    required this.ruleColor,
  });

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
    canvas.drawLine(const Offset(14, 0), Offset(14, size.height), rulePaint);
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
