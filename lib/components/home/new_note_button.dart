import 'package:file_picker/file_picker.dart';
import 'package:flutter_speed_dial/flutter_speed_dial.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:saber/components/navbar/bottom_navbar.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/student_batch_import.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

class NewNoteButton extends StatefulWidget {
  const new({super.key, required this.cupertino, this.path});

  final bool cupertino;
  final String? path;

  @override
  State<NewNoteButton> createState() => _NewNoteButtonState();
}

class _NewNoteButtonState extends State<NewNoteButton> {
  final ValueNotifier<bool> isDialOpen = ValueNotifier(false);

  @override
  Widget build(BuildContext context) {
    const materialBorderRadius = BorderRadius.all(.circular(16));
    return SpeedDial(
      spacing: 3,
      mini: true,
      openCloseDial: isDialOpen,
      childPadding: const .all(5),
      spaceBetweenChildren: 4,
      switchLabelPosition: Directionality.of(context) == .rtl,
      shape: widget.cupertino
          ? const CircleBorder()
          : const RoundedRectangleBorder(borderRadius: materialBorderRadius),
      dialRoot: (context, open, toggleChildren) {
        final platform = Theme.of(context).platform;
        return GlassyContainer(
          height: 56,
          borderRadius: platform.isCupertino ? null : materialBorderRadius,
          child: AspectRatio(
            aspectRatio: 1,
            child: IconButton(
              onPressed: toggleChildren,
              tooltip: t.home.tooltips.newNote,
              visualDensity: VisualDensity.compact,
              style: IconButton.styleFrom(
                padding: .zero,
                shape: platform.isCupertino
                    ? const CircleBorder()
                    : const RoundedRectangleBorder(
                        borderRadius: materialBorderRadius,
                      ),
              ),
              icon: const Center(child: Icon(Icons.add)),
            ),
          ),
        );
      },
      children: [
        SpeedDialChild(
          child: const Icon(Icons.create),
          label: t.home.create.newNote,
          onTap: () async {
            if (widget.path == null) {
              context.push(RoutePaths.edit);
            } else {
              final newFilePath = await FileManager.newFilePath(
                '${widget.path}/',
              );
              if (!context.mounted) return;
              context.push(RoutePaths.editFilePath(newFilePath));
            }
          },
        ),
        SpeedDialChild(
          child: const Icon(Icons.note_add),
          label: t.home.create.importNote,
          onTap: () async {
            final files = await FilePicker.pickFiles(type: FileType.any);
            if (files.isEmpty) return;

            final parentDir = StudentBatchImport.normalizeParentDir(widget.path);

            if (files.length == 1) {
              final file = files.single;
              final ext = StudentBatchImport.extensionOf(
                name: file.name,
                path: file.path,
              );
              final resolved = await StudentBatchImport.resolveLocalPath(
                BatchImportItem(
                  name: file.name,
                  path: file.path,
                  readBytes: file.readAsBytes,
                ),
              );
              if (resolved == null || !context.mounted) return;
              final filePath = resolved.path;

              if (StudentBatchImport.isSaberNoteExtension(ext)) {
                final path = await FileManager.importFile(
                  filePath,
                  parentDir,
                  extension: ext,
                );
                if (path == null || !context.mounted) return;
                context.push(RoutePaths.editFilePath(path));
              } else if (ext == '.pdf') {
                if (!Editor.canRasterPdf || !mounted) return;
                final safeBase = StudentBatchImport.sanitizeBaseName(
                  p.basenameWithoutExtension(file.name),
                );
                final sbnFilePath =
                    await FileManager.suffixFilePathToMakeItUnique(
                      '$parentDir$safeBase',
                    );
                if (!context.mounted) return;
                context.push(RoutePaths.editImportPdf(sbnFilePath, filePath));
              } else {
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(t.home.invalidFormat)));
                }
              }
              return;
            }

            if (!context.mounted) return;
            final progress = ValueNotifier<String>(
              '正在准备导入 ${files.length} 个文件…',
            );
            var dialogOpen = true;
            showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (_) => PopScope(
                canPop: false,
                child: AlertDialog(
                  title: const Text('批量导入文件'),
                  content: Row(
                    children: [
                      const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: ValueListenableBuilder<String>(
                          valueListenable: progress,
                          builder: (_, label, _) => Text(label),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ).whenComplete(() => dialogOpen = false);

            late final BatchImportResult result;
            try {
              result = await StudentBatchImport.importFiles(
                [
                  for (final file in files)
                    BatchImportItem(
                      name: file.name,
                      path: file.path,
                      readBytes: file.readAsBytes,
                    ),
                ],
                parentDir: parentDir,
                onProgress: (current, total, fileName) {
                  progress.value = '正在导入（$current / $total）：$fileName';
                },
              );
            } finally {
              if (dialogOpen && context.mounted) {
                Navigator.of(context, rootNavigator: true).pop();
              }
              progress.dispose();
            }

            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(result.summaryMessage())),
              );
            }
          },
        ),
      ],
    );
  }
}
