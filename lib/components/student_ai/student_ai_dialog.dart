import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/student_ai/study_result_view.dart';
import 'package:saber/data/student_ai/custom_vision_model.dart';
import 'package:saber/data/student_ai/recognition_quality.dart';
import 'package:saber/data/student_ai/study_custom_model.dart';
import 'package:saber/data/student_ai/study_engine.dart';
import 'package:saber/data/student_ai/study_model_download.dart';
import 'package:saber/data/student_ai/study_note_save.dart';
import 'package:saber/data/student_ai/study_prompts.dart';
import 'package:saber/data/student_ai/vision_model_download.dart';

/// On-device note scanning and study assistant. Source notes are not modified.
class StudentAiDialog extends StatefulWidget {
  const new({super.key, this.initialText = '', this.sourceNotice, this.sourceImage, this.sourceReference, this.sourcePageIndex = 0, this.formulaStrokes = const [], this.pageCount = 1, this.capturePage, this.captureDateRange, this.testEngine, this.skipModelRestore = false});
  @visibleForTesting
  final StudyEngine? testEngine;
  @visibleForTesting
  final bool skipModelRestore;
  final String initialText;
  final String? sourceNotice;
  final Uint8List? sourceImage;
  final String? sourceReference;
  final int sourcePageIndex;
  final List<List<List<double>>> formulaStrokes;
  final int pageCount;
  final Future<Uint8List> Function(int pageIndex)? capturePage;
  final Stream<({String reference, Uint8List image})> Function(DateTimeRange range)? captureDateRange;
  @override
  State<StudentAiDialog> createState() => _StudentAiDialogState();
}

class _StudentAiDialogState extends State<StudentAiDialog> {
  final input = TextEditingController();
  final output = TextEditingController();
  late final StudyEngine model = widget.testEngine ?? StudyEngine();
  final visionDownload = VisionModelDownload();
  var loading = true;
  var loaded = false;
  var generating = false;
  var downloaded = false;
  var stopRequested = false;
  var visionDownloading = false;
  var textDownloading = false;
  double? downloadProgress;
  String? message;
  List<String> formulaCandidates = [];

  @override
  void initState() {
    super.initState();
    input.text = widget.initialText;
    if (widget.skipModelRestore) {
      loading = false;
      loaded = true;
    } else {
      restoreModel();
    }
  }

