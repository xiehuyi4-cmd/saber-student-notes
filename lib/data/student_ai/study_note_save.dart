import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/student_ai/study_prompts.dart';
import 'package:saber/pages/editor/editor.dart';

String _sanitizePathSegment(String value) => value
    .trim()
    .replaceAll(RegExp(r'[\\/:*?"<>|\p{Cntrl}]', unicode: true), '_')
    .replaceAll(RegExp(r'\s+'), ' ');

/// Save a new study/mistake note without modifying any source note.
/// Works 100% offline even without AI-generated [result].
Future<String> saveStudyNote({
  required String input,
  String result = '',
  Uint8List? sourceImage,
  List<Uint8List> extraImages = const [],
  String category = '学习整理',
  String subject = '',
  List<String> tags = const [],
  String? sourceReference,
}) async {
  final allImages = <Uint8List>[
    if (sourceImage != null && sourceImage.isNotEmpty) sourceImage,
    for (final img in extraImages)
      if (img.isNotEmpty) img,
  ];
  if (allImages.isEmpty && input.trim().isEmpty && result.trim().isEmpty) {
    throw ArgumentError('没有可保存的图片或文字内容');
  }

  final safeCategory = _sanitizePathSegment(category).isEmpty
      ? '学习整理'
      : _sanitizePathSegment(category);
  final safeSubject = _sanitizePathSegment(subject);
  final folder = safeSubject.isEmpty
      ? '/$safeCategory'
      : '/$safeCategory/$safeSubject';
  await FileManager.createFolder(folder);

  final now = DateTime.now();
  String pad(int n) => n.toString().padLeft(2, '0');
  final stamp = '${now.year}-${pad(now.month)}-${pad(now.day)} '
      '${pad(now.hour)}${pad(now.minute)}${pad(now.second)}';
  final titlePrefix = safeSubject.isEmpty ? safeCategory : '$safeSubject-$safeCategory';
  final path = await FileManager.suffixFilePathToMakeItUnique(
    '$folder/$titlePrefix $stamp',
  );

  final core = await EditorCoreInfo.loadFromFilePath(path);
  try {
    for (var i = 0; i < allImages.length; i++) {
      final bytes = allImages[i];
      final decoded = await decodeImageFromList(bytes);
      final width = decoded.width.toDouble();
      final height = decoded.height.toDouble();
      decoded.dispose();
      final page = EditorPage();
      final scale = math.min(
        (page.size.width - 40) / width,
        (page.size.height - 40) / height,
      );
      page.images.add(
        PngEditorImage(
          id: core.nextImageId++,
          assetCache: core.assetCache,
          extension: '.png',
          imageProvider: MemoryImage(bytes),
          pageIndex: i,
          pageSize: page.size,
          onMoveImage: null,
          onDeleteImage: null,
          onMiscChange: null,
          newImage: false,
          srcRect: ui.Rect.fromLTWH(0, 0, width, height),
          dstRect: ui.Rect.fromLTWH(20, 20, width * scale, height * scale),
          naturalSize: ui.Size(width, height),
        ),
      );
      core.pages.add(page);
    }

    final sections = <String>[
      if (sourceReference != null && sourceReference.trim().isNotEmpty)
        '来源：${sourceReference.trim()}',
      if (safeSubject.isNotEmpty || tags.isNotEmpty)
        [
          if (safeSubject.isNotEmpty) '学科：$safeSubject',
          if (tags.isNotEmpty) '标签：${tags.join('、')}',
        ].join('  |  '),
      if (input.trim().isNotEmpty) '原题与自注\n${input.trim()}',
      if (result.trim().isNotEmpty) 'AI 解析 / 总结（供参考，请核对）\n${result.trim()}',
    ];
    final content = sections.join('\n\n');
    if (content.isNotEmpty) {
      for (final part in splitStudySource(content, maxRunes: 400)) {
        final page = EditorPage();
        page.quill.controller.document.insert(0, part);
        core.pages.add(page);
      }
    }

    final (bson, assets) = core.saveToBinary(currentPageIndex: 0);
    final filename = '$path${Editor.extension}';
    // Write assets first, then the note, so it never points to absent assets.
    for (var i = 0; i < assets.length; i++) {
      await FileManager.writeFile(
        '$filename.$i',
        await assets.getBytes(i),
        awaitWrite: true,
      );
    }
    await FileManager.writeFile(filename, bson, awaitWrite: true);
    return path;
  } finally {
    core.dispose();
  }
}
