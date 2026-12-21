import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/student_ai/study_ai_settings_dialog.dart';
import 'package:saber/components/student_ai/study_result_view.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/student_ai/study_ai_client.dart';
import 'package:saber/data/student_ai/study_ai_config.dart';
import 'package:saber/data/student_ai/study_prompts.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:sbn/font_fallbacks.dart';

/// Typography styles for recognized handwriting/formula paste-back.
enum TypesetPasteStyle { textbookSerif, cleanSans }

extension TypesetPasteStyleX on TypesetPasteStyle {
  String get label => switch (this) {
    .textbookSerif => '教材衬线',
    .cleanSans => '现代无衬线',
  };
}

/// Computes the tight axis-aligned bounding box covering all [strokes].
/// Returns `null` when [strokes] contains no finite geometry.
Rect? computeStrokesBounds(List<Stroke> strokes) =>
    HandwritingRecognitionDialog.computeStrokesBounds(strokes);

/// Renders [strokes] onto an opaque white PNG image suitable for multimodal
/// handwriting & math OCR, capping the longest side at `1600px`.
Future<Uint8List?> renderSelectedStrokesToPng(
  List<Stroke> strokes, {
  double pixelRatio = 2.5,
  double padding = 20,
}) => HandwritingRecognitionDialog.renderSelectedStrokesToPng(
  strokes,
  pixelRatio: pixelRatio,
  padding: padding,
);

/// Result returned when the user chooses to paste the recognized typeset card
/// back into the editor page.
class HandwritingPasteResult {
  const new({
    required this.pngBytes,
    required this.replaceOriginal,
    required this.recognizedText,
  });

  final Uint8List pngBytes;
  final bool replaceOriginal;
  final String recognizedText;
}

/// Nebo/MyScript-style handwriting & math formula recognition dialog for
/// lasso-selected strokes, with live LaTeX rendering, optional source tweaking,
/// one-tap plain text / LaTeX copy, and high-DPI typeset paste-back.
class HandwritingRecognitionDialog extends StatefulWidget {
  const new({
    super.key,
    required this.strokes,
    this.targetLineHeight,
    this.clientOverride,
    this.configOverride,
    this.strokeRendererOverride,
  });

  final List<Stroke> strokes;
  final double? targetLineHeight;
  final StudyAiClient? clientOverride;
  final StudyAiConfig? configOverride;
  final Future<Uint8List?> Function(List<Stroke> strokes)?
  strokeRendererOverride;

  static const _maxEdgePx = 1600.0;

  static Rect? computeStrokesBounds(List<Stroke> strokes) {
    if (strokes.isEmpty) return null;

    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;

    void includePoint(double x, double y) {
      if (!x.isFinite || !y.isFinite) return;
      if (x < minX) minX = x;
      if (y < minY) minY = y;
      if (x > maxX) maxX = x;
      if (y > maxY) maxY = y;
    }

    for (final stroke in strokes) {
      if (stroke.isEmpty) continue;
      if (stroke is CircleStroke) {
        final halfWidth = stroke.options.size / 2;
        final extent = stroke.radius + halfWidth;
        includePoint(stroke.center.dx - extent, stroke.center.dy - extent);
        includePoint(stroke.center.dx + extent, stroke.center.dy + extent);
        continue;
      }
      if (stroke is RectangleStroke) {
        final halfWidth = stroke.options.size / 2;
        final inflated = stroke.rect.inflate(halfWidth);
        includePoint(inflated.left, inflated.top);
        includePoint(inflated.right, inflated.bottom);
        continue;
      }

      final polygon = stroke.highQualityPolygon;
      if (polygon.isNotEmpty) {
        for (final pt in polygon) {
          includePoint(pt.dx, pt.dy);
        }
      } else {
        final halfWidth = stroke.options.size / 2;
        for (final pt in stroke.recognitionPoints) {
          if (pt.length < 2) continue;
          includePoint(pt[0] - halfWidth, pt[1] - halfWidth);
          includePoint(pt[0] + halfWidth, pt[1] + halfWidth);
        }
      }
    }

    if (!minX.isFinite || !minY.isFinite || !maxX.isFinite || !maxY.isFinite) {
      return null;
    }
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  static Future<Uint8List?> renderSelectedStrokesToPng(
    List<Stroke> strokes, {
    double pixelRatio = 2.5,
    double padding = 20,
  }) async {
    final bounds = computeStrokesBounds(strokes);
    if (bounds == null) return null;

    final safePadding = math.max(0.0, padding);
    final logicalWidth = math.max(1.0, bounds.width + safePadding * 2);
    final logicalHeight = math.max(1.0, bounds.height + safePadding * 2);
    final longestLogicalSide = math.max(logicalWidth, logicalHeight);
    final safeRatio = math.max(0.25, pixelRatio);
    final effectiveScale = math.min(safeRatio, _maxEdgePx / longestLogicalSide);

    final pixelWidth = math.max(
      1,
      math.min(_maxEdgePx.toInt(), (logicalWidth * effectiveScale).round()),
    );
    final pixelHeight = math.max(
      1,
      math.min(_maxEdgePx.toInt(), (logicalHeight * effectiveScale).round()),
    );

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(pixelWidth / logicalWidth, pixelHeight / logicalHeight);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, logicalWidth, logicalHeight),
      Paint()..color = Colors.white,
    );
    canvas.translate(-bounds.left + safePadding, -bounds.top + safePadding);

