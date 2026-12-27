import 'dart:math' as math;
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
  static const maxBatchPages = 12;

  /// Formats a human-readable source reference for one or more 0-based page indices.
  static String formatPagesReference(String path, List<int> pageIndices) {
    if (pageIndices.isEmpty) return path;
    final sorted = pageIndices.toSet().toList()..sort();
    if (sorted.length == 1) {
      return '$path · 第 ${sorted.first + 1} 页';
    }
    if (sorted.length <= 4) {
      final nums = sorted.map((i) => '${i + 1}').join('、');
      return '$path · 第 $nums 页';
    }
    final head = sorted.take(3).map((i) => '${i + 1}').join('、');
    return '$path · 第 $head 等 ${sorted.length} 页';
  }

  /// Opens a multi-select page picker dialog.
  ///
  /// UX:
  /// - Tapping a page row directly while nothing is checked immediately returns
  ///   `[index]` for effortless 1-tap single-page cropping.
  /// - Ticking any checkbox (or "全选") enters multi-page mode, letting the
  ///   student pick up to [maxSelection] pages and confirm in one go.
  static Future<List<int>?> pickNotePages(
    BuildContext context, {
    required int pageCount,
    required String title,
    Set<int> initialSelected = const {},
    int maxSelection = maxBatchPages,
  }) async {
    if (pageCount <= 0) return null;
    if (pageCount == 1) return const [0];
    final limit = maxSelection.clamp(1, maxBatchPages);
    final selected = <int>{
      for (final i in initialSelected)
        if (i >= 0 && i < pageCount) i,
    };

    return showDialog<List<int>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final colorScheme = Theme.of(context).colorScheme;
          final selectAllCount = math.min(pageCount, limit);
          final allTargetSelected =
              selected.length >= selectAllCount && selectAllCount > 0;
          String? limitHint;
          if (selected.length >= limit && pageCount > limit) {
            limitHint = '单次最多同时选择 $limit 页，可分批归档。';
          }

          void togglePage(int index) {
            setDialogState(() {
              if (selected.contains(index)) {
                selected.remove(index);
              } else if (selected.length < limit) {
                selected.add(index);
              }
            });
          }

          return AlertDialog(
            titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
            contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '选择页码 · $title',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '点页码行可快速框选单页；勾选复选框可一次选多页（最多 $limit 页）',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 420,
              height: (MediaQuery.sizeOf(dialogContext).height * 0.52).clamp(
                180.0,
                440.0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: () {
                          setDialogState(() {
                            if (allTargetSelected) {
                              selected.clear();
                            } else {
                              selected
                                ..clear()
                                ..addAll(List.generate(selectAllCount, (i) => i));
                            }
                          });
                        },
                        icon: Icon(
                          allTargetSelected
                              ? Icons.deselect_outlined
                              : Icons.select_all_outlined,
                          size: 16,
                        ),
                        label: Text(
                          allTargetSelected
                              ? '清空勾选'
                              : pageCount <= limit
                              ? '全选（$pageCount 页）'
                              : '全选前 $limit 页',
                        ),
                      ),
                      if (selected.isNotEmpty && !allTargetSelected)
                        TextButton(
                          onPressed: () => setDialogState(selected.clear),
                          child: const Text('清空'),
                        ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: selected.isEmpty
                              ? colorScheme.surfaceContainerHigh
                              : colorScheme.primaryContainer,
                          borderRadius: const BorderRadius.all(
                            Radius.circular(999),
                          ),
                        ),
                        child: Text(
                          selected.isEmpty
                              ? '共 $pageCount 页'
                              : '已选 ${selected.length} 页',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: selected.isEmpty
                                ? colorScheme.onSurfaceVariant
                                : colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (limitHint != null) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        limitHint,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                  ],
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.builder(
                      itemCount: pageCount,
                      itemBuilder: (context, index) {
                        final isChecked = selected.contains(index);
                        final canSelectMore =
                            isChecked || selected.length < limit;
                        return ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                          ),
                          leading: Checkbox(
                            value: isChecked,
                            onChanged: canSelectMore
                                ? (_) => togglePage(index)
                                : null,
                          ),
                          title: Text(
                            '第 ${index + 1} 页',
                            style: TextStyle(
                              fontWeight: isChecked
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                          trailing: isChecked
                              ? Icon(
                                  Icons.check_circle_rounded,
                                  size: 18,
                                  color: colorScheme.primary,
                                )
                              : Text(
                                  selected.isEmpty ? '单页框选' : '',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                          onTap: () {
                            if (selected.isEmpty && initialSelected.isEmpty) {
                              Navigator.pop(dialogContext, [index]);
                            } else if (canSelectMore) {
                              togglePage(index);
                            }
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('取消'),
              ),
              FilledButton.icon(
                onPressed: selected.isEmpty
                    ? null
                    : () {
                        final sorted = selected.toList()..sort();
                        Navigator.pop(dialogContext, sorted);
                      },
                icon: const Icon(Icons.check_rounded, size: 17),
                label: Text(
                  selected.isEmpty
                      ? '勾选多页后确认'
                      : '确认摘录（${selected.length} 页）',
                ),
              ),
            ],
          );
        },
      ),
    );
  }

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
      final selectedPages = core.pages.length == 1
          ? const [0]
          : await pickNotePages(
              context,
              pageCount: core.pages.length,
              title: StudyReviewStore.cleanDisplayPath(path),
            );
      if (!context.mounted || selectedPages == null || selectedPages.isEmpty) {
        return;
      }

      if (selectedPages.length == 1) {
        final pageIndex = selectedPages.first;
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
            sourceRegion: selection.wholePage ? null : selection.pageFraction,
            sourceReference: formatPagesReference(path, [pageIndex]),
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
      } else {
        final images = <Uint8List>[];
        for (final pageIndex in selectedPages) {
          if (!context.mounted) return;
          final bytes = await capture(pageIndex);
          if (bytes.isNotEmpty) images.add(bytes);
        }
        if (!context.mounted || images.isEmpty) return;
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => StudentAiDialog(
            sourceImage: images.first,
            extraImages: images.length > 1 ? images.sublist(1) : const [],
            sourceReference: formatPagesReference(path, selectedPages),
            sourcePageIndex: selectedPages.first,
            pageCount: core.pages.length,
            capturePage: capture,
            captureDateRange: (range) =>
                captureStudyNotesInDateRange(range, context),
            sourceNotice:
                '已一次载入 ${images.length} 页题目截图；可直接离线收入错题本，或用自配 AI 接口批量解析。',
          ),
        );
      }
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
