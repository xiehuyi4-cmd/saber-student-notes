import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/student_ai/student_ai_dialog.dart';
import 'package:saber/components/student_ai/study_ai_settings_dialog.dart';
import 'package:saber/components/student_ai/study_region_dialog.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/student_ai/study_ai_config.dart';
import 'package:saber/data/student_ai/study_page_capture.dart';
import 'package:saber/pages/editor/editor.dart';

/// Home screen entry for offline mistake/knowledge clipping and optional BYOK AI.
class StudyNotePicker extends StatefulWidget {
  const StudyNotePicker({super.key});

  @override
  State<StudyNotePicker> createState() => _StudyNotePickerState();
}

class _StudyNotePickerState extends State<StudyNotePicker> {
  late final Future<List<String>> notes = _loadNotes();
  var opening = false;
  String? error;

  Future<List<String>> _loadNotes() async {
    final files = await FileManager.getAllFiles();
    return files.where((path) => !Editor.isReservedPath(path)).toSet().toList()
      ..sort();
  }

  Future<void> openNote(String path) async {
    setState(() {
      opening = true;
      error = null;
    });
    EditorCoreInfo? info;
    try {
      if (!FileManager.doesFileExist(path + Editor.extension) &&
          !FileManager.doesFileExist(path + Editor.extensionOldJson)) {
        throw StateError('笔记文件不存在或已经移动');
      }
      info = await EditorCoreInfo.loadFromFilePath(path);
      final core = info;
      if (core.pages.isEmpty) throw StateError('笔记没有可读取的页面');
      Future<Uint8List> capture(int index) =>
          captureStudyPageImage(core, index, context);
      if (!mounted) return;
      final pageIndex = core.pages.length == 1
          ? 0
          : await showDialog<int>(
              context: context,
              builder: (dialogContext) => SimpleDialog(
                title: const Text('选择要摘录或整理的页码'),
                children: [
                  SizedBox(
                    height: (MediaQuery.sizeOf(dialogContext).height * 0.5)
                        .clamp(120.0, 420.0),
                    width: 400,
                    child: ListView.builder(
                      itemCount: core.pages.length,
                      itemBuilder: (context, index) => ListTile(
                        title: Text('第 ${index + 1} 页'),
                        onTap: () => Navigator.pop(dialogContext, index),
                      ),
                    ),
                  ),
                ],
              ),
            );
      if (!mounted || pageIndex == null) return;
      final fullPage = await capture(pageIndex);
      if (!mounted) return;
      final selection = await showDialog<StudyRegionSelection>(
        context: context,
        barrierDismissible: false,
        builder: (_) => StudyRegionDialog(png: fullPage),
      );
      if (!mounted || selection == null) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => StudentAiDialog(
          sourceImage: selection.bytes,
          sourceReference: '$path · 第 ${pageIndex + 1} 页',
          sourcePageIndex: pageIndex,
          pageCount: core.pages.length,
          capturePage: capture,
          captureDateRange: (range) => captureStudyNotesInDateRange(range, context),
          sourceNotice: selection.wholePage
              ? '已载入整页截图；可直接离线收入错题本，或用自配 AI 接口解析。'
              : '已框选区域；可直接离线收入错题本，或用自配 AI 接口解析。',
        ),
      );
    } catch (e) {
      if (mounted) setState(() => error = '打开笔记失败：$e');
    } finally {
      info?.dispose();
      if (mounted) setState(() => opening = false);
    }
  }

  Future<void> openDateRange() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: now,
      helpText: '按笔记文件最后修改日期筛选（包含子文件夹）',
    );
    if (range == null || !mounted) return;
    setState(() {
      opening = true;
      error = null;
    });
    final images = <Uint8List>[];
    final refs = <String>[];
    try {
      await for (final page in captureStudyNotesInDateRange(range, context)) {
        if (!mounted) return;
        images.add(page.image);
        refs.add(page.reference);
        if (images.length >= 20) break;
      }
      if (!mounted) return;
      if (images.isEmpty) {
        setState(() => error = '所选日期范围内没有已保存的笔记。');
        return;
      }
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => StudentAiDialog(
          sourceImage: images.first,
          extraImages: images.length > 1 ? images.sublist(1) : const [],
          sourceReference:
              '${range.start.year}-${range.start.month}-${range.start.day} 至 ${range.end.year}-${range.end.month}-${range.end.day}（共 ${images.length} 页）',
          initialText: '包含页面：\n${refs.join('\n')}',
          captureDateRange: (r) => captureStudyNotesInDateRange(r, context),
          sourceNotice: '已按文件最后修改日期读取 ${images.length} 页，可直接离线合并归档或用 AI 总结。',
        ),
      );
    } catch (e) {
      if (mounted) setState(() => error = '按日期读取笔记失败：$e');
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  Future<void> openAiSettings() async {
    final current = await StudyAiConfigStore.load();
    if (!mounted) return;
    final updated = await showDialog<StudyAiConfig>(
      context: context,
      builder: (_) => StudyAiSettingsDialog(initialConfig: current),
    );
    if (updated == null) return;
    if (updated.isConfigured) {
      await StudyAiConfigStore.save(updated);
    } else {
      await StudyAiConfigStore.clear();
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('错题本与学习整理'),
    content: SizedBox(
      width: 620,
      child: FutureBuilder<List<String>>(
        future: notes,
        builder: (context, snapshot) {
          if (snapshot.hasError) return Text('读取笔记列表失败：${snapshot.error}');
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final paths = snapshot.data!;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('选择笔记后可框选单题或整页，一键离线归档到错题本/知识点本，或调用自配 AI 接口解析。'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: opening ? null : openDateRange,
                    icon: const Icon(Icons.date_range_outlined),
                    label: const Text('按日期范围批量整理'),
                  ),
                  TextButton.icon(
                    onPressed: opening ? null : openAiSettings,
                    icon: const Icon(Icons.tune),
                    label: const Text('配置 AI 接口（可选）'),
                  ),
                ],
              ),
              if (opening) ...[
                const SizedBox(height: 6),
                const LinearProgressIndicator(),
              ],
              if (error != null) ...[
                const SizedBox(height: 6),
                Text(error!),
              ],
              const SizedBox(height: 6),
              SizedBox(
                height: (MediaQuery.sizeOf(context).height * 0.45).clamp(120.0, 380.0),
                child: paths.isEmpty
                    ? const Center(child: Text('没有找到已保存的笔记。'))
                    : ListView.builder(
                        itemCount: paths.length,
                        itemBuilder: (context, index) => ListTile(
                          title: Text(paths[index]),
                          leading: const Icon(Icons.note_alt_outlined),
                          onTap: opening ? null : () => openNote(paths[index]),
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: opening ? null : () => Navigator.pop(context),
        child: const Text('关闭'),
      ),
    ],
  );
}
