import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:llama_flutter_android/llama_flutter_android.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/student_ai/study_model_download.dart';
import 'package:saber/data/student_ai/study_prompts.dart';

/// Text-only local study assistant. The original notes are never modified.
class StudentAiDialog extends StatefulWidget {
  const new({super.key, this.initialText = '', this.sourceNotice});
  final String initialText;
  final String? sourceNotice;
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
      final prompt = makeStudyPrompt(task, input.text);
      setState(() { loading = true; generating = true; message = null; output.clear(); });
      // Each study task has its own source. Do not let a previous question
      // remain in the native KV cache and influence this answer.
      await model.clearContext();
      await for (final token in model.generateChat(
        messages: [ChatMessage(role: 'user', content: prompt)],
        template: 'chatml', maxTokens: 700, temperature: 0.2,
      ).timeout(const Duration(minutes: 3))) {
        if (!mounted) break;
        output.text += token;
      }
    } catch (e) {
      await model.stop();
      if (mounted) setState(() => message = '生成失败：$e');
    } finally {
      if (mounted) setState(() { loading = false; generating = false; });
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
      if (generating) TextButton(onPressed: () => model.stop(), child: const Text('停止生成')),
      TextButton(onPressed: output.text.isEmpty ? null : () => Clipboard.setData(ClipboardData(text: output.text)), child: const Text('复制')),
      TextButton(onPressed: !loaded || loading ? null : () => run(StudyTask.mistakeReview), child: const Text('整理错题')),
      TextButton(onPressed: !loaded || loading ? null : () => run(StudyTask.knowledgeSummary), child: const Text('总结知识点')),
    ],
  ));
}
