import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:llama_flutter_android/llama_flutter_android.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/student_ai/study_model_download.dart';
import 'package:saber/data/student_ai/study_note_save.dart';
import 'package:saber/data/student_ai/study_prompts.dart';

/// Text-only local study assistant. The original notes are never modified.
class StudentAiDialog extends StatefulWidget {
  const new({super.key, this.initialText = '', this.sourceNotice, this.sourceImage});
  final String initialText;
  final String? sourceNotice;
  final Uint8List? sourceImage;
  @override
  State<StudentAiDialog> createState() => _StudentAiDialogState();
}

class _StudentAiDialogState extends State<StudentAiDialog> {
  final input = TextEditingController();
  final output = TextEditingController();
  final model = LlamaController();
  var loading = true;
  var loaded = false;
  var generating = false;
  var downloaded = false;
  var stopRequested = false;
  double? downloadProgress;
  String? message;

  @override
  void initState() {
    super.initState();
    input.text = widget.initialText;
    restoreModel();
  }

  Future<void> restoreModel() async {
    try {
      final available = await StudyModelDownload.isDownloaded();
      if (!mounted) return;
      setState(() {
        downloaded = available;
        if (available) message = '已下载模型，正在加载…';
      });
      if (available) {
        final path = await StudyModelDownload.download((_) {});
        if (!mounted) return;
        await model.loadModel(modelPath: path, threads: 4, contextSize: 2048, gpuLayers: 0);
        if (mounted) setState(() { loaded = true; message = null; });
      }
    } catch (e) {
      if (mounted) setState(() => message = '模型检查或加载失败：$e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> chooseModel() async {
    try {
      final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['gguf']);
      if (file?.path == null || !mounted) return;
      setState(() { loading = true; message = null; });
      await model.loadModel(modelPath: file!.path!, threads: 4, contextSize: 2048, gpuLayers: 0);
      if (mounted) setState(() => loaded = true);
    } catch (e) {
      if (mounted) setState(() => message = '模型加载失败：$e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> downloadModel() async {
    setState(() { loading = true; message = null; downloadProgress = 0; });
    try {
      final path = await StudyModelDownload.download((value) {
        if (mounted) setState(() => downloadProgress = value);
      });
      if (mounted) setState(() => message = '下载完成，正在加载模型');
      await model.loadModel(modelPath: path, threads: 4, contextSize: 2048, gpuLayers: 0);
      if (mounted) setState(() => loaded = true);
    } catch (e) {
      if (mounted) setState(() => message = '下载或加载失败：$e');
    } finally {
      if (mounted) setState(() { loading = false; downloadProgress = null; });
    }
  }

  Future<void> run(StudyTask task) async {
    try {
      final source = input.text.trim();
      if (source.isEmpty) throw ArgumentError('请先输入或读取学习资料');
      setState(() { loading = true; generating = true; message = null; output.clear(); });
      stopRequested = false;
      final chunks = splitStudySource(source);
      if (task != StudyTask.knowledgeSummary || chunks.length <= 1) {
        if (source.runes.length > 400) {
          throw ArgumentError('错题材料过长，请只保留一道题及相关条件');
        }
        await generate(task, source, maxTokens: 700, showTokens: true);
      } else {
        var summaries = <String>[];
        for (var i = 0; i < chunks.length && !stopRequested; i++) {
          if (mounted) setState(() => message = '正在整理第 ${i + 1}/${chunks.length} 段');
          final part = await generate(task, chunks[i], maxTokens: 160);
          if (part.trim().isEmpty && !stopRequested) throw StateError('模型未返回第 ${i + 1} 段结果');
          if (part.trim().isNotEmpty) summaries.add(part.trim());
        }
        if (stopRequested) {
          if (mounted) setState(() => message = '已停止');
          return;
        }
        // Keep partial summaries if a reduction would not reduce the number
        // of chunks; never loop forever or silently drop source material.
        while (summaries.length > 1 && !stopRequested) {
          final groups = splitStudySource(summaries.join('\n\n'), maxRunes: 900);
          if (groups.length >= summaries.length) break;
          final reduced = <String>[];
          for (var i = 0; i < groups.length && !stopRequested; i++) {
            if (mounted) setState(() => message = '正在合并第 ${i + 1}/${groups.length} 组要点');
            final part = await generate(task, groups[i], maxTokens: 250);
            if (part.trim().isEmpty && !stopRequested) throw StateError('模型未返回合并结果');
            if (part.trim().isNotEmpty) reduced.add(part.trim());
          }
          if (reduced.isEmpty) break;
          summaries = reduced;
        }
        if (!stopRequested) output.text = summaries.join('\n\n');
      }
      if (mounted) setState(() => message = stopRequested ? '已停止' : null);
    } catch (e) {
      await model.stop();
      if (mounted) setState(() => message = '生成失败：$e');
    } finally {
      if (mounted) setState(() { loading = false; generating = false; });
    }
  }

  Future<String> generate(StudyTask task, String source, {required int maxTokens, bool showTokens = false}) async {
    final prompt = makeStudyPrompt(task, source);
    await model.clearContext();
    if (stopRequested) return '';
    final result = StringBuffer();
    await for (final token in model.generateChat(
      messages: [ChatMessage(role: 'user', content: prompt)],
      template: 'chatml', maxTokens: maxTokens, temperature: 0.2,
    ).timeout(const Duration(minutes: 3))) {
      if (!mounted || stopRequested) break;
      result.write(token);
      if (showTokens) output.text += token;
    }
    return result.toString();
  }

  Future<void> saveNote() async {
    setState(() { loading = true; message = null; });
    try {
      final path = await saveStudyNote(input: input.text, result: output.text, sourceImage: widget.sourceImage);
      if (mounted) setState(() => message = '已保存到笔记：$path');
    } catch (e) {
      if (mounted) setState(() => message = '保存失败：$e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void dispose() {
    input.dispose();
    output.dispose();
    model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(canPop: !loading, child: AlertDialog(
    title: const Text('离线学习整理'),
    content: SizedBox(width: 620, child: SingleChildScrollView(child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('在本机运行 GGUF 模型。请粘贴题目或笔记文字；生成内容需要核对。模型及输入不会由此功能上传。'),
        if (widget.sourceNotice != null) Text(widget.sourceNotice!),
        if (widget.sourceImage != null) const Text('保存时将同时保留原页截图。'),
        if (!loaded) TextButton(onPressed: loading ? null : chooseModel, child: const Text('选择本地 GGUF 模型')),
        if (!loaded) TextButton(onPressed: loading ? null : downloadModel, child: Text(downloaded ? '加载已下载模型' : '下载推荐模型（约 1.12 GB）')),
        if (!loaded) const Text('推荐模型为 Qwen2.5-1.5B-Instruct，Apache-2.0；首次下载需要网络和足够存储空间。'),
        if (loaded) const Text('模型已加载'),
        TextField(controller: input, maxLines: 6, decoration: const InputDecoration(labelText: '题目、错因或笔记文字')),
        if (loading) LinearProgressIndicator(value: downloadProgress),
        if (message != null) SelectableText(message!),
        TextField(controller: output, maxLines: 8, readOnly: true, decoration: const InputDecoration(labelText: '生成结果（请核对）')),
      ],
    ))),
    actions: [
      TextButton(onPressed: loading ? null : () => Navigator.pop(context), child: const Text('关闭')),
      if (generating) TextButton(onPressed: () { stopRequested = true; model.stop(); }, child: const Text('停止生成')),
      TextButton(onPressed: output.text.isEmpty ? null : () => Clipboard.setData(ClipboardData(text: output.text)), child: const Text('复制')),
      TextButton(onPressed: loading || output.text.isEmpty ? null : saveNote, child: const Text('保存到笔记')),
      TextButton(onPressed: !loaded || loading ? null : () => run(StudyTask.mistakeReview), child: const Text('整理错题')),
      TextButton(onPressed: !loaded || loading ? null : () => run(StudyTask.knowledgeSummary), child: const Text('总结知识点')),
    ],
  ));
}
