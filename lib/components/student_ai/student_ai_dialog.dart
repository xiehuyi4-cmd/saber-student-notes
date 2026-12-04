import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/student_ai/study_ai_settings_dialog.dart';
import 'package:saber/components/student_ai/study_result_view.dart';
import 'package:saber/data/student_ai/study_ai_client.dart';
import 'package:saber/data/student_ai/study_ai_config.dart';
import 'package:saber/data/student_ai/study_note_save.dart';
import 'package:saber/data/student_ai/study_prompts.dart';

/// Offline mistake/knowledge clipper with optional BYOK multimodal AI analysis.
/// Source notes are never modified.
class StudentAiDialog extends StatefulWidget {
  const StudentAiDialog({
    super.key,
    this.initialText = '',
    this.sourceNotice,
    this.sourceImage,
    this.extraImages = const [],
    this.sourceReference,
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
  late final StudyAiClient client = widget.testClient ?? StudyAiClient();

  StudyAiConfig config = const StudyAiConfig();
  String category = '错题本';
  String selectedSubject = '数学';
  final Set<String> selectedTags = <String>{};

  late final List<Uint8List> batchImages = [
    if (widget.sourceImage != null && widget.sourceImage!.isNotEmpty)
      widget.sourceImage!,
    ...widget.extraImages.where((e) => e.isNotEmpty),
  ];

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
  }

  Future<void> _loadConfig() async {
    try {
      final loaded = await StudyAiConfigStore.load();
      if (mounted) setState(() => config = loaded);
    } catch (_) {
      // Ignore storage errors; user can still use offline clipping or configure manually.
    }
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

  /// Collects images for either the current selection/page or the entire notebook.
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
      category = task == StudyTask.mistakeReview ? '错题本' : '知识点';
      message = '正在准备请求…';
    });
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
        output.text += token;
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
      final path = await saveStudyNote(
        input: input.text,
        result: output.text,
        sourceImage: batchImages.isEmpty ? null : batchImages.first,
        extraImages: batchImages.length > 1 ? batchImages.sublist(1) : const [],
        category: category,
        subject: selectedSubject,
        tags: selectedTags.toList(),
        sourceReference: widget.sourceReference,
      );
      if (mounted) setState(() => message = '已离线保存到：$path');
    } catch (e) {
      if (mounted) setState(() => message = '保存失败：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    input.dispose();
    output.dispose();
    client.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: const Text('错题本与学习整理'),
        content: SizedBox(
          width: 640,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.sourceNotice != null) Text(widget.sourceNotice!),
                if (widget.sourceReference != null)
                  Text('来源：${widget.sourceReference}'),
                if (batchImages.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Center(
                    child: Image.memory(
                      batchImages.first,
                      height: 150,
                      fit: BoxFit.contain,
                    ),
                  ),
                  if (batchImages.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('已载入 ${batchImages.length} 张页面截图（保存时将全部保留）。'),
                    ),
                ],
                const SizedBox(height: 12),
                const Text('1. 离线快速归档（无需联网、无需 API Key）', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('错题本'),
                      selected: category == '错题本',
                      onSelected: busy ? null : (_) => setState(() => category = '错题本'),
                    ),
                    ChoiceChip(
                      label: const Text('知识点'),
                      selected: category == '知识点',
                      onSelected: busy ? null : (_) => setState(() => category = '知识点'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final s in _subjects)
                      ChoiceChip(
                        label: Text(s),
                        selected: selectedSubject == s,
                        onSelected: busy ? null : (_) => setState(() => selectedSubject = s),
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
                const SizedBox(height: 8),
                TextField(
                  controller: input,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: '自注 / 错因 / 题目文字（可选）',
                    hintText: '可写下自己的错因、思路提醒或补充文字',
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: busy ? null : saveNote,
                      icon: const Icon(Icons.bookmark_add_outlined),
                      label: Text('离线保存到$category（$selectedSubject）'),
                    ),
                    if (widget.captureDateRange != null)
                      OutlinedButton.icon(
                        onPressed: busy ? null : runDateRangeCollect,
                        icon: const Icon(Icons.date_range_outlined),
                        label: const Text('按日期读取多本笔记'),
                      ),
                  ],
                ),
                const Divider(height: 24),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '2. 可选 AI 解析与总结（自带 API Key）',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: busy ? null : openAiSettings,
                      icon: const Icon(Icons.tune),
                      label: Text(config.isConfigured ? '更换 AI 接口' : '配置 AI 接口'),
                    ),
                  ],
                ),
                Text(
                  config.isConfigured
                      ? '当前接口：${config.model}（${config.supportsVision ? '支持识图' : '仅文字'}）。点击下方按钮才会发送当前内容。'
                      : '未配置 API Key。可填入通义千问 VL / Gemini / OpenAI / DeepSeek 等兼容接口，获得高准确率的多模态解析。',
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: busy
                          ? null
                          : () => runAi(StudyTask.mistakeReview),
                      icon: const Icon(Icons.psychology_outlined),
                      label: const Text('AI 解析错题'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: busy
                          ? null
                          : () => runAi(
                                StudyTask.knowledgeSummary,
                                allPages: widget.pageCount > 1 && widget.capturePage != null && batchImages.length <= 1,
                              ),
                      icon: const Icon(Icons.auto_stories_outlined),
                      label: Text(
                        widget.pageCount > 1 && widget.capturePage != null && batchImages.length <= 1
                            ? 'AI 总结整本（最多12页）'
                            : 'AI 总结知识点',
                      ),
                    ),
                  ],
                ),
                if (busy) ...[
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(),
                ],
                if (message != null) ...[
                  const SizedBox(height: 8),
                  SelectableText(message!),
                ],
                if (output.text.isNotEmpty || generating) ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: output,
                    maxLines: 8,
                    readOnly: true,
                    decoration: const InputDecoration(
                      labelText: 'AI 生成结果（供参考，请核对）',
                    ),
                  ),
                ],
                if (!busy && output.text.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text('公式排版预览'),
                  StudyResultView(text: output.text),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
          if (generating)
            TextButton(
              onPressed: () {
                stopRequested = true;
                client.cancel();
              },
              child: const Text('停止生成'),
            ),
          if (output.text.isNotEmpty)
            TextButton(
              onPressed: () => Clipboard.setData(ClipboardData(text: output.text)),
              child: const Text('复制结果'),
            ),
          if (output.text.isNotEmpty)
            FilledButton(
              onPressed: busy ? null : saveNote,
              child: Text('连同解析保存到$category'),
            ),
        ],
      ),
    );
  }
}
