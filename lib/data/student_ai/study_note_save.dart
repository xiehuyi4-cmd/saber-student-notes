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

/// Save a new note without modifying the source note.
Future<String> saveStudyNote({
  required String input,
  required String result,
  Uint8List? sourceImage,
}) async {
  if (result.trim().isEmpty) throw ArgumentError('没有可保存的整理结果');
  const folder = '/学习整理';
  await FileManager.createFolder(folder);
  final now = DateTime.now();
  String pad(int n) => n.toString().padLeft(2, '0');
  final stamp = '${now.year}-${pad(now.month)}-${pad(now.day)} '
      '${pad(now.hour)}${pad(now.minute)}${pad(now.second)}';
  final path = await FileManager.suffixFilePathToMakeItUnique('$folder/学习整理 $stamp');
  final core = await EditorCoreInfo.loadFromFilePath(path);
  try {
    if (sourceImage != null && sourceImage.isNotEmpty) {
      final decoded = await decodeImageFromList(sourceImage);
      final width = decoded.width.toDouble();
      final height = decoded.height.toDouble();
      decoded.dispose();
      final page = EditorPage();
      final scale = math.min((page.size.width - 40) / width, (page.size.height - 40) / height);
      page.images.add(PngEditorImage(
        id: core.nextImageId++, assetCache: core.assetCache,
        extension: '.png', imageProvider: MemoryImage(sourceImage),
        pageIndex: 0, pageSize: page.size, onMoveImage: null,
        onDeleteImage: null, onMiscChange: null, newImage: false,
        srcRect: ui.Rect.fromLTWH(0, 0, width, height),
        dstRect: ui.Rect.fromLTWH(20, 20, width * scale, height * scale),
        naturalSize: ui.Size(width, height),
      ));
      core.pages.add(page);
    }
    final content = '学习资料（请核对）\n$input\n\n整理结果（由模型生成，请核对）\n$result';
    for (final part in splitStudySource(content, maxRunes: 400)) {
      final page = EditorPage();
      page.quill.controller.document.insert(0, part);
      core.pages.add(page);
    }
    final (bson, assets) = core.saveToBinary(currentPageIndex: 0);
    final filename = '$path${Editor.extension}';
    // Write assets first, then the note, so it never points to absent assets.
    for (var i = 0; i < assets.length; i++) {
      await FileManager.writeFile('$filename.$i', await assets.getBytes(i), awaitWrite: true);
    }
    await FileManager.writeFile(filename, bson, awaitWrite: true);
    return path;
  } finally {
    core.dispose();
  }
}