  Future<void> restoreModel() async {
    try {
      final preferred = await visionDownload.preferred();
      if (preferred.startsWith('custom_vision:')) {
        final files = await CustomVisionModel.load(preferred.substring('custom_vision:'.length));
        if (!mounted) return;
        if (files == null) throw StateError('本地图文模型文件不存在，请重新选择');
        setState(() => message = '正在加载已保存的图文模型');
        await model.loadModel(modelPath: files.model, projectorPath: files.projector);
        if (mounted) setState(() { loaded = true; message = null; });
        return;
      }
      if (preferred == 'custom') {
        final custom = await StudyCustomModel.savedPath();
        if (!mounted) return;
        if (custom == null) throw StateError('已保存的本地模型不存在，请重新选择');
        setState(() => message = '正在加载已保存的本地模型');
        try {
          await model.loadModel(modelPath: custom);
        } catch (_) {
          if (!await StudyCustomModel.rollbackImport()) rethrow;
          await model.loadModel(modelPath: custom);
        }
        await StudyCustomModel.confirmImport();
        if (mounted) setState(() { loaded = true; message = null; });
        return;
      }
      final vision = preferred == 'vision' ? await visionDownload.cached() : null;
      if (!mounted) return;
      if (vision != null) {
        setState(() => message = '已下载图文模型，正在加载…');
        await model.loadModel(modelPath: vision.model, projectorPath: vision.projector);
        if (mounted) setState(() { loaded = true; message = null; });
        return;
      }
      final available = await StudyModelDownload.isDownloaded();
      if (!mounted) return;
      setState(() {
        downloaded = available;
        if (available) message = '已下载模型，正在加载…';
      });
      if (available) {
        final path = await StudyModelDownload.download((_) {});
        if (!mounted) return;
        await model.loadModel(modelPath: path);
        if (mounted) setState(() { loaded = true; message = null; });
      }
    } catch (e) {
      if (mounted) setState(() => message = '模型检查或加载失败：$e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> chooseModel() async {
    var imported = false;
    try {
      final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['gguf']);
      if (file?.path == null || !mounted) return;
      setState(() { loading = true; loaded = false; message = '正在保存本地模型，请稍候'; });
      final path = await StudyCustomModel.importModel(file!.path!);
      imported = true;
      if (mounted) setState(() => message = '正在加载本地模型');
      await model.loadModel(modelPath: path);
      await visionDownload.setPreferred('custom');
      await StudyCustomModel.confirmImport();
      if (mounted) setState(() => loaded = true);
    } catch (e) {
      if (imported) await StudyCustomModel.rollbackImport();
      if (mounted) setState(() => message = '模型加载失败：$e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> downloadModel() async {
    setState(() { loading = true; loaded = false; textDownloading = true; message = null; downloadProgress = 0; });
    try {
      final path = await StudyModelDownload.download((value) {
        if (mounted) setState(() => downloadProgress = value);
      });
      if (!mounted) return;
      setState(() { textDownloading = false; message = '模型已准备，正在加载'; });
      await model.loadModel(modelPath: path);
      await visionDownload.setPreferred('text');
      if (mounted) setState(() => loaded = true);
    } catch (e) {
      if (mounted) setState(() => message = StudyModelDownload.cancelled ? '已暂停下载，下次可继续。' : '下载或加载失败：$e');
    } finally {
      if (mounted) setState(() { loading = false; textDownloading = false; downloadProgress = null; });
    }
  }

  Future<void> loadVision() async {
    setState(() { loading = true; loaded = false; visionDownloading = true; downloadProgress = 0; message = '正在准备图文模型'; });
    try {
      final files = await visionDownload.download((value) {
        if (mounted) setState(() => downloadProgress = value);
      });
      if (!mounted) return;
      setState(() { visionDownloading = false; downloadProgress = null; message = '正在加载图文模型'; });
      await model.loadModel(modelPath: files.model, projectorPath: files.projector);
      await visionDownload.setPreferred('vision');
      if (mounted) setState(() { loaded = true; message = null; });
    } catch (e) {
      if (mounted) setState(() => message = visionDownload.cancelled ? '已暂停下载，下次可继续。' : '图文模型准备失败：$e');
    } finally {
      if (mounted) setState(() { loading = false; visionDownloading = false; downloadProgress = null; });
    }
  }

  Future<void> chooseVision() async {
    try {
      final modelFile = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['gguf']);
      if (modelFile?.path == null || !mounted) return;
      setState(() => message = '请选择与模型配套的 mmproj 投影文件');
      final projectorFile = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['gguf']);
      if (projectorFile?.path == null || !mounted) return;
      setState(() { loading = true; loaded = false; downloadProgress = 0; message = '正在复制并校验图文模型'; });
      final files = await CustomVisionModel.importPair(modelFile!.path!, projectorFile!.path!, (value) {
        if (mounted) setState(() => downloadProgress = value);
      });
      if (mounted) setState(() { downloadProgress = null; message = '正在加载本地图文模型'; });
      await model.loadModel(modelPath: files.model, projectorPath: files.projector);
      await visionDownload.setPreferred('custom_vision:${files.id}');
      if (mounted) setState(() { loaded = true; message = null; });
    } catch (e) {
      if (mounted) setState(() => message = '本地图文模型导入失败：$e');
    } finally {
      if (mounted) setState(() { loading = false; downloadProgress = null; });
    }
  }

  Future<void> recognizePageImage() async {
    final image = widget.sourceImage;
    if (image == null || !model.hasVision) return;
    setState(() { loading = true; generating = true; stopRequested = false; message = '正在识别图片，请稍候'; });
    try {
      final buffer = StringBuffer();
      const prompt = '逐行转写图片中可见的题目、手写内容和公式。不要解题，不要补写看不清的内容，'
          '无法辨认的字符标为[待核对]。保留数字、单位和数学符号。';
      await for (final token in model.generate(prompt: prompt, maxTokens: 700, image: image)
          .timeout(const Duration(minutes: 5))) {
        if (!mounted || stopRequested) break;
        buffer.write(token);
      }
      if (!mounted) return;
      final recognized = buffer.toString().trim();
      if (stopRequested) {
        setState(() => message = '已停止识别');
      } else if (recognized.isEmpty || hasObviousRecognitionCorruption(recognized)) {
        setState(() => message = '识别结果不完整，请重新框选或手动填写。');
      } else {
        final existing = input.text.trim();
        input.text = existing.isEmpty ? recognized : '$existing\n\n【图片识别，请核对】\n$recognized';
        setState(() => message = '识别完成，请对照原图核对并修改文字后再整理。');
      }
    } catch (e) {
      if (mounted) setState(() => message = '识别失败：$e');
    } finally {
      if (mounted) setState(() { loading = false; generating = false; });
    }
  }

  Future<void> recognizeNotebook() async {
    final capture = widget.capturePage;
    if (capture == null || !model.hasVision) return;
    setState(() { loading = true; generating = true; stopRequested = false; message = '正在读取笔记'; });
    final pages = <String>[];
    void appendPages() {
      final existing = input.text.trim();
      final readText = pages.join('\n\n');
      if (readText.isNotEmpty) input.text = existing.isEmpty ? readText : '$existing\n\n【整本笔记识别，请核对】\n$readText';
    }
    try {
      for (var i = 0; i < widget.pageCount && !stopRequested; i++) {
        if (mounted) setState(() => message = '正在识别第 ${i + 1}/${widget.pageCount} 页');
        final image = await capture(i);
        if (stopRequested) break;
        final buffer = StringBuffer();
        await for (final token in model.generate(
          image: image, maxTokens: 500,
          prompt: '逐行转写图片里的笔记、题目和公式。不要补写看不清的部分；无法辨认的内容标为[待核对]。',
        ).timeout(const Duration(minutes: 5))) {
          if (!mounted || stopRequested) break;
          buffer.write(token);
        }
        if (stopRequested) break;
        final text = buffer.toString().trim();
        pages.add('【第 ${i + 1} 页】\n${text.isEmpty || hasObviousRecognitionCorruption(text) ? '[识别失败，待核对]' : text}');
      }
      if (!mounted) return;
      appendPages();
      setState(() => message = stopRequested
          ? '已停止；已识别 ${pages.length} 页，请核对后继续。'
          : '已读取 ${pages.length} 页，请核对和修改后点击总结知识点。');
    } catch (e) {
      if (mounted) {
        appendPages();
        setState(() => message = '读取笔记失败（已保留 ${pages.length} 页）：$e');
      }
    } finally {
      if (mounted) setState(() { loading = false; generating = false; });
    }
  }

  /// Scan the selected page or each page and immediately generate a result.
  Future<void> scanAndRun(StudyTask task, {required bool allPages}) async {
    if (widget.sourceImage == null) return;
    if (!model.hasVision) {
      await loadVision();
      if (!mounted || !model.hasVision) return;
    }
    setState(() { loading = true; generating = true; stopRequested = false;
      message = '正在扫描笔记'; output.clear(); });
    final pages = <String>[];
    try {
      final count = allPages && widget.capturePage != null ? widget.pageCount : 1;
      for (var i = 0; i < count; i++) {
        if (!mounted || stopRequested) break;
        setState(() => message = '正在扫描第 ${i + 1}/$count 页');
        final image = allPages && widget.capturePage != null
            ? await widget.capturePage!(i) : widget.sourceImage!;
        final buffer = StringBuffer();
        await for (final token in model.generate(
          image: image, maxTokens: 700,
          prompt: '逐行转写图片里的笔记、题目、手写内容和公式。保留可见的叉号、批改或纠正标记，并指出标记对应的内容；看不清则写[标记待核对]。不要解题或补写看不清的内容；无法辨认的内容标为[待核对]。保留数字、符号和单位。',
        ).timeout(const Duration(minutes: 5))) {
          if (!mounted || stopRequested) break;
          buffer.write(token);
        }
        if (!mounted || stopRequested) break;
        final text = buffer.toString().trim();
        if (text.isEmpty || hasObviousRecognitionCorruption(text)) {
          throw StateError('第 ${i + 1} 页识别失败，请重新选择清晰区域');
        }
        final actualPage = allPages && widget.capturePage != null ? i + 1 : widget.sourcePageIndex + 1;
        pages.add('【第 $actualPage 页，请核对】\n$text');
      }
      if (!mounted) return;
      if (stopRequested) {
        input.text = pages.join('\n\n');
        setState(() => message = '已停止扫描，保留已读取的 ${pages.length} 页');
        return;
      }
      if (pages.isEmpty) throw StateError('没有读取到可整理的内容');
      input.text = pages.join('\n\n');
      setState(() { loading = false; generating = false; message = '扫描完成，正在整理'; });
      await run(task);
      if (mounted && !stopRequested && message == null && output.text.isNotEmpty) {
        setState(() => message = '已扫描并生成结果，请对照原笔记核对；可以保存为新笔记。');
      }
    } catch (e) {
      if (mounted) {
        if (pages.isNotEmpty) input.text = pages.join('\n\n');
        setState(() => message = '扫描未完成，已保留 ${pages.length} 页：$e');
      }
    } finally {
      if (mounted) setState(() { loading = false; generating = false; });
    }
  }

  Future<void> recognizeDateRange() async {
    final capture = widget.captureDateRange;
    if (capture == null || !model.hasVision) return;
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context, firstDate: DateTime(2000), lastDate: now,
      helpText: '按笔记文件最后修改日期筛选（包含子文件夹）',
    );
    if (range == null || !mounted) return;
    setState(() { loading = true; generating = true; stopRequested = false;
      message = '按文件最后修改时间读取已保存笔记'; });
    final pages = <String>[];
    void appendPages() {
      if (pages.isEmpty) return;
      final existing = input.text.trim();
      input.text = [if (existing.isNotEmpty) existing, '【按文件修改日期识别，请逐页核对】', ...pages].join('\n\n');
    }
    try {
      await for (final page in capture(range)) {
        if (!mounted || stopRequested) break;
        setState(() => message = '正在识别 ${page.reference}（已完成 ${pages.length} 页）');
        final buffer = StringBuffer();
        await for (final token in model.generate(
          image: page.image, maxTokens: 500,
          prompt: '逐行转写图片里的笔记、题目和公式。不要补写看不清的部分；无法辨认的内容标为[待核对]。',
        ).timeout(const Duration(minutes: 5))) {
          if (!mounted || stopRequested) break;
          buffer.write(token);
        }
        if (stopRequested || !mounted) break;
        final text = buffer.toString().trim();
        pages.add('【${page.reference}】\n${text.isEmpty || hasObviousRecognitionCorruption(text) ? '[识别失败，待核对]' : text}');
      }
      if (!mounted) return;
      appendPages();
      setState(() => message = stopRequested ? '已停止，保留 ${pages.length} 页。'
          : pages.isEmpty ? '所选日期没有已保存的笔记。'
          : '已读取 ${pages.length} 页，正在总结。日期为文件最后修改日期。');
      if (!stopRequested && pages.isNotEmpty) {
        setState(() { loading = false; generating = false; });
        await run(StudyTask.knowledgeSummary);
        if (mounted && !stopRequested && message == null && output.text.isNotEmpty) {
          setState(() => message = '已读取 ${pages.length} 页并生成总结，请核对。日期为文件最后修改日期。');
        }
      }
    } catch (e) {
      if (mounted) { appendPages(); setState(() => message = '读取失败，已保留 ${pages.length} 页：$e'); }
    } finally {
      if (mounted) setState(() { loading = false; generating = false; });
    }
  }

