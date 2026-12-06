import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/student_ai/student_ai_dialog.dart';
import 'package:saber/components/student_ai/study_ai_settings_dialog.dart';
import 'package:saber/components/student_ai/study_region_dialog.dart';
import 'package:saber/components/student_ai/study_result_view.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/student_ai/study_ai_config.dart';
import 'package:saber/data/student_ai/study_exam_pdf.dart';
import 'package:saber/data/student_ai/study_page_capture.dart';
import 'package:saber/data/student_ai/study_review_store.dart';
import 'package:saber/pages/editor/editor.dart';

/// Tablet study hub from home screen: clip from notes OR review mistakes with spoiler mask.
class StudyNotePicker extends StatefulWidget {
  const new({super.key});

  @override
  State<StudyNotePicker> createState() => _StudyNotePickerState();
}

class _StudyNotePickerState extends State<StudyNotePicker> {
  late Future<List<String>> notes = _loadNotes();
  late Future<List<StudyReviewItem>> reviewItems = StudyReviewStore.loadAll();

  var activeTab = 0; // 0 = 从笔记摘录, 1 = 复习错题本
  var searchQuery = '';
  StudyMastery? masteryFilter;
  String? subjectFilter;
  final revealedIds = <String>{};

  var opening = false;
  String? error;

  Future<List<String>> _loadNotes() async {
    final files = await FileManager.getAllFiles();
    return files.where((path) => !Editor.isReservedPath(path)).toSet().toList()
      ..sort();
  }

