import 'dart:async';
import 'dart:typed_data';

import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/pdf_font_fallback.dart';

class PdfDocumentCache {
  final Map<String, FutureOr<PdfDocument>> _cache = {};

  /// Loads a PDF document from [filePath].
  /// If the bytes are provided, they are used instead of reading from disk.
  FutureOr<PdfDocument> load(String filePath, {Uint8List? pdfBytes}) {
    return _cache[filePath] ??= _loadCacheMiss(filePath, pdfBytes: pdfBytes);
  }

  Future<PdfDocument> _loadCacheMiss(
    String filePath, {
    Uint8List? pdfBytes,
  }) async {
    // 首次打开 PDF 前确保中文字体回退已配置，否则非嵌入中文字体无法显示。
    await configurePdfFontFallback();
    final document = await (pdfBytes == null
        ? PdfDocument.openFile(filePath, useProgressiveLoading: true)
        : PdfDocument.openData(
            pdfBytes,
            useProgressiveLoading: true,
            sourceName: filePath,
          ));
    attachPdfMissingFontFallback(document);
    _cache[filePath] = document;
    return document;
  }

  void dispose() {
    for (final documentFuture in _cache.values) {
      Future.value(documentFuture).then((document) => document.dispose());
    }
    _cache.clear();
  }
}