    // Draw highlighter strokes first so ink strokes remain crisp on top.
    for (final stroke in strokes) {
      if (stroke.isEmpty || stroke.toolId != .highlighter) continue;
      _paintStrokeForRecognition(canvas, stroke, isHighlighter: true);
    }
    for (final stroke in strokes) {
      if (stroke.isEmpty || stroke.toolId == .highlighter) continue;
      _paintStrokeForRecognition(canvas, stroke, isHighlighter: false);
    }

    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(pixelWidth, pixelHeight);
      try {
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        if (byteData == null) return null;
        return byteData.buffer.asUint8List(
          byteData.offsetInBytes,
          byteData.lengthInBytes,
        );
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  static void _paintStrokeForRecognition(
    Canvas canvas,
    Stroke stroke, {
    required bool isHighlighter,
  }) {
    final drawColor = isHighlighter
        ? stroke.color.withAlpha(Highlighter.alpha)
        : stroke.color;

    if (stroke is CircleStroke) {
      canvas.drawCircle(
        stroke.center,
        stroke.radius,
        Paint()
          ..color = drawColor
          ..style = .stroke
          ..strokeWidth = stroke.options.size
          ..isAntiAlias = true,
      );
      return;
    }

    if (stroke is RectangleStroke) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          stroke.rect,
          Radius.circular(stroke.options.size / 4),
        ),
        Paint()
          ..color = drawColor
          ..style = .stroke
          ..strokeWidth = stroke.options.size
          ..isAntiAlias = true,
      );
      return;
    }

    if (stroke.highQualityPolygon.isEmpty) return;
    canvas.drawPath(
      stroke.highQualityPath,
      Paint()
        ..color = drawColor
        ..isAntiAlias = true,
    );
  }

  @override
  State<HandwritingRecognitionDialog> createState() =>
      _HandwritingRecognitionDialogState();
}

