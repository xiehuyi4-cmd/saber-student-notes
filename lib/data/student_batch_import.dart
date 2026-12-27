import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/pdf_font_fallback.dart';
import 'package:saber/pages/editor/editor.dart';

class BatchImportItem {
  const new({
    required this.name,
    this.path,
    this.readBytes,
  });

  final String name;
  final String? path;
  final Future<Uint8List> Function()? readBytes;
}

class BatchImportResult {
  const new({
    required this.importedPaths,
    required this.skippedNames,
    required this.failedNames,
  });

  final List<String> importedPaths;
  final List<String> skippedNames;
  final List<String> failedNames;

  int get importedCount => importedPaths.length;
  int get skippedCount => skippedNames.length;
  int get failedCount => failedNames.length;

  String summaryMessage() {
    final parts = <String>[];
    if (importedCount > 0) parts.add('已批量导入 $importedCount 个文件');
    if (skippedCount > 0) parts.add('跳过 $skippedCount 个不支持格式');
    if (failedCount > 0) parts.add('$failedCount 个导入失败');
    if (parts.isEmpty) return '没有可导入的文件';
    return parts.join('，');
  }
}

/// Multi-file batch importer supporting `.sbn`, `.sbn2`, `.sba`, and `.pdf`.
abstract class StudentBatchImport {
  static final log = Logger('StudentBatchImport');
  static const legacyCroppedThumbWidth = 360;
  static final _attemptedThumbRepairs = <String>{};

  /// Computes an aspect-preserving thumbnail size inside [maxWidth] × [maxHeight]
  /// so PDF page covers fit completely without cropping or stretching.
  static ({int width, int height}) computeThumbnailSize(
    Size pageSize, {
    int maxWidth = 540,
    int maxHeight = 960,
  }) {
    final w = pageSize.width;
    final h = pageSize.height;
    if (w <= 0 || h <= 0 || !w.isFinite || !h.isFinite) {
      return (width: maxWidth, height: (maxWidth * 1.414).round());
    }
    final scale = math.min(maxWidth / w, maxHeight / h);
    return (
      width: (w * scale).round().clamp(120, maxWidth),
      height: (h * scale).round().clamp(120, maxHeight),
    );
  }

  /// Detects legacy `360px`-wide cropped PDF covers written prior to v1.38.0-1610000
  /// by inspecting the PNG IHDR width field (bytes 16..19).
  static bool isLegacyCroppedPdfThumbnailPng(Uint8List bytes) {
    if (bytes.length < 24) return false;
    // PNG signature: 89 50 4E 47 0D 0A 1A 0A + IHDR chunk tag at bytes 12..15.
    if (bytes[0] != 0x89 ||
        bytes[1] != 0x50 ||
        bytes[2] != 0x4E ||
        bytes[3] != 0x47 ||
        bytes[12] != 0x49 ||
        bytes[13] != 0x48 ||
        bytes[14] != 0x44 ||
        bytes[15] != 0x52) {
      return false;
    }
    final width =
        (bytes[16] << 24) |
        (bytes[17] << 16) |
        (bytes[18] << 8) |
        bytes[19];
    return width == legacyCroppedThumbWidth;
  }

  static bool isLegacyCroppedPdfThumbnailFile(File file) {
    RandomAccessFile? raf;
    try {
      if (!file.existsSync()) return false;
      raf = file.openSync();
      final header = Uint8List(24);
      final read = raf.readIntoSync(header);
      if (read < 24) return false;
      return isLegacyCroppedPdfThumbnailPng(header);
    } catch (_) {
      return false;
    } finally {
      try {
        raf?.closeSync();
      } catch (_) {}
    }
  }

  static bool _fileStartsWithPdfMagic(File file) {
    RandomAccessFile? raf;
    try {
      if (!file.existsSync()) return false;
      raf = file.openSync();
      final header = Uint8List(5);
      final read = raf.readIntoSync(header);
      return read == 5 &&
          header[0] == 0x25 && // %
          header[1] == 0x50 && // P
          header[2] == 0x44 && // D
          header[3] == 0x46 && // F
          header[4] == 0x2D; // -
    } catch (_) {
      return false;
    } finally {
      try {
        raf?.closeSync();
      } catch (_) {}
    }
  }

  static Future<Uint8List?> _renderPdfCoverPng(PdfPage firstPage) async {
    await firstPage.ensureLoaded();
    final thumbSize = computeThumbnailSize(
      Size(firstPage.width, firstPage.height),
    );
    final rendered = await firstPage.render(
      x: 0,
      y: 0,
      width: thumbSize.width,
      height: thumbSize.height,
      fullWidth: thumbSize.width.toDouble(),
      fullHeight: thumbSize.height.toDouble(),
      backgroundColor: 0xFFFFFFFF,
    );
    if (rendered == null) return null;
    try {
      final decoded = im.Image.fromBytes(
        width: rendered.width,
        height: rendered.height,
        bytes: rendered.pixels.buffer,
        bytesOffset: rendered.pixels.offsetInBytes,
        numChannels: 4,
        order: im.ChannelOrder.bgra,
      );
      return Uint8List.fromList(im.encodePng(decoded));
    } finally {
      rendered.dispose();
    }
  }

