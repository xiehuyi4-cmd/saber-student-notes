import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/delete_note_button.dart';
import 'package:saber/components/home/export_note_button.dart';
import 'package:saber/components/home/move_note_button.dart';
import 'package:saber/components/home/rename_note_button.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/prefs.dart';

/// Unified multi-select bottom action bar for Home and Browse pages.
///
/// Provides an always-visible cancel exit button, live selection counter,
/// select-all toggle, and batch actions (pin, rename, move, delete, export).
class NoteSelectionBar extends StatelessWidget {
  const new({
    super.key,
    required this.selectedFiles,
    required this.allVisibleFiles,
    required this.onCancel,
    required this.onTogglePin,
    required this.onToggleSelectAll,
  });

  final List<String> selectedFiles;
  final List<String> allVisibleFiles;
  final VoidCallback onCancel;
  final VoidCallback onTogglePin;
  final VoidCallback onToggleSelectAll;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;
    final pinnedList = stows.pinnedNotes.value;
    final allPinned =
        selectedFiles.isNotEmpty && selectedFiles.every(pinnedList.contains);
    final visibleSet = allVisibleFiles.toSet();
    final allSelected =
        visibleSet.isNotEmpty &&
        visibleSet.every(selectedFiles.contains);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: colorScheme.outlineVariant.withValues(
              alpha: isDark ? 0.45 : 0.65,
            ),
            width: 0.75,
          ),
        ),
        boxShadow: isDark ? null : kSaberSoftShadow,
      ),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 460;
            final actionButtonStyle = IconButton.styleFrom(
              tapTargetSize: .shrinkWrap,
              minimumSize: compact ? const Size(34, 36) : const Size(40, 40),
              padding: compact ? const .all(5) : const .all(8),
            );

            return Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 8 : 14,
                vertical: 8,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: .centerLeft,
                      heightFactor: 1,
                      child: FittedBox(
                        fit: .scaleDown,
                        alignment: .centerLeft,
                        child: Row(
                          mainAxisSize: .min,
                          children: [
                            Material(
                              color: colorScheme.surfaceContainerHigh,
                              borderRadius: const .all(
                                .circular(kSaberCardRadius),
                              ),
                              child: InkWell(
                                key: const ValueKey(
                                  'note_selection_cancel_button',
                                ),
                                onTap: onCancel,
                                borderRadius: const .all(
                                  .circular(kSaberCardRadius),
                                ),
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: compact ? 8 : 11,
                                    vertical: 7,
                                  ),
                                  child: Row(
                                    mainAxisSize: .min,
                                    children: [
                                      Icon(
                                        Icons.close_rounded,
                                        size: 16,
                                        color: colorScheme.onSurface,
                                      ),
                                      const SizedBox(width: 3),
                                      Text(
                                        '取消',
                                        style: TextStyle(
                                          fontSize: compact ? 12.5 : 13,
                                          fontWeight: .w600,
                                          color: colorScheme.onSurface,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(width: compact ? 6 : 8),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: colorScheme.primaryContainer.withValues(
                                  alpha: 0.75,
                                ),
                                borderRadius: const .all(
                                  .circular(kSaberCardRadius),
                                ),
                              ),
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: compact ? 7 : 9,
                                  vertical: 5,
                                ),
                                child: Text(
                                  '已选 ${selectedFiles.length} 项',
                                  style: TextStyle(
                                    fontSize: compact ? 12 : 12.5,
                                    fontWeight: .w600,
                                    color: colorScheme.primary,
                                  ),
                                ),
                              ),
                            ),
                            if (allVisibleFiles.length > 1) ...[
                              const SizedBox(width: 2),
                              TextButton(
                                key: const ValueKey(
                                  'note_selection_toggle_all_button',
                                ),
                                style: TextButton.styleFrom(
                                  tapTargetSize: .shrinkWrap,
                                  visualDensity: .compact,
                                  padding: EdgeInsets.symmetric(
                                    horizontal: compact ? 6 : 8,
                                    vertical: 6,
                                  ),
                                  minimumSize: const Size(0, 34),
                                ),
                                onPressed: onToggleSelectAll,
                                child: Text(
                                  allSelected ? '取消全选' : '全选',
                                  style: TextStyle(
                                    fontSize: compact ? 12 : 12.5,
                                    fontWeight: .w600,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButtonTheme(
                    data: IconButtonThemeData(style: actionButtonStyle),
                    child: Row(
                      mainAxisSize: .min,
                      children: [
                        IconButton(
                          tooltip: allPinned ? '取消置顶' : '置顶笔记',
                          icon: Icon(
                            allPinned
                                ? Icons.push_pin
                                : Icons.push_pin_outlined,
                          ),
                          onPressed: onTogglePin,
                        ),
                        if (selectedFiles.length == 1)
                          RenameNoteButton(
                            existingPath: selectedFiles.first,
                            unselectNotes: onCancel,
                          ),
                        MoveNoteButton(
                          filesToMove: selectedFiles,
                          unselectNotes: onCancel,
                        ),
                        DeleteNoteButton(
                          filesToDelete: selectedFiles,
                          unselectNotes: onCancel,
                        ),
                        ExportNoteButton(
                          selectedFiles: selectedFiles,
                          onExported: onCancel,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
