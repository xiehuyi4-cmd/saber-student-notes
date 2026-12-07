import 'package:file_picker/file_picker.dart';
import 'package:flutter_speed_dial/flutter_speed_dial.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/components/theming/tactile_press.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/student_batch_import.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

class NewNoteButton extends StatefulWidget {
  const new({super.key, required this.cupertino, this.path});

  final bool cupertino;
  final String? path;

  static Future<void> importNotes(BuildContext context, {String? path}) async {
    final files = await FilePicker.pickFiles(type: FileType.any);
    if (files.isEmpty) return;

    final parentDir = StudentBatchImport.normalizeParentDir(path);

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
        final imported = await FileManager.importFile(
          filePath,
          parentDir,
          extension: ext,
        );
        if (imported == null || !context.mounted) return;
        context.push(RoutePaths.editFilePath(imported));
      } else if (ext == '.pdf') {
        if (!Editor.canRasterPdf || !context.mounted) return;
        final safeBase = StudentBatchImport.sanitizeBaseName(
          p.basenameWithoutExtension(file.name),
        );
        final sbnFilePath = await FileManager.suffixFilePathToMakeItUnique(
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
  }

  @override
  State<NewNoteButton> createState() => _NewNoteButtonState();
}

class _NewNoteButtonState extends State<NewNoteButton> {
  final ValueNotifier<bool> isDialOpen = ValueNotifier(false);

  @override
  Widget build(BuildContext context) {
    const materialBorderRadius = BorderRadius.all(.circular(kSaberCardRadius));
    return SpeedDial(
      spacing: 4,
      mini: true,
      openCloseDial: isDialOpen,
      childPadding: const .all(5),
      spaceBetweenChildren: 6,
      switchLabelPosition: Directionality.of(context) == .rtl,
      shape: widget.cupertino
          ? const CircleBorder()
          : const RoundedRectangleBorder(borderRadius: materialBorderRadius),
      dialRoot: (context, open, toggleChildren) {
        final theme = Theme.of(context);
        final isDark = theme.brightness == .dark;
        final platform = theme.platform;
        final bg = isDark ? theme.colorScheme.primary : SaberTheme.lightInk;
        final fg = isDark ? theme.colorScheme.onPrimary : SaberTheme.lightSurface;
        final radius = platform.isCupertino
            ? const BorderRadius.all(.circular(28))
            : materialBorderRadius;
        return TactilePress(
          child: Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: radius,
              boxShadow: isDark ? null : kSaberFloatingShadow,
            ),
            child: Material(
              type: .transparency,
              child: InkWell(
                onTap: toggleChildren,
                borderRadius: radius,
                child: Tooltip(
                  message: t.home.tooltips.newNote,
                  child: Center(
                    child: Icon(
                      open.value ? Icons.close_rounded : Icons.add_rounded,
                      size: 22,
                      color: fg,
                    ),
                  ),
                ),
              ),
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
          onTap: () => NewNoteButton.importNotes(context, path: widget.path),
        ),
      ],
    );
  }
}
