import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/student_ai/student_ai_dialog.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/editor_exporter.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/pages/editor/editor.dart';

/// Pick a saved note before launching the scan workflow from the home screen.
class StudyNotePicker extends StatefulWidget {
  const new({super.key});

  @override
  State<StudyNotePicker> createState() => _StudyNotePickerState();
}

class _StudyNotePickerState extends State<StudyNotePicker> {
  late final Future<List<String>> notes = _loadNotes();
  var opening = false;
  String? error;

  Future<List<String>> _loadNotes() async {
    final files = await FileManager.getAllFiles();
    return files.where((path) => !Editor.isReservedPath(path)).toSet().toList()..sort();
  }

  Future<void> openNote(String path) async {
    setState(() { opening = true; error = null; });
    EditorCoreInfo? info;
    try {
      if (!FileManager.doesFileExist(path + Editor.extension) &&
          !FileManager.doesFileExist(path + Editor.extensionOldJson)) {
        throw StateError('笔记文件不存在或已经移动');
      }
      info = await EditorCoreInfo.loadFromFilePath(path);
      final core = info;
      if (core.pages.isEmpty) throw StateError('笔记没有可读取的页面');
      Future<Uint8List> capture(int index) async {
        final page = core.pages[index];
        final ratio = (1600 / page.size.longestSide).clamp(0.1, 2.0);
        final image = await EditorExporter.screenshotPage(
          coreInfo: core, pageIndex: index, rasterizeAllStrokes: true, pixelRatio: ratio,
        );
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          if (bytes == null) throw StateError('页面截图编码失败');
          return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
        } finally {
          image.dispose();
        }
      }
      if (!mounted) return;
      final pageIndex = core.pages.length == 1 ? 0 : await showDialog<int>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: const Text('选择错题所在页（总结时可扫描整本）'),
          children: [
            SizedBox(height: (MediaQuery.sizeOf(dialogContext).height * 0.5).clamp(120.0, 420.0),
              width: 400, child: ListView.builder(
                itemCount: core.pages.length,
                itemBuilder: (context, index) => ListTile(
                  title: Text('第 ${index + 1} 页'),
                  onTap: () => Navigator.pop(dialogContext, index),
                ),
              )),
          ],
        ),
      );
      if (!mounted || pageIndex == null) return;
      final selectedPage = await capture(pageIndex);
      if (!mounted) return;
      await showDialog<void>(
        context: context, barrierDismissible: false,
        builder: (_) => StudentAiDialog(
          sourceImage: selectedPage, sourceReference: '$path · 第 ${pageIndex + 1} 页', sourcePageIndex: pageIndex,
          pageCount: core.pages.length, capturePage: capture,
          sourceNotice: '已选中笔记，扫描时会读取手写、图片及 PDF 页面；识别结果需要核对。',
        ),
      );
    } catch (e) {
      if (mounted) setState(() => error = '打开笔记失败：$e');
    } finally {
      info?.dispose();
      if (mounted) setState(() => opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('选择要扫描的笔记'),
    content: SizedBox(width: 620, child: FutureBuilder<List<String>>(
      future: notes,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Text('读取笔记列表失败：${snapshot.error}');
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final paths = snapshot.data!;
        return Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('选择后可直接扫描当前页或整本笔记，包含手写、图片和 PDF。'),
          if (opening) const LinearProgressIndicator(),
          if (error != null) Text(error!),
          SizedBox(height: (MediaQuery.sizeOf(context).height * 0.5).clamp(120.0, 420.0), child: paths.isEmpty
            ? const Center(child: Text('没有找到已保存的笔记。'))
            : ListView.builder(itemCount: paths.length,
                itemBuilder: (context, index) => ListTile(
                  title: Text(paths[index]), leading: const Icon(Icons.note_alt_outlined),
                  onTap: opening ? null : () => openNote(paths[index]),
                ))),
        ]);
      },
    )),
    actions: [TextButton(onPressed: opening ? null : () => Navigator.pop(context), child: const Text('关闭'))],
  );
}
