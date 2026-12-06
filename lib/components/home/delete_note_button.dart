import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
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
      padding: EdgeInsets.zero,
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
    return AdaptiveAlertDialog(
      title: widget.filesToDelete.length < 5
          ? Text(
              t.home.deleteNoteDialog.deleteName(
                f: widget.filesToDelete.join(', '),
              ),
            )
          : Text(
              t.home.deleteNoteDialog.deleteNotes(
                n: widget.filesToDelete.length,
              ),
            ),
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        children: [
          const Text('默认移入回收站，可在「浏览 → 回收站」随时恢复。'),
          const SizedBox(height: 8),
          CheckboxListTile.adaptive(
            contentPadding: .zero,
            value: permanentDelete,
            onChanged: (value) => setState(() => permanentDelete = value ?? false),
            controlAffinity: .leading,
            title: const Text('彻底永久删除（不进回收站）'),
          ),
        ],
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.common.cancel),
        ),
        CupertinoDialogAction(
          isDestructiveAction: true,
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
