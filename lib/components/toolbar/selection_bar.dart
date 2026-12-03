import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/adaptive_icon.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';

class SelectionBar extends StatelessWidget {
  final VoidCallback duplicateSelection;
  final VoidCallback deleteSelection;

  const new({
    super.key,
    required this.duplicateSelection,
    required this.deleteSelection,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: .center,
      children: [
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
          IconButton(
            tooltip: '离线识别公式',
            icon: const Icon(Icons.functions),
            onPressed: () {
              final strokes = Select.currentSelect.selectResult.strokes
                  .map((stroke) => stroke.recognitionPoints)
                  .where((stroke) => stroke.isNotEmpty)
                  .toList();
              showDialog<void>(
                context: context,
                builder: (_) => _FormulaDialog(strokes: strokes),
              );
            },
          ),
        IconButton(
          onPressed: duplicateSelection,
          style: TextButton.styleFrom(
            foregroundColor: ColorScheme.of(context).secondary,
            backgroundColor: Colors.transparent,
            shape: const CircleBorder(),
          ),
          tooltip: t.editor.selectionBar.duplicate,
          icon: const AdaptiveIcon(
            icon: Icons.content_copy,
            cupertinoIcon: CupertinoIcons.doc_on_clipboard,
          ),
        ),
        IconButton(
          onPressed: deleteSelection,
          style: TextButton.styleFrom(
            foregroundColor: ColorScheme.of(context).secondary,
            backgroundColor: Colors.transparent,
            shape: const CircleBorder(),
          ),
          tooltip: t.editor.selectionBar.delete,
          icon: const AdaptiveIcon(
            icon: Icons.delete,
            cupertinoIcon: CupertinoIcons.delete,
          ),
        ),
      ],
    );
  }
}

class _FormulaDialog extends StatefulWidget {
  const _FormulaDialog({required this.strokes});
  final List<List<List<double>>> strokes;
  @override
  State<_FormulaDialog> createState() => _FormulaDialogState();
}

class _FormulaDialogState extends State<_FormulaDialog> {
  static const _channel = MethodChannel('org.saberstudent.notes/formula');
  bool busy = false;
  bool installed = false;
  String? error;
  List<String> results = [];

  @override
  void initState() {
    super.initState();
    _checkModel();
  }

  Future<void> _checkModel() async {
    try {
      final value = await _channel.invokeMethod<bool>('available');
      if (mounted) setState(() => installed = value ?? false);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<void> _run(String action) async {
    setState(() { busy = true; error = null; });
    try {
      if (action == 'download') {
        await _channel.invokeMethod<bool>('download');
        installed = true;
      } else {
        final response = await _channel.invokeListMethod<String>(
          'recognize', {'strokes': widget.strokes},
        );
        results = response ?? [];
      }
    } catch (e) {
      error = '$e';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('离线公式识别'),
    content: SingleChildScrollView(child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!installed) const Text('首次使用需下载约 35 MB 的公式模型。模型由 CyIME 提供，基于 Google MathWriting 数据，许可为 CC BY-NC-SA 4.0：仅限非商业使用，转载或改作须署名并沿用相同许可。下载后可离线识别。'),
        if (widget.strokes.isEmpty) const Text('请先用套索选中手写公式。'),
        if (busy) const CircularProgressIndicator(),
        if (error != null) SelectableText('操作失败：$error'),
        for (final result in results) ListTile(
          title: SelectableText(result),
          subtitle: const Text('LaTeX 候选，请核对结果'),
          trailing: IconButton(icon: const Icon(Icons.copy), onPressed: () {
            Clipboard.setData(ClipboardData(text: result));
          }),
        ),
      ],
    )),
    actions: [
      TextButton(onPressed: busy ? null : () => Navigator.pop(context), child: const Text('关闭')),
      if (!installed) TextButton(onPressed: busy ? null : () => _run('download'), child: const Text('同意并下载')),
      if (installed) TextButton(onPressed: busy || widget.strokes.isEmpty ? null : () => _run('recognize'), child: const Text('识别')),
    ],
  );
}
