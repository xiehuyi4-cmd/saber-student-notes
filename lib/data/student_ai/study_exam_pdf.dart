import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:saber/data/student_ai/study_review_store.dart';

/// Builds a printable A4 PDF exam sheet from filtered mistake review cards,
/// supporting both "Questions only (with blank answer space)" and
/// "Questions + solutions" modes with guaranteed Chinese glyph rendering.
abstract class StudyExamPdf {
  // Flatten the cover into the pixels, so copying the PDF image cannot reveal
  // an answer underneath a decorative rectangle.
  static Future<Uint8List> _conceal(Uint8List bytes, List<Rect> masks) async {
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      final original = (await codec.getNextFrame()).image;
      try {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder)..drawImage(original, Offset.zero, Paint());
        final w = original.width;
        final h = original.height;
        final fill = Paint()..color = const Color(0xFFE1EBE6);
        for (final r in masks) {
          canvas.drawRect(Rect.fromLTRB(r.left * w, r.top * h, r.right * w, r.bottom * h), fill);
        }
        final picture = recorder.endRecording();
        try {
          final masked = await picture.toImage(w, h);
          try {
            final png = await masked.toByteData(format: ui.ImageByteFormat.png);
            return png!.buffer.asUint8List();
          } finally {
            masked.dispose();
          }
        } finally {
          picture.dispose();
        }
      } finally {
        original.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  static const _ttfCjkCandidates = <String>[
    '/system/fonts/MiSans-Regular.ttf',
    '/system/fonts/DroidSansFallbackFull.ttf',
    '/system/fonts/DroidSansFallback.ttf',
    '/system/fonts/NotoSansSC-Regular.ttf',
    '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttf',
    '/usr/share/fonts/truetype/droid/DroidSansFallbackFull.ttf',
  ];

  static Future<pw.Font?> _tryLoadSystemTtfCjkFont() async {
    for (final path in _ttfCjkCandidates) {
      try {
        final file = File(path);
        if (!file.existsSync()) continue;
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty) continue;
        return pw.Font.ttf(ByteData.sublistView(bytes));
      } catch (_) {
        // Try next candidate if unreadable or unsupported font table.
      }
    }
    return null;
  }