class _HandwritingRecognitionDialogState
    extends State<HandwritingRecognitionDialog> {
  final _renderCardKey = GlobalKey();
  final _editController = TextEditingController();
  late final _client = widget.clientOverride ?? StudyAiClient();
  late final _ownsClient = widget.clientOverride == null;

  var _config = const StudyAiConfig();
  var _configLoaded = false;
  Uint8List? _previewPng;
  var _recognizing = false;
  var _capturingResult = false;
  var _replaceOriginal = true;
  var _editingSource = false;
  var _resultText = '';
  String? _error;
  String? _statusNote;
  var _runId = 0;
  var _transparentBackground = true;
  var _pasteStyle = TypesetPasteStyle.textbookSerif;

  /// Resolves a rich, opaque ink color matching the user's selected strokes so
  /// typeset paste-back blends naturally onto warm/lined paper and inverts in dark mode.
  static Color dominantInkColorFor(List<Stroke> strokes) {
    final counts = <int, int>{};
    for (final s in strokes) {
      if (s.toolId == .highlighter) continue;
      final opaque = s.color.withValues(alpha: 1.0);
      final argb = opaque.toARGB32();
      counts[argb] = (counts[argb] ?? 0) + 1;
    }
    if (counts.isEmpty) return const Color(0xFF1C1B19);
    var bestArgb = const Color(0xFF1C1B19).toARGB32();
    var bestCount = -1;
    for (final entry in counts.entries) {
      if (entry.value > bestCount) {
        bestCount = entry.value;
        bestArgb = entry.key;
      }
    }
    final candidate = Color(bestArgb);
    // Avoid near-white ink vanishing on light paper.
    if (candidate.computeLuminance() > 0.82) {
      return const Color(0xFF1C1B19);
    }
    return candidate;
  }

  ThemeData _buildTypesetTheme() {
    final ink = dominantInkColorFor(widget.strokes);
    final secondaryInk = Color.lerp(ink, const Color(0xFF6B6861), 0.35)!;
    final lineHeightRatio = widget.targetLineHeight != null
        ? (widget.targetLineHeight! / 25.0).clamp(1.42, 1.85).toDouble()
        : 1.58;
    final fontStack = _pasteStyle == .textbookSerif
        ? saberSerifFontFallbacks
        : saberSansSerifFontFallbacks;
    final primaryFont = fontStack.first;

    final base = ThemeData.light();
    return base.copyWith(
      colorScheme: ColorScheme.light(
        primary: ink,
        onSurface: ink,
        onSurfaceVariant: secondaryInk,
        surface: _transparentBackground ? Colors.transparent : Colors.white,
        surfaceContainerHigh: _transparentBackground
            ? ink.withValues(alpha: 0.04)
            : Colors.white,
        surfaceContainerHighest: ink.withValues(alpha: 0.06),
        outlineVariant: ink.withValues(alpha: 0.18),
      ),
      textTheme: base.textTheme
          .withFont(fontFamily: primaryFont, fontFamilyFallback: fontStack)
          .copyWith(
            bodyMedium: TextStyle(
              fontSize: 16,
              height: lineHeightRatio,
              color: ink,
              fontFamily: primaryFont,
              fontFamilyFallback: fontStack,
            ),
          ),
    );
  }

  bool get _canRecognizeWithVision =>
      _config.isConfigured && _config.supportsVision;

  @override
  void initState() {
    super.initState();
    if (widget.configOverride != null) {
      _config = widget.configOverride!;
      _configLoaded = true;
    }
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    if (widget.configOverride == null) {
      final loaded = await StudyAiConfigStore.load();
      if (!mounted) return;
      setState(() {
        _config = loaded;
        _configLoaded = true;
      });
    }

    Uint8List? png;
    try {
      final renderer =
          widget.strokeRendererOverride ??
          HandwritingRecognitionDialog.renderSelectedStrokesToPng;
      png = await renderer(widget.strokes);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '手写选区渲染失败：$e');
      return;
    }
    if (!mounted) return;

    setState(() {
      _previewPng = png;
      if (png == null || png.isEmpty) {
        _error = '未检测到可识别的有效手写笔迹';
      }
    });

    if (png != null && png.isNotEmpty && _canRecognizeWithVision) {
      await _startRecognition();
    }
  }

  Future<void> _startRecognition() async {
    final png = _previewPng;
    if (png == null || png.isEmpty || !_canRecognizeWithVision) return;

    _client.cancel();
    final runId = ++_runId;
    setState(() {
      _recognizing = true;
      _error = null;
      _statusNote = null;
      _resultText = '';
      _editingSource = false;
      _editController.clear();
    });

    try {
      final buffer = StringBuffer();
      await for (final chunk in _client.generate(
        config: _config,
        task: StudyTask.handwritingRecognize,
        images: [png],
      )) {
        if (!mounted || runId != _runId) return;
        buffer.write(chunk);
        setState(() {
          _resultText = buffer.toString();
        });
      }
      if (!mounted || runId != _runId) return;
      final trimmed = _resultText.trim();
      _editController.text = trimmed;
      setState(() {
        _resultText = trimmed;
        _recognizing = false;
        if (trimmed.isEmpty) {
          _error = '模型未返回识别结果，请点击重新识别或检查模型配置。';
        }
      });
    } catch (e) {
      if (!mounted || runId != _runId) return;
      setState(() {
        _recognizing = false;
        _error = '识别失败：$e';
      });
    }
  }

  Future<void> _openAiSettings() async {
    final updated = await showDialog<StudyAiConfig>(
      context: context,
      builder: (_) => StudyAiSettingsDialog(initialConfig: _config),
    );
    if (updated == null || !mounted) return;
    if (widget.configOverride == null) {
      if (updated.isConfigured) {
        await StudyAiConfigStore.save(updated);
      } else {
        await StudyAiConfigStore.clear();
      }
    }
    if (!mounted) return;
    setState(() {
      _config = updated;
      _configLoaded = true;
      _error = null;
      _statusNote = null;
    });
    if (_canRecognizeWithVision &&
        _previewPng != null &&
        _previewPng!.isNotEmpty) {
      unawaited(_startRecognition());
    }
  }

  Future<void> _copyText(String text, String label) async {
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _statusNote = label);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(duration: const Duration(seconds: 2), content: Text(label)),
    );
  }

  Future<void> _pasteAsTypesetImage() async {
    final trimmed = _resultText.trim();
    if (_capturingResult || trimmed.isEmpty) return;
    setState(() {
      _capturingResult = true;
      _error = null;
    });

    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final renderObject = _renderCardKey.currentContext?.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) {
        setState(() {
          _capturingResult = false;
          _error = '排版预览尚未就绪，请稍后重试。';
        });
        return;
      }
      final image = await renderObject.toImage(pixelRatio: 3.0);
      Uint8List? pngBytes;
      try {
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        pngBytes = byteData?.buffer.asUint8List(
          byteData.offsetInBytes,
          byteData.lengthInBytes,
        );
      } finally {
        image.dispose();
      }
      if (!mounted) return;
      if (pngBytes == null || pngBytes.isEmpty) {
        setState(() {
          _capturingResult = false;
          _error = '生成印刷体图片失败，请重试。';
        });
        return;
      }
      Navigator.of(context).pop(
        HandwritingPasteResult(
          pngBytes: pngBytes,
          replaceOriginal: _replaceOriginal,
          recognizedText: trimmed,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _capturingResult = false;
        _error = '生成印刷体图片失败：$e';
      });
    }
  }

  @override
  void dispose() {
    _runId++;
    if (_ownsClient) {
      _client.dispose();
    } else {
      _client.cancel();
    }
    _editController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final hasResult = _resultText.trim().isNotEmpty;
    final showResultArea = !_recognizing && (hasResult || _editingSource);

    return Dialog(
      insetPadding: const .symmetric(horizontal: 20, vertical: 20),
      shape: const RoundedRectangleBorder(borderRadius: .all(.circular(20))),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        child: Column(
          mainAxisSize: .min,
          children: [
            Padding(
              padding: const .fromLTRB(20, 16, 12, 12),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      borderRadius: const .all(.circular(10)),
                    ),
                    child: Icon(
                      Icons.auto_fix_high_outlined,
                      size: 18,
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Text(
                          '识别手写文字与公式',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: .w700,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          _canRecognizeWithVision
                              ? '当前模型：${_config.model}'
                              : '支持手写中英文与标准 LaTeX 公式转换',
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('handwriting-config-btn'),
                    tooltip: '配置识图接口',
                    onPressed: _recognizing ? null : _openAiSettings,
                    icon: const Icon(Icons.tune_rounded, size: 19),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: colorScheme.outlineVariant),
            Flexible(
              child: SingleChildScrollView(
                padding: const .fromLTRB(20, 16, 20, 16),
                child: Column(
                  crossAxisAlignment: .start,
                  mainAxisSize: .min,
                  children: [
                    _buildThumbnailCompareRow(colorScheme),
                    const SizedBox(height: 16),
                    if (_configLoaded && !_canRecognizeWithVision)
                      _buildVisionSetupCard(colorScheme)
                    else ...[
                      if (_recognizing) _buildStreamingArea(colorScheme),
                      if (!_recognizing && _error != null)
                        _buildErrorBox(colorScheme),
                      if (showResultArea)
                        _buildCompletedResultArea(colorScheme),
                    ],
                    if (_statusNote != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _statusNote!,
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.primary,
                          fontWeight: .w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (showResultArea) ...[
              Divider(height: 1, color: colorScheme.outlineVariant),
              Padding(
                padding: const .fromLTRB(16, 10, 18, 14),
                child: Column(
                  crossAxisAlignment: .stretch,
                  mainAxisSize: .min,
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      crossAxisAlignment: .center,
                      children: [
                        InkWell(
                          borderRadius: const .all(.circular(8)),
                          onTap: _capturingResult
                              ? null
                              : () => setState(
                                  () => _replaceOriginal = !_replaceOriginal,
                                ),
                          child: Padding(
                            padding: const .symmetric(vertical: 2),
                            child: Row(
                              mainAxisSize: .min,
                              children: [
                                Checkbox(
                                  key: const ValueKey(
                                    'handwriting-replace-checkbox',
                                  ),
                                  value: _replaceOriginal,
                                  visualDensity: .compact,
                                  onChanged: _capturingResult
                                      ? null
                                      : (value) => setState(
                                          () =>
                                              _replaceOriginal = value ?? true,
                                        ),
                                ),
                                Text(
                                  '替换原手写笔迹',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        InkWell(
                          borderRadius: const .all(.circular(8)),
                          onTap: _capturingResult
                              ? null
                              : () => setState(
                                  () => _transparentBackground =
                                      !_transparentBackground,
                                ),
                          child: Padding(
                            padding: const .symmetric(vertical: 2),
                            child: Row(
                              mainAxisSize: .min,
                              children: [
                                Checkbox(
                                  key: const ValueKey(
                                    'handwriting-transparent-checkbox',
                                  ),
                                  value: _transparentBackground,
                                  visualDensity: .compact,
                                  onChanged: _capturingResult
                                      ? null
                                      : (value) => setState(
                                          () => _transparentBackground =
                                              value ?? true,
                                        ),
                                ),
                                Text(
                                  '透明底融合纸面',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: .end,
                      crossAxisAlignment: .center,
                      children: [
                        OutlinedButton.icon(
                          key: const ValueKey('handwriting-copy-plain-btn'),
                          onPressed: _capturingResult || !hasResult
                              ? null
                              : () => _copyText(
                                  formatStudyMarkdownForPlainNote(_resultText),
                                  '已复制纯文本',
                                ),
                          icon: const Icon(Icons.copy_outlined, size: 16),
                          label: const Text('复制纯文本'),
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey('handwriting-copy-latex-btn'),
                          onPressed: _capturingResult || !hasResult
                              ? null
                              : () => _copyText(
                                  extractLatexFromRecognition(_resultText),
                                  '已复制 LaTeX 公式',
                                ),
                          icon: const Icon(Icons.functions_rounded, size: 16),
                          label: const Text('复制 LaTeX'),
                        ),
                        FilledButton.icon(
                          key: const ValueKey('handwriting-paste-btn'),
                          onPressed: _capturingResult || !hasResult
                              ? null
                              : _pasteAsTypesetImage,
                          icon: _capturingResult
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.text_format_rounded,
                                  size: 18,
                                ),
                          label: Text(
                            _capturingResult ? '生成中…' : '转为印刷体贴回',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildThumbnailCompareRow(ColorScheme colorScheme) {
    return Row(
      crossAxisAlignment: .center,
      children: [
        Container(
          width: 152,
          height: 90,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: const .all(.circular(10)),
            border: Border.all(color: colorScheme.outlineVariant),
          ),
          clipBehavior: .antiAlias,
          child: _previewPng != null
              ? Padding(
                  padding: const .all(6),
                  child: Image.memory(_previewPng!, fit: .contain),
                )
              : Center(
                  child: Column(
                    mainAxisSize: .min,
                    children: [
                      Icon(
                        Icons.draw_outlined,
                        size: 20,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '圈选手写原图',
                        style: TextStyle(
                          fontSize: 11,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: .start,
            mainAxisSize: .min,
            children: [
              Text(
                '已圈选 ${widget.strokes.length} 条手写笔迹',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: .w600,
                  color: colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '左侧为渲染后的高清手写原图，便于与下方印刷体逐字核对。',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              if (_canRecognizeWithVision &&
                  _previewPng != null &&
                  !_recognizing) ...[
                const SizedBox(height: 6),
                TextButton.icon(
                  key: const ValueKey('handwriting-retry-btn'),
                  style: TextButton.styleFrom(
                    visualDensity: .compact,
                    padding: const .symmetric(horizontal: 8, vertical: 4),
                  ),
                  onPressed: _startRecognition,
                  icon: const Icon(Icons.refresh_rounded, size: 15),
                  label: const Text('重新识别'),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildVisionSetupCard(ColorScheme colorScheme) {
    final isVisionDisabled = _config.isConfigured && !_config.supportsVision;
    return Container(
      width: double.infinity,
      padding: const .all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: const .all(.circular(kSaberCardRadius)),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: .start,
        mainAxisSize: .min,
        children: [
          Row(
            children: [
              Icon(
                Icons.visibility_outlined,
                size: 19,
                color: colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isVisionDisabled ? '当前模型未开启识图能力' : '尚未配置多模态识图接口',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: .w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '手写文字与数学公式识别需要多模态识图模型（支持通义千问 VL、Gemini、Kimi、GPT-4o 等），纯文本模型无法直接识图。配置保存后将自动开始识别。',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.5,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const ValueKey('handwriting-configure-vision-btn'),
            onPressed: _openAiSettings,
            icon: const Icon(Icons.tune_rounded, size: 17),
            label: const Text('配置识图接口'),
          ),
        ],
      ),
    );
  }

  Widget _buildStreamingArea(ColorScheme colorScheme) {
    return Container(
      width: double.infinity,
      padding: const .all(14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: const .all(.circular(kSaberCardRadius)),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: .start,
        mainAxisSize: .min,
        children: [
          Row(
            children: [
              const SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
              Text(
                '正在识别手写文字与公式…',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: .w500,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          if (_resultText.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            StudyResultView(text: _resultText),
          ],
        ],
      ),
    );
  }

  Widget _buildErrorBox(ColorScheme colorScheme) {
    return Container(
      width: double.infinity,
      padding: const .all(14),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer.withValues(alpha: 0.45),
        borderRadius: const .all(.circular(kSaberCardRadius)),
        border: Border.all(color: colorScheme.error.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: .start,
        mainAxisSize: .min,
        children: [
          Row(
            crossAxisAlignment: .start,
            children: [
              Icon(Icons.error_outline, size: 18, color: colorScheme.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _error!,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: colorScheme.error,
                  ),
                ),
              ),
            ],
          ),
          if (_canRecognizeWithVision && _previewPng != null) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _startRecognition,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('重新识别'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCompletedResultArea(ColorScheme colorScheme) {
    return Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      children: [
        Row(
          children: [
            Text(
              '印刷体排版预览',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: .w600,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 8),
            SegmentedButton<TypesetPasteStyle>(
              key: const ValueKey('handwriting-style-selector'),
              showSelectedIcon: false,
              style: const ButtonStyle(
                visualDensity: .compact,
                tapTargetSize: .shrinkWrap,
              ),
              segments: [
                for (final style in TypesetPasteStyle.values)
                  ButtonSegment<TypesetPasteStyle>(
                    value: style,
                    label: Text(
                      style.label,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
              ],
              selected: {_pasteStyle},
              onSelectionChanged: (s) {
                if (s.isEmpty) return;
                setState(() => _pasteStyle = s.first);
              },
            ),
            const Spacer(),
            TextButton.icon(
              key: const ValueKey('handwriting-toggle-edit-btn'),
              style: TextButton.styleFrom(
                visualDensity: .compact,
                padding: const .symmetric(horizontal: 8, vertical: 4),
              ),
              onPressed: () {
                setState(() {
                  _editingSource = !_editingSource;
                  if (_editingSource && _editController.text != _resultText) {
                    _editController.text = _resultText;
                  }
                });
              },
              icon: Icon(
                _editingSource ? Icons.check_rounded : Icons.edit_outlined,
                size: 15,
              ),
              label: Text(_editingSource ? '完成微调' : '微调源码'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: _transparentBackground
                ? const Color(0xFFFDFCFA)
                : Colors.white,
            borderRadius: const .all(.circular(kSaberCardRadius)),
            border: Border.all(color: colorScheme.outlineVariant),
          ),
          clipBehavior: .antiAlias,
          child: Align(
            alignment: .centerLeft,
            child: RepaintBoundary(
              key: _renderCardKey,
              child: ColoredBox(
                color: _transparentBackground
                    ? Colors.transparent
                    : Colors.white,
                child: Padding(
                  padding: const .symmetric(horizontal: 10, vertical: 6),
                  child: Theme(
                    data: _buildTypesetTheme(),
                    child: StudyResultView(text: _resultText),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_editingSource) ...[
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('handwriting-source-field'),
            controller: _editController,
            minLines: 2,
            maxLines: 5,
            onChanged: (value) => setState(() => _resultText = value),
            style: const TextStyle(fontSize: 13, height: 1.45),
            decoration: const InputDecoration(
              isDense: true,
              labelText: '编辑识别文本 / LaTeX 源码（上方实时同步预览）',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ],
    );
  }
}
