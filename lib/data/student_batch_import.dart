import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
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
        pageSizes = [
          for (final page in pdfDoc.pages) Size(page.width, page.height),
        ];
        if (pdfDoc.pages.isNotEmpty) {
          try {
            final firstPage = pdfDoc.pages.first;
            final aspect = firstPage.height / firstPage.width;
            const thumbWidth = 360;
            final thumbHeight = (thumbWidth * aspect).round().clamp(120, 520);
            final rendered = await firstPage.render(
              width: thumbWidth,
              height: thumbHeight,
            );
            if (rendered != null) {
              try {
                final decoded = im.Image.fromBytes(
                  width: rendered.width,
                  height: rendered.height,
                  bytes: rendered.pixels.buffer,
                  bytesOffset: rendered.pixels.offsetInBytes,
                  numChannels: 4,
                  order: im.ChannelOrder.bgra,
                );
                coverPng = Uint8List.fromList(im.encodePng(decoded));
              } finally {
                rendered.dispose();
              }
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