  /// Auto-heals an existing legacy `360px` cropped `.sbn2.p` cover directly from
  /// its `.sbn2.0` PDF asset so previously imported PDFs display uncropped on Home.
  static Future<bool> repairLegacyPdfThumbnail(String notePath) async {
    if (!Editor.canRasterPdf) return false;
    if (!_attemptedThumbRepairs.add(notePath)) return false;
    final fullPath = '$notePath${Editor.extension}';
    final thumbFile = FileManager.getFile('$fullPath.p');
    if (!isLegacyCroppedPdfThumbnailFile(thumbFile)) return false;
    final pdfAssetFile = FileManager.getFile('$fullPath.0');
    if (!_fileStartsWithPdfMagic(pdfAssetFile)) return false;

    PdfDocument? doc;
    try {
      await configurePdfFontFallback();
      doc = await PdfDocument.openFile(
        pdfAssetFile.path,
        useProgressiveLoading: true,
      );
      attachPdfMissingFontFallback(doc);
      if (doc.pages.isEmpty) return false;
      final firstPage = doc.pages.first;
      var coverPng = await _renderPdfCoverPng(firstPage);
      if (await waitForPendingPdfFontRegistrations()) {
        coverPng = await _renderPdfCoverPng(firstPage) ?? coverPng;
      }
      if (coverPng == null || coverPng.isEmpty) return false;
      await FileManager.writeFile('$fullPath.p', coverPng, awaitWrite: true);
      return true;
    } catch (e) {
      log.fine('Legacy PDF thumbnail repair skipped for $notePath: $e');
      return false;
    } finally {
      await doc?.dispose();
    }
  }

  static String normalizeParentDir(String? parentDir) {
    if (parentDir == null || parentDir.trim().isEmpty) return '/';
    var value = parentDir.trim().replaceAll('\\', '/');
    if (!value.startsWith('/')) value = '/$value';
    if (!value.endsWith('/')) value = '$value/';
    return value;
  }

  static String extensionOf({required String name, String? path}) {
    final fromName = p.extension(name).toLowerCase();
    if (fromName.isNotEmpty) return fromName;
    if (path != null && path.isNotEmpty) {
      return p.extension(path).toLowerCase();
    }
    return '';
  }