  void _reloadReviewItems() {
    setState(() {
      reviewItems = StudyReviewStore.loadAll();
    });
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
                        leading: CircleAvatar(
                          radius: 14,
                          child: Text('${index + 1}', style: const TextStyle(fontSize: 12)),
                        ),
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
      if (mounted) _reloadReviewItems();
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
      if (mounted) _reloadReviewItems();
    } catch (e) {
      if (mounted) setState(() => error = '按日期读取笔记失败：$e');
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  Future<void> openImageFile() async {
    setState(() {
      opening = true;
      error = null;
    });
    try {
      final pickedFiles = await FilePicker.pickFiles(
        type: FileType.image,
      );
      if (pickedFiles.isEmpty || !mounted) return;
      final images = <Uint8List>[];
      for (final file in pickedFiles) {
        final data = await file.readAsBytes();
        if (data.isNotEmpty) images.add(data);
      }
      if (images.isEmpty) {
        throw StateError('无法读取所选图片文件');
      }
      if (!mounted) return;
      if (images.length == 1) {
        final selection = await showDialog<StudyRegionSelection>(
          context: context,
          barrierDismissible: false,
          builder: (_) => StudyRegionDialog(png: images.first),
        );
        if (!mounted || selection == null) return;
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
      if (mounted) _reloadReviewItems();
    } catch (e) {
      if (mounted) setState(() => error = '读取图片失败：$e');
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  Future<void> openReviewNoteInEditor(StudyReviewItem item) async {
    final exists = FileManager.doesFileExist(item.notePath + Editor.extension) ||
        FileManager.doesFileExist(item.notePath + Editor.extensionOldJson);
    if (!exists) {
      if (mounted) {
        setState(() => error = '未找到归档笔记 ${item.notePath}，可能已被移动或删除。');
      }
      return;
    }
    final router = GoRouter.of(context);
    Navigator.pop(context);
    router.push(RoutePaths.editFilePath(item.notePath));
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

  Widget _buildClipTab(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 280,
              child: TextField(
                onChanged: (v) => setState(() => searchQuery = v.trim().toLowerCase()),
                decoration: const InputDecoration(
                  isDense: true,
                  prefixIcon: Icon(Icons.search, size: 18),
                  hintText: '搜索笔记名称…',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: opening ? null : openImageFile,
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
              label: const Text('图片/拍照录错题'),
            ),
            OutlinedButton.icon(
              onPressed: opening ? null : openDateRange,
              icon: const Icon(Icons.date_range_outlined, size: 18),
              label: const Text('按日期范围批量整理'),
            ),
          ],
        ),
        if (opening) ...[
          const SizedBox(height: 8),
          const LinearProgressIndicator(),
        ],
        if (error != null) ...[
          const SizedBox(height: 8),
          Text(error!, style: TextStyle(color: colorScheme.error)),
        ],
        const SizedBox(height: 10),
        Expanded(
          child: FutureBuilder<List<String>>(
            future: notes,
            builder: (context, snapshot) {
              if (snapshot.hasError) return Text('读取笔记列表失败：${snapshot.error}');
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final paths = snapshot.data!
                  .where((p) => searchQuery.isEmpty || p.toLowerCase().contains(searchQuery))
                  .toList();
              if (paths.isEmpty) {
                return const Center(child: Text('没有找到匹配的已保存笔记。'));
              }
              return ListView.separated(
                itemCount: paths.length,
                separatorBuilder: (_, _) => const SizedBox(height: 6),
                itemBuilder: (context, index) {
                  final path = paths[index];
                  return Card(
                    elevation: 0,
                    color: colorScheme.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.6)),
                    ),
                    child: ListTile(
                      leading: Icon(Icons.note_alt_outlined, color: colorScheme.primary),
                      title: Text(path),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: opening ? null : () => openNote(path),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _exportFilteredReviewPdf(List<StudyReviewItem> items) async {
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
    if (includeSolutions == null || !mounted) return;
    setState(() {
      opening = true;
      error = null;
    });
    try {
      final titleParts = <String>[
        if (subjectFilter != null) subjectFilter!,
        '错题集',
        if (masteryFilter != null) '（${masteryFilter!.label}）',
      ];
      final title = titleParts.join();
      final pdfBytes = await StudyExamPdf.generatePdf(
        items: items,
        title: title,
        includeSolutions: includeSolutions,
      );
      if (!mounted) return;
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
    } catch (e) {
      if (mounted) setState(() => error = '导出错题 PDF 失败：$e');
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  Widget _buildReviewTab(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return FutureBuilder<List<StudyReviewItem>>(
      future: reviewItems,
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final all = snapshot.data!;
        final subjects = all
            .map((e) => e.subject)
            .where((s) => s.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
        final filtered = all.where((item) {
          if (masteryFilter != null && item.mastery != masteryFilter) return false;
          if (subjectFilter != null && item.subject != subjectFilter) return false;
          return true;
        }).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text('全部 (${all.length})'),
                  selected: masteryFilter == null,
                  onSelected: (_) => setState(() => masteryFilter = null),
                ),
                for (final m in StudyMastery.values)
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      '${m.label} (${all.where((e) => e.mastery == m).length})',
                    ),
                    selected: masteryFilter == m,
                    onSelected: (_) => setState(() => masteryFilter = m),
                  ),
                if (filtered.isNotEmpty)
                  FilledButton.tonalIcon(
                    onPressed: opening
                        ? null
                        : () => _exportFilteredReviewPdf(filtered),
                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                    label: const Text('导出试卷 PDF'),
                  ),
              ],
            ),
            if (subjects.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  FilterChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('全部学科'),
                    selected: subjectFilter == null,
                    onSelected: (_) => setState(() => subjectFilter = null),
                  ),
                  for (final s in subjects)
                    FilterChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(s),
                      selected: subjectFilter == s,
                      onSelected: (_) => setState(
                        () => subjectFilter = subjectFilter == s ? null : s,
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Text(
                        all.isEmpty
                            ? '还没有归档的错题或知识点。\n先在“从笔记摘录”或编辑页右上角 ✨ 框选保存一道题吧。'
                            : '当前筛选条件下没有错题。',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    )
                  : ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) => _buildReviewCard(context, filtered[index]),
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildReviewCard(BuildContext context, StudyReviewItem item) {
    final colorScheme = Theme.of(context).colorScheme;
    final revealed = revealedIds.contains(item.id);
    final hasImage = item.imagePath != null && File(item.imagePath!).existsSync();
    final hasAnswer = item.userNote.isNotEmpty || item.aiResult.isNotEmpty;

    return Card(
      elevation: 0,
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: switch (item.mastery) {
                      StudyMastery.needsReview => Colors.orange.withValues(alpha: 0.18),
                      StudyMastery.practiceAgain => Colors.blue.withValues(alpha: 0.18),
                      StudyMastery.mastered => Colors.green.withValues(alpha: 0.18),
                    },
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    item.mastery.label,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 8),
                if (item.subject.isNotEmpty)
                  Text(
                    '${item.category} · ${item.subject}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                const Spacer(),
                IconButton(
                  tooltip: '移除卡片',
                  icon: const Icon(Icons.delete_outline, size: 18),
                  onPressed: () async {
                    await StudyReviewStore.deleteItem(item.id);
                    if (mounted) _reloadReviewItems();
                  },
                ),
              ],
            ),
            if (item.tags.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final tag in item.tags)
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(tag, style: const TextStyle(fontSize: 11)),
                    ),
                ],
              ),
            ],
            if (hasImage) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 220),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colorScheme.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: Image.file(File(item.imagePath!), fit: BoxFit.contain),
              ),
            ],
            const SizedBox(height: 10),
            if (hasAnswer)
              if (!revealed)
                OutlinedButton.icon(
                  onPressed: () => setState(() => revealedIds.add(item.id)),
                  icon: const Icon(Icons.visibility_outlined, size: 18),
                  label: const Text('展开解析与自注（防剧透遮罩）'),
                )
              else
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text(
                            '解析与自注',
                            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: () => setState(() => revealedIds.remove(item.id)),
                            child: const Text('收起遮罩'),
                          ),
                        ],
                      ),
                      if (item.userNote.isNotEmpty) ...[
                        Text(item.userNote),
                        if (item.aiResult.isNotEmpty) const Divider(height: 16),
                      ],
                      if (item.aiResult.isNotEmpty) StudyResultView(text: item.aiResult),
                    ],
                  ),
                ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (item.notePath.isNotEmpty)
                  FilledButton.tonalIcon(
                    onPressed: () => openReviewNoteInEditor(item),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('打开错题本手写'),
                  ),
                for (final m in StudyMastery.values)
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(m.label, style: const TextStyle(fontSize: 11)),
                    selected: item.mastery == m,
                    onSelected: (selected) async {
                      if (!selected) return;
                      await StudyReviewStore.updateMastery(item.id, m);
                      if (mounted) _reloadReviewItems();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '已归档：${item.notePath}',
              style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 880,
          maxHeight: screen.height * 0.86,
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_awesome, size: 22),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '错题本与学习整理',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: opening ? null : openAiSettings,
                    icon: const Icon(Icons.tune, size: 18),
                    label: const Text('配置 AI 接口'),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: opening ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(
                    value: 0,
                    icon: Icon(Icons.note_add_outlined, size: 18),
                    label: Text('从笔记摘录'),
                  ),
                  ButtonSegment(
                    value: 1,
                    icon: Icon(Icons.quiz_outlined, size: 18),
                    label: Text('复习错题本（二刷）'),
                  ),
                ],
                selected: {activeTab},
                onSelectionChanged: (s) {
                  setState(() => activeTab = s.first);
                  if (s.first == 1) _reloadReviewItems();
                },
              ),
              const SizedBox(height: 12),
              Expanded(
                child: activeTab == 0
                    ? _buildClipTab(context)
                    : _buildReviewTab(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
