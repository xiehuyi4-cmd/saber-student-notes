import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/student_ai/study_ai_settings_dialog.dart';
import 'package:saber/components/student_ai/study_clipper.dart';
import 'package:saber/components/student_ai/study_result_view.dart';
import 'package:saber/data/student_ai/study_ai_client.dart';
import 'package:saber/data/student_ai/study_ai_config.dart';
import 'package:saber/data/student_ai/study_note_save.dart';
import 'package:saber/data/student_ai/study_prompts.dart';
import 'package:saber/data/student_ai/study_review_store.dart';
import 'package:saber/data/student_ai/vocab_store.dart';

/// Tablet-first mistake/knowledge clipper workspace with append-to-notebook,
/// mastery tracking, and optional BYOK multimodal AI analysis.
class StudentAiDialog extends StatefulWidget {
  const new({
    super.key,
    this.initialText = '',
    this.sourceNotice,
    this.sourceImage,
    this.extraImages = const [],
    this.sourceReference,
    this.sourceRegion,
    this.sourcePageIndex = 0,
    this.pageCount = 1,
    this.capturePage,
    this.captureDateRange,
    this.testClient,
    this.initialConfig,
  });

  final String initialText;
  final String? sourceNotice;
  final Uint8List? sourceImage;
  final List<Uint8List> extraImages;
  final String? sourceReference;
  final Rect? sourceRegion;
  final int sourcePageIndex;
  final int pageCount;
  final Future<Uint8List> Function(int pageIndex)? capturePage;
  final Stream<({String reference, Uint8List image})> Function(DateTimeRange range)?
      captureDateRange;

  @visibleForTesting
  final StudyAiClient? testClient;
  @visibleForTesting
  final StudyAiConfig? initialConfig;

  @override
  State<StudentAiDialog> createState() => _StudentAiDialogState();
}

class _StudentAiDialogState extends State<StudentAiDialog> {
  static const _subjects = <String>['数学', '物理', '化学', '英语', '语文', '专业课', '其他'];
  static const _mistakeTags = <String>['计算失误', '概念不清', '思路卡壳', '审题遗漏', '高频考点'];

  final input = TextEditingController();
  final output = TextEditingController();
  final collectionName = TextEditingController(text: '数学错题集');
  late final StudyAiClient client = widget.testClient ?? StudyAiClient();

  var config = const StudyAiConfig();
  var category = '错题本';
  var selectedSubject = '数学';
  var mastery = StudyMastery.needsReview;
  var appendToCollection = true;
  var showFormattedPreview = true;
  final selectedTags = <String>{};
  List<String> existingCollections = const [];

  late final List<Uint8List> batchImages = [
    if (widget.sourceImage != null && widget.sourceImage!.isNotEmpty)
      widget.sourceImage!,
    ...widget.extraImages.where((e) => e.isNotEmpty),
  ];
  var activeImageIndex = 0;
  late String? _sourceReference = widget.sourceReference;

  var busy = false;
  var generating = false;
  var stopRequested = false;
  String? message;

  @override
  void initState() {
    super.initState();
    input.text = widget.initialText;
    if (widget.initialConfig != null) {
      config = widget.initialConfig!;
    } else {
      _loadConfig();
    }
    _refreshCollections();
  }

  Future<void> _loadConfig() async {
    try {
      final loaded = await StudyAiConfigStore.load();
      if (mounted) setState(() => config = loaded);
    } catch (_) {
      // Ignore storage errors; offline clipper still works.
    }
  }

  Future<void> _refreshCollections() async {
    try {
      final list = await listStudyNotebooks(category);
      if (mounted) setState(() => existingCollections = list);
    } catch (_) {
      // Ignore file listing errors.
    }
  }

  void _syncDefaultCollectionName() {
    final suffix = category == '知识点' ? '知识点本' : '错题集';
    collectionName.text = '$selectedSubject$suffix';
  }

