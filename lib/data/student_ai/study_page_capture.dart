import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/editor_exporter.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/pages/editor/editor.dart';

/// Wait for note image/PDF assets before rasterizing the handwritten page.
Future<Uint8List> captureStudyPageImage(
  EditorCoreInfo core,
  int pageIndex,
  BuildContext context, {
  double maxDimension = 1600,
}) async {
  final page = core.pages[pageIndex];
  final images = [?page.backgroundImage, ...page.images];
  final initiallyUnloaded = images.where((image) => !image.loadedIn).toList();
  try {
    for (final image in images) {
      // The first loadIn may start firstLoad without waiting; the second waits
      // for that same operation, including PDF document and page loading.
      await image.loadIn().timeout(const Duration(seconds: 30));
      await image.loadIn().timeout(const Duration(seconds: 30));
      if (!context.mounted) throw StateError('页面已关闭');
      await image.precache(context).timeout(const Duration(seconds: 30));
    }
    final ratio = (maxDimension / page.size.longestSide).clamp(0.1, 2.0);
    final image = await EditorExporter.screenshotPage(
      coreInfo: core,
      pageIndex: pageIndex,
      rasterizeAllStrokes: true,
      pixelRatio: ratio,
    );
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('页面截图编码失败');
      return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    for (final image in initiallyUnloaded) {
      unawaited(image.loadOut());
    }
  }
}

/// Read saved notes whose file modification dates fall in [range].
/// Note: dates reflect file last-modified time, not individual stroke timestamps.
Stream<({String reference, Uint8List image})> captureStudyNotesInDateRange(
  DateTimeRange range,
  BuildContext context, {
  double maxDimension = 1600,
}) async* {
  final paths = await FileManager.getAllFiles(includeExtensions: true);
  final endExclusive = DateTime(range.end.year, range.end.month, range.end.day + 1);
  for (final path in paths) {
    final extension = path.endsWith(Editor.extension)
        ? Editor.extension
        : path.endsWith(Editor.extensionOldJson)
            ? Editor.extensionOldJson
            : null;
    if (extension == null) continue;
    final notePath = path.substring(0, path.length - extension.length);
    if (Editor.isReservedPath(notePath)) continue;
    if (extension == Editor.extensionOldJson &&
        FileManager.doesFileExist(notePath + Editor.extension)) {
      continue;
    }
    final modified = FileManager.lastModified(path);
    if (modified.isBefore(range.start) || !modified.isBefore(endExclusive)) {
      continue;
    }
    final info = await EditorCoreInfo.loadFromFilePath(notePath);
    try {
      for (var index = 0; index < info.pages.length; index++) {
        if (!context.mounted) return;
        final image = await captureStudyPageImage(
          info,
          index,
          context,
          maxDimension: maxDimension,
        );
        yield (reference: '$notePath · 第 ${index + 1} 页', image: image);
      }
    } finally {
      info.dispose();
    }
  }
}
