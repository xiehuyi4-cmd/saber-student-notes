import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/student_ai/student_ai_dialog.dart';
import 'package:saber/components/student_ai/study_ai_settings_dialog.dart';
import 'package:saber/components/student_ai/study_region_dialog.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/student_ai/study_ai_config.dart';
import 'package:saber/data/student_ai/study_exam_pdf.dart';
import 'package:saber/data/student_ai/study_page_capture.dart';
import 'package:saber/data/student_ai/study_review_store.dart';
import 'package:saber/pages/editor/editor.dart';

/// Shared study-clipping & review actions used across PreviewCard, StudyHubPage,
/// StudyNotePicker, and Editor so users can clip or configure AI seamlessly
/// from anywhere without bouncing through separate modal dialogs.
abstract class StudyClipper {
  static Future<void> clipFromNote(
    BuildContext context,
    String path,
  ) async {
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
      if (!context.mounted) return;
      final pageIndex = core.pages.length == 1
          ? 0
          : await showDialog<int>(
              context: context,
              builder: (dialogContext) => SimpleDialog(
                title: Text(
                  '选择页码 · ${StudyReviewStore.cleanDisplayPath(path)}',
                  style: const TextStyle(fontSize: 16, fontWeight: .w600),
                ),
                children: [
                  SizedBox(
                    height: (MediaQuery.sizeOf(dialogContext).height * 0.5)
                        .clamp(120.0, 420.0),
                    width: 400,
                    child: ListView.builder(
                      itemCount: core.pages.length,
                      itemBuilder: (context, index) => ListTile(
                        leading: CircleAvatar(
                          radius: 14,
                          child: Text(
                            '${index + 1}',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        title: Text('第 ${index + 1} 页'),
                        onTap: () => Navigator.pop(dialogContext, index),
                      ),
                    ),
                  ),
                ],
              ),
            );
      if (!context.mounted || pageIndex == null) return;
      final fullPage = await capture(pageIndex);
      if (!context.mounted) return;
      final selection = await showDialog<StudyRegionSelection>(
        context: context,
        barrierDismissible: false,
        builder: (_) => StudyRegionDialog(png: fullPage),
      );
      if (!context.mounted || selection == null) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => StudentAiDialog(
          sourceImage: selection.bytes,
          sourceReference: '$path · 第 ${pageIndex + 1} 页',
          sourcePageIndex: pageIndex,
          pageCount: core.pages.length,
          capturePage: capture,
          captureDateRange: (range) =>
              captureStudyNotesInDateRange(range, context),
          sourceNotice: selection.wholePage
              ? '已载入整页截图；可直接离线收入错题本，或用自配 AI 接口解析。'
              : '已框选区域；可直接离线收入错题本，或用自配 AI 接口解析。',
        ),
      );
    } finally {
      info?.dispose();
    }
  }

  static Future<void> clipFromImages(BuildContext context) async {
    final pickedFiles = await FilePicker.pickFiles(type: FileType.image);
    if (pickedFiles.isEmpty || !context.mounted) return;
    final images = <Uint8List>[];
    for (final file in pickedFiles) {
      final data = await file.readAsBytes();
      if (data.isNotEmpty) images.add(data);
    }
    if (images.isEmpty) {
      throw StateError('无法读取所选图片文件');
    }
    if (!context.mounted) return;
    if (images.length == 1) {
      final selection = await showDialog<StudyRegionSelection>(
        context: context,
        barrierDismissible: false,
        builder: (_) => StudyRegionDialog(png: images.first),
      );
      if (!context.mounted || selection == null) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => StudentAiDialog(
          sourceImage: selection.bytes,
          sourceReference: '外部图片 · ${pickedFiles.first.name}',
          captureDateRange: (r) => captureStudyNotesInDateRange(r, context),
          sourceNotice: selection.wholePage
              ? '已载入整张图片；可直接离线收入错题集，或调用自配 AI 接口解析。'
              : '已框选图片区域；可直接离线收入错题集，或调用自配 AI 接口解析。',
        ),
      );
    } else {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => StudentAiDialog(
          sourceImage: images.first,
          extraImages: images.skip(1).toList(),
          sourceReference: '外部图片 · 共 ${images.length} 张',
          captureDateRange: (r) => captureStudyNotesInDateRange(r, context),
          sourceNotice: '已载入 ${images.length} 张图片；可直接离线收入错题集，或调用自配 AI 接口解析。',
        ),
      );
    }
  }

  static Future<String?> clipFromDateRange(BuildContext context) async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: now,
      helpText: '按笔记文件最后修改日期筛选（包含子文件夹）',
    );
    if (range == null || !context.mounted) return null;
    final images = <Uint8List>[];
    final refs = <String>[];
    await for (final page in captureStudyNotesInDateRange(range, context)) {
      if (!context.mounted) return null;
      images.add(page.image);
      refs.add(page.reference);
      if (images.length >= 20) break;
    }
    if (!context.mounted) return null;
    if (images.isEmpty) {
      return '所选日期范围内没有已保存的笔记。';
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
    return null;
  }

  static Future<StudyAiConfig?> openAiSettings(BuildContext context) async {
    final current = await StudyAiConfigStore.load();
    if (!context.mounted) return null;
    final updated = await showDialog<StudyAiConfig>(
      context: context,
      builder: (_) => StudyAiSettingsDialog(initialConfig: current),
    );
    if (updated == null) return null;
    if (updated.isConfigured) {
      await StudyAiConfigStore.save(updated);
    } else {
      await StudyAiConfigStore.clear();
    }
    return updated;
  }

  static Future<void> exportFilteredReviewPdf(
    BuildContext context, {
    required List<StudyReviewItem> items,
    String? subjectFilter,
    StudyMastery? masteryFilter,
  }) async {
    if (items.isEmpty) return;
    final includeSolutions = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('导出错题试卷 PDF'),
        content: Text('将把当前筛选的 ${items.length} 道错题排版为可打印 A4 PDF，请选择模式：'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('含解析复盘卷'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('纯题练习卷（留答题空行）'),
          ),
        ],
      ),
    );
    if (includeSolutions == null || !context.mounted) return;
    final titleParts = <String>[
      ?subjectFilter,
      '错题集',
      if (masteryFilter != null) '（${masteryFilter.label}）',
    ];
    final title = titleParts.join();
    final pdfBytes = await StudyExamPdf.generatePdf(
      items: items,
      title: title,
      includeSolutions: includeSolutions,
    );
    if (!context.mounted) return;
    final now = DateTime.now();
    String pad(int n) => n.toString().padLeft(2, '0');
    final modeSuffix = includeSolutions ? '含解析' : '纯题卷';
    final fileName =
        '$title-$modeSuffix-${now.year}${pad(now.month)}${pad(now.day)}.pdf';
    await FileManager.exportFile(
      fileName,
      pdfBytes,
      isImage: false,
      context: context,
    );
  }
}