  /// Renders a Chinese/Unicode text paragraph into a crisp 2x PNG image using
  /// Flutter's native text engine so exported PDFs never suffer missing CJK
  /// glyphs even on devices whose system CJK fonts are `.ttc` collections.
  static Future<({Uint8List png, double logicalWidth, double logicalHeight})>
      _renderTextToPng(
    String text, {
    required double maxWidth,
    required double fontSize,
    bool bold = false,
    Color color = const Color(0xFF1A1A1A),
  }) async {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: bold ? .w700 : .w400,
          color: color,
          height: 1.4,
        ),
      ),
      textDirection: .ltr,
    )..layout(maxWidth: maxWidth);

    final logicalW = painter.width.clamp(1.0, maxWidth);
    final logicalH = painter.height.clamp(fontSize, 2400.0);
    const scale = 2.0;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(scale, scale);
    painter.paint(canvas, Offset.zero);
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      (logicalW * scale).ceil(),
      (logicalH * scale).ceil(),
    );
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    painter.dispose();

    return (
      png: byteData!.buffer.asUint8List(),
      logicalWidth: logicalW,
      logicalHeight: logicalH,
    );
  }

  static Future<pw.Widget> _textBlock(
    String text, {
    required pw.Font? vectorFont,
    required double maxWidth,
    required double fontSize,
    bool bold = false,
    PdfColor pdfColor = PdfColors.black,
    Color uiColor = const Color(0xFF1A1A1A),
  }) async {
    if (vectorFont != null) {
      return pw.Text(
        text,
        style: pw.TextStyle(
          font: vectorFont,
          fontSize: fontSize,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: pdfColor,
          lineSpacing: 3,
        ),
      );
    }
    final rendered = await _renderTextToPng(
      text,
      maxWidth: maxWidth,
      fontSize: fontSize,
      bold: bold,
      color: uiColor,
    );
    return pw.Align(
      alignment: pw.Alignment.centerLeft,
      child: pw.Image(
        pw.MemoryImage(rendered.png),
        width: rendered.logicalWidth,
        height: rendered.logicalHeight,
      ),
    );
  }

  static Future<Uint8List> generatePdf({
    required List<StudyReviewItem> items,
    required String title,
    required bool includeSolutions,
    double answerSpaceHeight = 110,
  }) async {
    if (items.isEmpty) {
      throw ArgumentError('当前没有可导出的错题卡片');
    }

    final cjkFont = await _tryLoadSystemTtfCjkFont();
    final pdf = pw.Document(
      theme: cjkFont != null
          ? pw.ThemeData.withFont(base: cjkFont, bold: cjkFont)
          : null,
    );

    const contentWidth = 515.0; // A4 (595pt) minus 40pt left/right margins.
    final now = DateTime.now();
    String pad(int n) => n.toString().padLeft(2, '0');
    final modeLabel = includeSolutions ? '含解析复盘卷' : '纯题练习卷（留答题空行）';
    final subtitle =
        '$modeLabel  ·  共 ${items.length} 题  ·  ${now.year}-${pad(now.month)}-${pad(now.day)}';

    final widgets = <pw.Widget>[
      await _textBlock(
        title,
        vectorFont: cjkFont,
        maxWidth: contentWidth,
        fontSize: 18,
        bold: true,
      ),
      pw.SizedBox(height: 4),
      await _textBlock(
        subtitle,
        vectorFont: cjkFont,
        maxWidth: contentWidth,
        fontSize: 10.5,
        pdfColor: PdfColors.grey700,
        uiColor: const Color(0xFF555555),
      ),
      pw.SizedBox(height: 8),
      pw.Divider(color: PdfColors.grey400, thickness: 0.8),
      pw.SizedBox(height: 10),
    ];

    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final headerParts = <String>[
        '第 ${i + 1} 题',
        if (item.subject.isNotEmpty) item.subject,
        item.mastery.label,
        if (item.tags.isNotEmpty) item.tags.join(' / '),
      ];

      widgets.add(
        await _textBlock(
          headerParts.join('  ·  '),
          vectorFont: cjkFont,
          maxWidth: contentWidth,
          fontSize: 12,
          bold: true,
          pdfColor: PdfColors.indigo900,
          uiColor: const Color(0xFF1A237E),
        ),
      );
      widgets.add(pw.SizedBox(height: 6));

      if (item.imagePath != null && File(item.imagePath!).existsSync()) {
        try {
          final raw = await File(item.imagePath!).readAsBytes();
          final imgBytes = includeSolutions || item.masks.isEmpty
              ? raw : await _conceal(raw, item.masks);
          if (imgBytes.isNotEmpty) {
            widgets.add(
              pw.Container(
                padding: const pw.EdgeInsets.all(6),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300, width: 0.6),
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.ConstrainedBox(
                  constraints: const pw.BoxConstraints(
                    maxWidth: contentWidth - 16,
                    maxHeight: 280,
                  ),
                  child: pw.Image(
                    pw.MemoryImage(imgBytes),
                    fit: pw.BoxFit.contain,
                  ),
                ),
              ),
            );
            widgets.add(pw.SizedBox(height: 8));
          }
        } catch (_) {
          if (!includeSolutions && item.masks.isNotEmpty) rethrow;
          // Skip unreadable image file without aborting exam export.
        }
      }

      if (includeSolutions) {
        final solutionBuf = StringBuffer();
        if (item.userNote.trim().isNotEmpty) {
          solutionBuf.writeln('【自注 / 错因】${item.userNote.trim()}');
        }
        if (item.aiResult.trim().isNotEmpty) {
          solutionBuf.writeln('【解析】${item.aiResult.trim()}');
        }
        final solutionText = solutionBuf.toString().trim();
        if (solutionText.isNotEmpty) {
          widgets.add(
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                color: PdfColors.grey100,
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: await _textBlock(
                solutionText,
                vectorFont: cjkFont,
                maxWidth: contentWidth - 16,
                fontSize: 10.5,
              ),
            ),
          );
          widgets.add(pw.SizedBox(height: 12));
        }
      } else {
        // Leave ruled blank answering area for closed-book practice.
        widgets.add(
          pw.Container(
            width: double.infinity,
            height: answerSpaceHeight,
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
              borderRadius: pw.BorderRadius.circular(4),
            ),
          ),
        );
        widgets.add(pw.SizedBox(height: 14));
      }
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(40),
        build: (_) => widgets,
      ),
    );

    return pdf.save();
  }
}