  Future<void> assistFormula() async {
    const channel = MethodChannel('org.saberstudent.notes/formula');
    setState(() { loading = true; message = '正在准备公式辅助识别'; formulaCandidates = []; });
    try {
      if (!(await channel.invokeMethod<bool>('available') ?? false)) {
        if (mounted) setState(() => message = '正在下载公式辅助模型（约 35 MB，非商业许可）');
        final success = await channel.invokeMethod<bool>('download') ?? false;
        if (!success) throw StateError('模型下载未完成');
      }
      if (mounted) setState(() => message = '正在识别所选笔迹');
      final raw = await channel.invokeListMethod<String>('recognize', {'strokes': widget.formulaStrokes}) ?? [];
      final candidates = raw.where((s) => s.trim().isNotEmpty && s.length <= 300 &&
          !hasObviousRecognitionCorruption(s)).toList();
      if (mounted) setState(() {
        formulaCandidates = candidates;
        message = candidates.isEmpty ? '未得到可用候选，请重新框选单个公式或手动填写。' : '请选择并核对候选公式；结果不会自动写入。';
      });
    } catch (e) {
      if (mounted) setState(() => message = '公式辅助识别失败：$e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> run(StudyTask task) async {
    try {
      final source = input.text.trim();
      if (source.isEmpty) throw ArgumentError('请先输入或读取学习资料');
      setState(() { loading = true; generating = true; message = null; output.clear(); });
      stopRequested = false;
      final chunks = splitStudySource(source);
      if (task == StudyTask.mistakeReview && source.runes.length > 800) {
        final sections = splitStudySource(source, maxRunes: 800);
        for (var i = 0; i < sections.length && !stopRequested; i++) {
          if (mounted) setState(() => message = '正在整理第 ${i + 1}/${sections.length} 段错题');
          final part = await generate(task, sections[i], maxTokens: 700);
          if (part.trim().isEmpty && !stopRequested) throw StateError('第 ${i + 1} 段没有生成结果');
          if (part.trim().isNotEmpty) output.text += '【第 ${i + 1} 段】\n$part\n\n';
        }
      } else if (task != StudyTask.knowledgeSummary || chunks.length <= 1) {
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
    if (stopRequested) return '';
    final result = StringBuffer();
    await for (final token in model.generate(
      prompt: prompt, maxTokens: maxTokens,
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
      final source = widget.sourceReference == null ? input.text : '来源：${widget.sourceReference}\n\n${input.text}';
      final path = await saveStudyNote(input: source, result: output.text, sourceImage: widget.sourceImage);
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
    visionDownload.detach();
    if (textDownloading) StudyModelDownload.detach();
    model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(canPop: !loading || visionDownloading || textDownloading, child: AlertDialog(
    title: const Text('离线学习整理'),
    content: SizedBox(width: 620, child: SingleChildScrollView(child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.sourceImage == null
            ? '在本机运行模型，整理学习资料。'
            : '直接扫描所选笔记的手写、图片与 PDF，再生成整理结果。请对照原笔记核对。'),
        if (widget.sourceNotice != null) Text(widget.sourceNotice!),
        if (widget.sourceReference != null) Text('来源：${widget.sourceReference}'),
        if (widget.sourceImage != null) ...[
          const Text('请对照图片核对识别文字；保存时会保留该图片。'),
          Image.memory(widget.sourceImage!, height: 150, fit: BoxFit.contain),
        ],
        if (widget.sourceImage != null) ...[
          FilledButton.icon(
            onPressed: loading ? null : () => scanAndRun(StudyTask.mistakeReview, allPages: false),
            icon: const Icon(Icons.document_scanner_outlined),
            label: Text(model.hasVision ? '扫描本页并整理错题' : '准备图文模型并扫描本页错题'),
          ),
          if (widget.pageCount > 1 && widget.capturePage != null) TextButton.icon(
            onPressed: loading ? null : () => scanAndRun(StudyTask.mistakeReview, allPages: true),
            icon: const Icon(Icons.library_books_outlined),
            label: const Text('扫描整本并整理错题'),
          ),
          FilledButton.tonalIcon(
            onPressed: loading ? null : () => scanAndRun(StudyTask.knowledgeSummary, allPages: widget.pageCount > 1),
            icon: const Icon(Icons.auto_stories_outlined),
            label: Text(widget.pageCount > 1 ? '扫描整本并总结知识点（${widget.pageCount} 页）' : '扫描本页并总结知识点'),
          ),
          if (!model.hasVision) const Text('首次扫描需要下载图文模型（约 1.55 GB），也可以选择已下载的本地图文模型。'),
        ],
        if (widget.sourceImage != null) TextButton(
          onPressed: loading || model.hasVision ? null : loadVision,
          child: const Text('下载并加载图文模型（约 1.55 GB）'),
        ),
        if (widget.sourceImage != null) TextButton(
          onPressed: loading ? null : chooseVision,
          child: const Text('选择本地图文模型及配套投影文件'),
        ),
        if (model.hasVision && widget.sourceImage == null) TextButton(
          onPressed: loading ? null : downloadModel,
          child: const Text('切回已下载文字模型（如未下载需约 1.12 GB）'),
        ),
        if (widget.sourceImage != null && model.hasVision) TextButton(
          onPressed: loading ? null : recognizePageImage,
          child: const Text('识别选区文字和公式'),
        ),
        if (widget.pageCount > 1 && widget.capturePage != null && model.hasVision)
          TextButton(
            onPressed: loading ? null : recognizeNotebook,
            child: Text('读取整本笔记（${widget.pageCount} 页，结果需核对）'),
          ),
        if (widget.captureDateRange != null && model.hasVision) TextButton(
          onPressed: loading ? null : recognizeDateRange,
          child: const Text('按文件最后修改日期读取笔记（含子文件夹）'),
        ),
        if (widget.formulaStrokes.isNotEmpty) ...[
          const Text('若选区仅为一条手写公式，可使用笔迹辅助识别；首次需下载约 35 MB，模型仅供非商业使用。'),
          TextButton(onPressed: loading ? null : assistFormula, child: const Text('提取选区公式候选')),
          for (final candidate in formulaCandidates) TextButton(
            onPressed: loading ? null : () {
              input.text = '${input.text}\n$candidate'.trim();
              setState(() => message = '候选已加入，请核对公式。');
            },
            child: Text(candidate),
          ),
        ],
        if (visionDownloading || textDownloading) const Text('可关闭窗口或切到后台继续下载；重新打开后可继续查看。'),
        if (visionDownloading) TextButton(onPressed: visionDownload.cancel, child: const Text('暂停下载')),
        if (textDownloading) const TextButton(onPressed: StudyModelDownload.cancel, child: Text('暂停文字模型下载')),
        if (widget.sourceImage == null) TextButton(onPressed: loading ? null : chooseModel, child: Text(loaded ? '更换本地文字模型' : '选择本地 GGUF 模型')),
        if (!loaded && widget.sourceImage == null) TextButton(onPressed: loading ? null : downloadModel, child: Text(downloaded ? '加载已下载模型' : '下载推荐文字模型（约 1.12 GB）')),
        if (!loaded && widget.sourceImage == null) const Text('推荐模型为 Qwen2.5-1.5B-Instruct，Apache-2.0；首次下载需要网络和足够存储空间。'),
        if (loaded) const Text('模型已加载'),
        ExpansionTile(title: const Text('查看和修改扫描识别文字'), children: [
          TextField(controller: input, maxLines: 6, decoration: const InputDecoration(labelText: '识别文字（请核对）')),
          TextButton(onPressed: !loaded || loading ? null : () => run(StudyTask.mistakeReview), child: const Text('按已校对文字整理错题')),
          TextButton(onPressed: !loaded || loading ? null : () => run(StudyTask.knowledgeSummary), child: const Text('按已校对文字总结知识点')),
        ]),
        if (loading) LinearProgressIndicator(value: downloadProgress),
        if (message != null) SelectableText(message!),
        TextField(controller: output, maxLines: 8, readOnly: true, decoration: const InputDecoration(labelText: '生成结果（请核对）')),
        if (!loading && output.text.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('公式排版预览'),
          StudyResultView(text: output.text),
        ],
      ],
    ))),
    actions: [
      TextButton(onPressed: loading && !visionDownloading && !textDownloading ? null : () => Navigator.pop(context), child: const Text('关闭')),
      if (generating) TextButton(onPressed: () { stopRequested = true; model.stop(); }, child: const Text('停止生成')),
      TextButton(onPressed: output.text.isEmpty ? null : () => Clipboard.setData(ClipboardData(text: output.text)), child: const Text('复制')),
      TextButton(onPressed: loading || output.text.isEmpty ? null : saveNote, child: const Text('保存到笔记')),
      if (widget.sourceImage == null) TextButton(onPressed: !loaded || loading ? null : () => run(StudyTask.mistakeReview), child: const Text('整理错题')),
      if (widget.sourceImage == null) TextButton(onPressed: !loaded || loading ? null : () => run(StudyTask.knowledgeSummary), child: const Text('总结知识点')),
    ],
  ));
}