  Future<void> openAiSettings() async {
    final updated = await showDialog<StudyAiConfig>(
      context: context,
      builder: (_) => StudyAiSettingsDialog(initialConfig: config),
    );
    if (updated == null || !mounted) return;
    if (widget.initialConfig == null) {
      if (updated.isConfigured) {
        await StudyAiConfigStore.save(updated);
      } else {
        await StudyAiConfigStore.clear();
      }
    }
    if (mounted) {
      setState(() {
        config = updated;
        message = updated.isConfigured
            ? '已保存 AI 接口配置（${updated.model}）。'
            : '已清除 AI 接口配置，当前仅使用离线摘录模式。';
      });
    }
  }

  Future<List<Uint8List>> _collectImages({required bool allPages}) async {
    if (!allPages || widget.capturePage == null || widget.pageCount <= 1) {
      return batchImages;
    }
    final captured = <Uint8List>[];
    final maxPages = widget.pageCount.clamp(1, 12);
    for (var i = 0; i < maxPages; i++) {
      if (!mounted || stopRequested) break;
      setState(() => message = '正在截取第 ${i + 1}/$maxPages 页…');
      captured.add(await widget.capturePage!(i));
    }
    return captured;
  }

  Future<void> runAi(StudyTask task, {bool allPages = false}) async {
    if (!config.isConfigured) {
      await openAiSettings();
      if (!mounted || !config.isConfigured) return;
    }
    setState(() {
      busy = true;
      generating = true;
      stopRequested = false;
      output.clear();
      category = task == StudyTask.mistakeReview || task == StudyTask.checkDerivation
          ? '错题本' : '知识点';
      _syncDefaultCollectionName();
      message = '正在准备请求…';
    });
    _refreshCollections();
    try {
      final images = await _collectImages(allPages: allPages);
      if (!mounted || stopRequested) return;
      if (images.isEmpty && input.text.trim().isEmpty) {
        throw ArgumentError('请先选择笔记截图或输入学习文字');
      }
      setState(() => message = '正在调用 ${config.model} 生成结果…');
      await for (final token in client.generate(
        config: config,
        task: task,
        text: input.text,
        images: images,
      )) {
        if (!mounted || stopRequested) break;
        setState(() => output.text += token);
      }
      if (!mounted) return;
      if (stopRequested) {
        setState(() => message = '已停止生成');
      } else if (output.text.trim().isEmpty) {
        setState(() => message = '模型未返回内容，请检查模型名称或稍后重试。');
      } else {
        setState(() => message = '生成完成，请对照原题核对后保存。');
      }
    } catch (e) {
      if (mounted) setState(() => message = 'AI 请求失败：$e');
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          generating = false;
        });
      }
    }
  }

  Future<void> runDateRangeCollect() async {
    final capture = widget.captureDateRange;
    if (capture == null) return;
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: now,
      helpText: '按笔记文件最后修改日期筛选（包含子文件夹）',
    );
    if (range == null || !mounted) return;
    setState(() {
      busy = true;
      stopRequested = false;
      message = '正在按文件最后修改日期读取笔记…';
    });
    final collected = <Uint8List>[];
    final refs = <String>[];
    try {
      await for (final page in capture(range)) {
        if (!mounted || stopRequested) break;
        collected.add(page.image);
        refs.add(page.reference);
        setState(() => message = '已读取 ${collected.length} 页：${page.reference}');
        if (collected.length >= 20) break;
      }
      if (!mounted) return;
      if (collected.isEmpty) {
        setState(() => message = '所选日期范围内没有已保存的笔记。');
        return;
      }
      setState(() {
        _sourceReference = '按日期汇总 · 共 ${collected.length} 页';
        batchImages
          ..clear()
          ..addAll(collected);
        final header = '按文件修改日期汇总（共 ${collected.length} 页）：\n${refs.join('\n')}';
        input.text = input.text.trim().isEmpty ? header : '${input.text.trim()}\n\n$header';
        message = '已读取 ${collected.length} 页；可直接离线保存到笔记，或使用已配置的 AI 接口总结。';
      });
    } catch (e) {
      if (mounted) setState(() => message = '按日期读取失败：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> saveNote() async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final rawCollection = collectionName.text.trim();
      final targetPath = appendToCollection
          ? (rawCollection.startsWith('/')
              ? rawCollection
              : '/$category/${sanitizeStudyPathSegment(rawCollection).isEmpty ? '$selectedSubject${category == '知识点' ? '知识点本' : '错题集'}' : sanitizeStudyPathSegment(rawCollection)}')
          : null;
      final path = await saveStudyNote(
        input: input.text,
        result: output.text,
        sourceImage: batchImages.isEmpty ? null : batchImages.first,
        extraImages: batchImages.length > 1 ? batchImages.sublist(1) : const [],
        category: category,
        subject: selectedSubject,
        tags: selectedTags.toList(),
        sourceReference: _sourceReference,
        sourceRegion: _sourceReference == widget.sourceReference &&
            batchImages.length == 1 && widget.sourceRegion != null
            ? [widget.sourceRegion!.left, widget.sourceRegion!.top,
                widget.sourceRegion!.right, widget.sourceRegion!.bottom].join(',')
            : null,
        targetNotebookPath: targetPath,
        mastery: mastery,
      );
      if (mounted) {
        setState(
          () => message = appendToCollection
              ? '已追加到：$path'
              : '已离线保存到：$path',
        );
        _refreshCollections();
      }
    } catch (e) {
      if (mounted) setState(() => message = '保存失败：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _previewFullImage() {
    if (batchImages.isEmpty) return;
    final idx = activeImageIndex.clamp(0, batchImages.length - 1);
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            InteractiveViewer(
              child: Center(child: Image.memory(batchImages[idx])),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                style: IconButton.styleFrom(backgroundColor: Colors.black54),
                color: Colors.white,
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _appendMorePages() async {
    final capture = widget.capturePage;
    if (capture == null || widget.pageCount <= 1 || busy) return;
    final remaining = StudyClipper.maxBatchPages - batchImages.length;
    if (remaining <= 0) {
      setState(
        () => message = '当前已达单次最多 ${StudyClipper.maxBatchPages} 页上限。',
      );
      return;
    }
    final picked = await StudyClipper.pickNotePages(
      context,
      pageCount: widget.pageCount,
      title: '追加题目页码',
      maxSelection: remaining,
    );
    if (!mounted || picked == null || picked.isEmpty) return;
    setState(() {
      busy = true;
      message = '正在截取追加的 ${picked.length} 页…';
    });
    var added = 0;
    try {
      for (final pageIndex in picked) {
        if (!mounted) return;
        final bytes = await capture(pageIndex);
        if (bytes.isNotEmpty) {
          final source = StudyReviewStore.sourcePage(_sourceReference);
          if (source != null) _sourceReference = '${source.path} · 多页摘录';
          batchImages.add(bytes);
          added++;
        }
      }
      if (!mounted) return;
      setState(() {
        if (added > 0) {
          activeImageIndex = batchImages.length - 1;
          message = '已追加 $added 页，当前共 ${batchImages.length} 页题目截图。';
        }
      });
    } catch (e) {
      if (mounted) setState(() => message = '追加页码失败：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    input.dispose();
    output.dispose();
    collectionName.dispose();
    client.dispose();
    super.dispose();
  }

  Widget _buildSectionCard({
    required BuildContext context,
    required String title,
    IconData? icon,
    Widget? trailing,
    required List<Widget> children,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: colorScheme.primary),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _buildLeftColumn(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final saveButtonLabel = appendToCollection
        ? '追加到$category（$selectedSubject）'
        : '离线保存到$category（$selectedSubject）';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (batchImages.isNotEmpty) ...[
          _buildSectionCard(
            context: context,
            title: batchImages.length > 1
                ? '题目截图（共 ${batchImages.length} 页）'
                : '原题 / 笔记截图',
            icon: Icons.image_outlined,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.pageCount > 1 && widget.capturePage != null)
                  TextButton.icon(
                    onPressed: busy ? null : _appendMorePages,
                    icon: const Icon(Icons.add_photo_alternate_outlined, size: 16),
                    label: const Text('添加其他页'),
                  ),
                TextButton.icon(
                  onPressed: _previewFullImage,
                  icon: const Icon(Icons.zoom_in, size: 16),
                  label: const Text('放大'),
                ),
              ],
            ),
            children: [
              GestureDetector(
                onTap: _previewFullImage,
                child: Container(
                  height: 170,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Image.memory(
                    batchImages[activeImageIndex.clamp(0, batchImages.length - 1)],
                    fit: BoxFit.contain,
                  ),
                ),
              ),
              if (batchImages.length > 1) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 64,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: batchImages.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final isSelected =
                          idx == activeImageIndex.clamp(0, batchImages.length - 1);
                      return Stack(
                        clipBehavior: Clip.none,
                        children: [
                          GestureDetector(
                            onTap: () => setState(() => activeImageIndex = idx),
                            child: Container(
                              width: 52,
                              height: 64,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isSelected
                                      ? colorScheme.primary
                                      : colorScheme.outlineVariant,
                                  width: isSelected ? 2 : 1,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Image.memory(
                                    batchImages[idx],
                                    fit: BoxFit.cover,
                                  ),
                                  Positioned(
                                    left: 3,
                                    bottom: 3,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(
                                          alpha: 0.65,
                                        ),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        '${idx + 1}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Positioned(
                            top: -4,
                            right: -4,
                            child: GestureDetector(
                              onTap: busy
                                  ? null
                                  : () => setState(() {
                                        batchImages.removeAt(idx);
                                        if (batchImages.isEmpty) _sourceReference = null;
                                        if (activeImageIndex >=
                                            batchImages.length) {
                                          activeImageIndex =
                                              batchImages.isEmpty
                                                  ? 0
                                                  : batchImages.length - 1;
                                        }
                                      }),
                              child: Container(
                                width: 18,
                                height: 18,
                                decoration: BoxDecoration(
                                  color: colorScheme.surfaceContainerHighest,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: colorScheme.outlineVariant,
                                  ),
                                ),
                                child: Icon(
                                  Icons.close,
                                  size: 12,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
        ],
        _buildSectionCard(
          context: context,
          title: '离线归档设置（无需联网）',
          icon: Icons.bookmarks_outlined,
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: '错题本',
                  icon: Icon(Icons.assignment_late_outlined, size: 16),
                  label: Text('错题本'),
                ),
                ButtonSegment(
                  value: '知识点',
                  icon: Icon(Icons.lightbulb_outline, size: 16),
                  label: Text('知识点'),
                ),
              ],
              selected: {category},
              onSelectionChanged: busy
                  ? null
                  : (s) {
                      setState(() {
                        category = s.first;
                        _syncDefaultCollectionName();
                      });
                      _refreshCollections();
                    },
            ),
            const SizedBox(height: 10),
            const Text('保存方式', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('追加到同一本错题集'),
                  selected: appendToCollection,
                  onSelected: busy ? null : (_) => setState(() => appendToCollection = true),
                ),
                ChoiceChip(
                  label: const Text('新建独立笔记'),
                  selected: !appendToCollection,
                  onSelected: busy ? null : (_) => setState(() => appendToCollection = false),
                ),
              ],
            ),
            if (appendToCollection) ...[
              const SizedBox(height: 8),
              TextField(
                controller: collectionName,
                decoration: InputDecoration(
                  isDense: true,
                  labelText: '目标笔记本名称（存放在 /$category/）',
                  border: const OutlineInputBorder(),
                ),
              ),
              if (existingCollections.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final existing in existingCollections.take(6))
                      ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(existing.split('/').last),
                        onPressed: busy
                            ? null
                            : () => setState(() => collectionName.text = existing),
                      ),
                  ],
                ),
              ],
            ],
            const SizedBox(height: 10),
            const Text('掌握状态（用于二刷复习）', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final state in StudyMastery.values)
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(state.label),
                    selected: mastery == state,
                    onSelected: busy ? null : (_) => setState(() => mastery = state),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            const Text('学科与标签', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final s in _subjects)
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(s),
                    selected: selectedSubject == s,
                    onSelected: busy
                        ? null
                        : (_) => setState(() {
                              selectedSubject = s;
                              _syncDefaultCollectionName();
                            }),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final tag in _mistakeTags)
                  FilterChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(tag),
                    selected: selectedTags.contains(tag),
                    onSelected: busy
                        ? null
                        : (checked) => setState(() {
                              if (checked) {
                                selectedTags.add(tag);
                              } else {
                                selectedTags.remove(tag);
                              }
                            }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: busy ? null : saveNote,
              icon: const Icon(Icons.bookmark_add_outlined),
              label: Text(saveButtonLabel),
            ),
            if (widget.captureDateRange != null) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: busy ? null : runDateRangeCollect,
                icon: const Icon(Icons.date_range_outlined, size: 18),
                label: const Text('按日期读取多本笔记'),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildRightColumn(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildSectionCard(
          context: context,
          title: '自注 / 错因 / 题目文字',
          icon: Icons.edit_note_outlined,
          children: [
            TextField(
              controller: input,
              maxLines: 4,
              decoration: const InputDecoration(
                hintText: '写下自己的错因、思路提醒，或补充题干文字（保存到背面答案页，不剧透原题）',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _buildSectionCard(
          context: context,
          title: 'AI 解析与总结（可选 · BYOK）',
          icon: Icons.auto_awesome_outlined,
          trailing: TextButton.icon(
            onPressed: busy ? null : openAiSettings,
            icon: const Icon(Icons.tune, size: 16),
            label: Text(config.isConfigured ? config.model : '配置 AI 接口'),
          ),
          children: [
            Text(
              config.isConfigured
                  ? '已就绪：${config.model}（${config.supportsVision ? '支持识图' : '仅文字'}）。点击下方按钮才发送当前内容。'
                  : '不配置也能完整使用左侧离线错题本；填入自己的 API Key（通义千问 VL / Gemini / OpenAI / DeepSeek）即可识图解析。',
              style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: busy ? null : () => runAi(StudyTask.mistakeReview),
                  icon: const Icon(Icons.psychology_outlined, size: 18),
                  label: const Text('AI 解析错题'),
                ),
                FilledButton.tonalIcon(
                  onPressed: busy ? null : () => runAi(StudyTask.checkDerivation),
                  icon: const Icon(Icons.rule_rounded, size: 18),
                  label: const Text('核对推导 · 只给提示'),
                ),
                FilledButton.tonalIcon(
                  onPressed: busy
                      ? null
                      : () => runAi(
                            StudyTask.knowledgeSummary,
                            allPages: widget.pageCount > 1 &&
                                widget.capturePage != null &&
                                batchImages.length <= 1,
                          ),
                  icon: const Icon(Icons.auto_stories_outlined, size: 18),
                  label: Text(
                    widget.pageCount > 1 &&
                            widget.capturePage != null &&
                            batchImages.length <= 1
                        ? 'AI 总结整本（最多12页）'
                        : 'AI 总结知识点',
                  ),
                ),
                FilledButton.tonalIcon(
                  key: const ValueKey('ai_english_sentence_btn'),
                  onPressed: busy
                      ? null
                      : () => runAi(StudyTask.englishSentenceAnalysis),
                  icon: const Icon(Icons.account_tree_outlined, size: 18),
                  label: const Text('长难句拆解'),
                ),
                FilledButton.tonalIcon(
                  key: const ValueKey('ai_english_translation_btn'),
                  onPressed: busy
                      ? null
                      : () => runAi(StudyTask.englishTranslationPolish),
                  icon: const Icon(Icons.translate_rounded, size: 18),
                  label: const Text('精读 / 翻译批注'),
                ),
                if (generating)
                  OutlinedButton.icon(
                    onPressed: () {
                      stopRequested = true;
                      client.cancel();
                    },
                    icon: const Icon(Icons.stop, size: 18),
                    label: const Text('停止生成'),
                  ),
              ],
            ),
            if (busy) ...[
              const SizedBox(height: 10),
              const LinearProgressIndicator(),
            ],
            if (message != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: colorScheme.secondaryContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(message!),
              ),
            ],
            if (output.text.isNotEmpty || generating) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('公式排版预览'),
                    selected: showFormattedPreview,
                    onSelected: (_) => setState(() => showFormattedPreview = true),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('纯文本'),
                    selected: !showFormattedPreview,
                    onSelected: (_) => setState(() => showFormattedPreview = false),
                  ),
                  const Spacer(),
                  if (!generating)
                    Builder(
                      builder: (context) {
                        final extracted = VocabStore.parseVocabFromAiMarkdown(
                          output.text,
                        );
                        if (extracted.isEmpty) return const SizedBox.shrink();
                        return TextButton.icon(
                          key: const ValueKey('ai_import_vocab_btn'),
                          onPressed: () async {
                            for (final item in extracted) {
                              await VocabStore.addQuick(
                                term: item.term,
                                phonetic: item.phonetic,
                                partOfSpeech: item.pos,
                                meaning: item.meaning,
                                sourceNotePath: _sourceReference,
                                sourcePageIndex: widget.sourcePageIndex,
                              );
                            }
                            if (!mounted) return;
                            setState(() {
                              message =
                                  '已将 ${extracted.length} 个生词/语块一键收入英语生词本';
                            });
                          },
                          icon: const Icon(Icons.bookmark_add_outlined, size: 17),
                          label: Text('收入生词本 (${extracted.length})'),
                        );
                      },
                    ),
                  IconButton(
                    tooltip: '复制结果',
                    icon: const Icon(Icons.copy, size: 18),
                    onPressed: () => Clipboard.setData(ClipboardData(text: output.text)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (showFormattedPreview && !generating)
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(minHeight: 120, maxHeight: 320),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  child: SingleChildScrollView(
                    child: StudyResultView(text: output.text),
                  ),
                )
              else
                TextField(
                  controller: output,
                  maxLines: 8,
                  readOnly: true,
                  decoration: const InputDecoration(
                    labelText: 'AI 生成结果（供参考，请核对）',
                    border: OutlineInputBorder(),
                  ),
                ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: busy ? null : saveNote,
                icon: const Icon(Icons.save_alt),
                label: Text(
                  appendToCollection
                      ? '连同解析追加到$category'
                      : '连同解析保存到$category',
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final isWide = screen.width >= 760;

    return PopScope(
      canPop: !busy,
      child: Dialog(
        insetPadding: EdgeInsets.symmetric(
          horizontal: isWide ? 28 : 12,
          vertical: isWide ? 24 : 16,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 980,
            maxHeight: screen.height * 0.9,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        borderRadius: const BorderRadius.all(
                          Radius.circular(11),
                        ),
                      ),
                      child: Icon(
                        Icons.auto_awesome,
                        size: 19,
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            '归档错题与学习解析',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (_sourceReference != null)
                            Text(
                              '来源：${StudyReviewStore.cleanDisplayPath(_sourceReference!)}',
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: busy ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: isWide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 5, child: _buildLeftColumn(context)),
                            const SizedBox(width: 16),
                            Expanded(flex: 6, child: _buildRightColumn(context)),
                          ],
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildLeftColumn(context),
                            const SizedBox(height: 12),
                            _buildRightColumn(context),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