  static String sanitizeBaseName(String raw) {
    final cleaned = raw
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F\x7F]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
      return '导入笔记';
    }
    return cleaned;
  }

  static bool isSaberNoteExtension(String ext) =>
      ext == '.sbn' || ext == '.sbn2' || ext == '.sba';

  /// Materializes a [BatchImportItem] to a readable local path if [item.path]
  /// is null, returning whether the caller owns (and may delete) the temp file.
  static Future<({String path, bool isTemp})?> resolveLocalPath(
    BatchImportItem item,
  ) async {
    if (item.path != null && item.path!.isNotEmpty) {
      return (path: item.path!, isTemp: false);
    }
    final reader = item.readBytes;
    if (reader == null) return null;
    final bytes = await reader();
    if (bytes.isEmpty) return null;
    final tempRoot = await getTemporaryDirectory();
    final tempDir = Directory(
      p.join(
        tempRoot.path,
        'saber_import_${DateTime.now().microsecondsSinceEpoch}',
      ),
    );
    await tempDir.create(recursive: true);
    final safeName = sanitizeBaseName(
      p.basenameWithoutExtension(item.name),
    );
    final ext = extensionOf(name: item.name, path: item.path);
    final tempFile = File(p.join(tempDir.path, '$safeName$ext'));
    await tempFile.writeAsBytes(bytes, flush: true);
    return (path: tempFile.path, isTemp: true);
  }

  /// Headlessly converts a PDF file into a saved `.sbn2` note + `.sbn2.0` PDF
  /// asset without pushing an Editor route, releasing PDFium handles immediately.
  /// Also renders page 1 into a `.sbn2.p` cover thumbnail when available.
  static Future<String?> importPdfAsNote({
    required String pdfPath,
    required String parentDir,
    required String displayName,
    Future<List<Size>> Function(String path)? loadPdfPageSizes,
    Future<Uint8List?> Function(String path)? renderCoverThumbnail,
  }) async {
    if (loadPdfPageSizes == null && !Editor.canRasterPdf) return null;

    final normalizedParent = normalizeParentDir(parentDir);
    final rawBase = p.basenameWithoutExtension(
      displayName.isNotEmpty ? displayName : p.basename(pdfPath),
    );
    final safeBase = sanitizeBaseName(rawBase);
    final sbnFilePath = await FileManager.suffixFilePathToMakeItUnique(
      '$normalizedParent$safeBase',
    );

    final core = await EditorCoreInfo.loadFromFilePath(sbnFilePath);
    try {
      final List<Size> pageSizes;
      Uint8List? coverPng;
      if (loadPdfPageSizes != null) {
        pageSizes = await loadPdfPageSizes(pdfPath);
        if (renderCoverThumbnail != null) {
          coverPng = await renderCoverThumbnail(pdfPath);
        }
      } else {
        final pdfDoc = await core.assetCache.pdfDocumentCache.load(pdfPath);
        await pdfDoc.loadPagesProgressively<void>();
        pageSizes = [
          for (final page in pdfDoc.pages) Size(page.width, page.height),
        ];
        if (pdfDoc.pages.isNotEmpty) {
          try {
            final firstPage = pdfDoc.pages.first;
            coverPng = await _renderPdfCoverPng(firstPage);
            if (await waitForPendingPdfFontRegistrations()) {
              coverPng = await _renderPdfCoverPng(firstPage) ?? coverPng;
            }
          } catch (e) {
            log.fine('Cover thumbnail skipped for $displayName: $e');
          }
        }
      }
      if (pageSizes.isEmpty) return null;

      core.pages.clear();
      final pdfFile = File(pdfPath);
      for (var i = 0; i < pageSizes.length; i++) {
        final naturalSize = pageSizes[i];
        final pageSize = EditorPage.normalizePageSize(
          naturalSize.width,
          naturalSize.height,
        );
        core.pages.add(
          EditorPage(
            size: pageSize,
            backgroundImage: PdfEditorImage(
              id: core.nextImageId++,
              assetCache: core.assetCache,
              pdfBytes: null,
              pdfFile: pdfFile,
              pdfPage: i,
              pageIndex: i,
              pageSize: pageSize,
              naturalSize: naturalSize,
              dstRect: Offset.zero & pageSize,
              onMoveImage: null,
              onDeleteImage: null,
              onMiscChange: null,
              onLoad: null,
              newImage: false,
            ),
          ),
        );
      }
      // Keep Saber's trailing blank page convention for smooth writing after PDF.
      core.pages.add(EditorPage());

      final fullPath = sbnFilePath + Editor.extension;
      final (bson, assets) = core.saveToBinary(currentPageIndex: 0);
      await Future.wait([
        FileManager.writeFile(fullPath, bson, awaitWrite: true),
        if (coverPng != null && coverPng.isNotEmpty)
          FileManager.writeFile('$fullPath.p', coverPng, awaitWrite: true),
        for (var i = 0; i < assets.length; i++)
          assets.getBytes(i).then(
            (bytes) => FileManager.writeFile(
              '$fullPath.$i',
              bytes,
              awaitWrite: true,
            ),
          ),
      ]);
      return sbnFilePath;
    } finally {
      core.dispose();
    }
  }

  /// Imports multiple files sequentially into [parentDir].
  static Future<BatchImportResult> importFiles(
    List<BatchImportItem> items, {
    String? parentDir,
    void Function(int current, int total, String fileName)? onProgress,
    Future<List<Size>> Function(String path)? loadPdfPageSizes,
    Future<Uint8List?> Function(String path)? renderCoverThumbnail,
  }) async {
    final normalizedParent = normalizeParentDir(parentDir);
    final imported = <String>[];
    final skipped = <String>[];
    final failed = <String>[];

    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      onProgress?.call(i + 1, items.length, item.name);

      final ext = extensionOf(name: item.name, path: item.path);
      final isNote = isSaberNoteExtension(ext);
      final isPdf = ext == '.pdf';
      if (!isNote && !isPdf) {
        skipped.add(item.name);
        continue;
      }
      if (isPdf && loadPdfPageSizes == null && !Editor.canRasterPdf) {
        skipped.add(item.name);
        continue;
      }

      ({String path, bool isTemp})? resolved;
      try {
        resolved = await resolveLocalPath(item);
        if (resolved == null) {
          failed.add(item.name);
          continue;
        }
        String? importedPath;
        if (isNote) {
          importedPath = await FileManager.importFile(
            resolved.path,
            normalizedParent,
            extension: ext,
            awaitWrite: true,
          );
        } else {
          importedPath = await importPdfAsNote(
            pdfPath: resolved.path,
            parentDir: normalizedParent,
            displayName: item.name,
            loadPdfPageSizes: loadPdfPageSizes,
            renderCoverThumbnail: renderCoverThumbnail,
          );
        }
        if (importedPath != null) {
          imported.add(importedPath);
        } else {
          failed.add(item.name);
        }
      } catch (e, st) {
        log.warning('Failed to batch import ${item.name}: $e', e, st);
        failed.add(item.name);
      } finally {
        if (resolved != null && resolved.isTemp) {
          try {
            await File(resolved.path).parent.delete(recursive: true);
          } catch (_) {
            // Best-effort cleanup of temp import copy.
          }
        }
      }
    }

    return BatchImportResult(
      importedPaths: imported,
      skippedNames: skipped,
      failedNames: failed,
    );
  }
}
