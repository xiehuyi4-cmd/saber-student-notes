import 'package:material_ui/material_ui.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/student_trash.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

class DeleteNoteButton extends StatelessWidget {
  const new({
    super.key,
    required this.filesToDelete,
    required this.unselectNotes,
  });

  final List<String> filesToDelete;
  final void Function() unselectNotes;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      padding: .zero,
      tooltip: t.home.deleteNote,
      onPressed: () async {
        await showDialog(
          context: context,
          builder: (context) => _DeleteNoteDialog(
            filesToDelete: filesToDelete,
            unselectNotes: unselectNotes,
          ),
        );
      },
      icon: const Icon(Icons.delete_outline),
    );
  }
}

class _DeleteNoteDialog extends StatefulWidget {
  const new({required this.filesToDelete, required this.unselectNotes});

  final List<String> filesToDelete;
  final void Function() unselectNotes;

  @override
  State<_DeleteNoteDialog> createState() => _DeleteNoteDialogState();
}

class _DeleteNoteDialogState extends State<_DeleteNoteDialog> {
  var permanentDelete = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final count = widget.filesToDelete.length;
    final titleText = count < 5
        ? t.home.deleteNoteDialog.deleteName(f: widget.filesToDelete.join('、'))
        : t.home.deleteNoteDialog.deleteNotes(n: count);

    return AlertDialog(
      titlePadding: const .fromLTRB(24, 24, 24, 8),
      contentPadding: const .fromLTRB(24, 8, 24, 16),
      actionsPadding: const .fromLTRB(24, 0, 24, 20),
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: permanentDelete
                  ? colorScheme.errorContainer
                  : colorScheme.surfaceContainerHigh,
              borderRadius: const .all(.circular(kSaberCardRadius)),
            ),
            child: Icon(
              permanentDelete
                  ? Icons.delete_forever_outlined
                  : Icons.delete_outline,
              size: 20,
              color: permanentDelete
                  ? colorScheme.error
                  : colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              titleText,
              maxLines: 2,
              overflow: .ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: .w600),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: [
            Text(
              permanentDelete
                  ? '永久删除后无法恢复，请确认不再需要这些笔记。'
                  : '默认移入本地回收站，随时可在「浏览 → 回收站」一键还原。',
              style: TextStyle(
                fontSize: 14,
                height: 1.6,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            Material(
              color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.65),
              borderRadius: const .all(.circular(kSaberCardRadius)),
              clipBehavior: .antiAlias,
              child: CheckboxListTile.adaptive(
                dense: true,
                contentPadding: const .symmetric(horizontal: 12, vertical: 2),
                value: permanentDelete,
                onChanged: (value) =>
                    setState(() => permanentDelete = value ?? false),
                controlAffinity: .leading,
                title: const Text(
                  '彻底永久删除（不进回收站）',
                  style: TextStyle(fontSize: 13.5, fontWeight: .w500),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.common.cancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: permanentDelete
                ? colorScheme.error
                : colorScheme.onSurface,
            foregroundColor: permanentDelete
                ? colorScheme.onError
                : colorScheme.surface,
          ),
          onPressed: () async {
            if (permanentDelete) {
              await Future.wait([
                for (final String filePath in widget.filesToDelete)
                  Future.value(
                    FileManager.doesFileExist(
                      filePath + Editor.extensionOldJson,
                    ),
                  ).then(
                    (oldExtension) => FileManager.deleteFile(
                      filePath +
                          (oldExtension
                              ? Editor.extensionOldJson
                              : Editor.extension),
                    ),
                  ),
              ]);
            } else {
              for (final filePath in widget.filesToDelete) {
                await StudentTrash.moveToTrash(filePath);
              }
            }
            widget.unselectNotes();
            if (context.mounted) {
              Navigator.of(context).pop();
              if (!permanentDelete) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      '已将 ${widget.filesToDelete.length} 篇笔记移入回收站',
                    ),
                  ),
                );
              }
            }
          },
          child: Text(permanentDelete ? '彻底删除' : '移入回收站'),
        ),
      ],
    );
  }
}
