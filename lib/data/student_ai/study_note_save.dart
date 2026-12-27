import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/student_ai/study_prompts.dart';
import 'package:saber/data/student_ai/study_review_store.dart';
import 'package:saber/pages/editor/editor.dart';

String sanitizeStudyPathSegment(String value) => value
    .trim()
    .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F\x7F]'), '_')
    .replaceAll(RegExp(r'\s+'), ' ');

/// Lists existing study notebooks under `/<category>` (including subfolders).
Future<List<String>> listStudyNotebooks(String category) async {
  final safeCategory = sanitizeStudyPathSegment(category);
  if (safeCategory.isEmpty) return const [];
  final prefix = '/$safeCategory/';
  final all = await FileManager.getAllFiles();
  return all
      .where((p) => p.startsWith(prefix) && !Editor.isReservedPath(p))
      .toSet()
      .toList()
    ..sort();
}

/// Default collection notebook path, e.g. `/错题本/数学错题集`.
String defaultStudyCollectionPath({
  required String category,
  required String subject,
}) {
  final safeCategory = sanitizeStudyPathSegment(category).isEmpty
      ? '错题本'
      : sanitizeStudyPathSegment(category);
  final safeSubject = sanitizeStudyPathSegment(subject);
  final suffix = safeCategory == '知识点' ? '知识点本' : '错题集';
  final name = safeSubject.isEmpty ? '默认$suffix' : '$safeSubject$suffix';
  return '/$safeCategory/$name';
}

/// Save to a new study note OR append cleanly to an existing notebook ([targetNotebookPath]).
/// Source notes are never modified. Question image(s) and solution text are kept
/// on separate pages so students can review questions without spoiling answers.
Future<String> saveStudyNote({
  required String input,
  String result = '',
  Uint8List? sourceImage,
  List<Uint8List> extraImages = const [],
  String category = '学习整理',
  String subject = '',
  List<String> tags = const [],
  String? sourceReference,
  String? sourceRegion,
  String? targetNotebookPath,
  StudyMastery mastery = StudyMastery.needsReview,
  bool recordForReview = true,
}) async {
  final allImages = <Uint8List>[
    if (sourceImage != null && sourceImage.isNotEmpty) sourceImage,
    for (final img in extraImages)
      if (img.isNotEmpty) img,
  ];
  if (allImages.isEmpty && input.trim().isEmpty && result.trim().isEmpty) {
    throw ArgumentError('没有可保存的图片或文字内容');
  }

  final safeCategory = sanitizeStudyPathSegment(category).isEmpty
      ? '学习整理'
      : sanitizeStudyPathSegment(category);
  final safeSubject = sanitizeStudyPathSegment(subject);

  final String path;
  if (targetNotebookPath != null && targetNotebookPath.trim().isNotEmpty) {
    final normalized = targetNotebookPath.trim().startsWith('/')
        ? targetNotebookPath.trim()
        : '/$safeCategory/${sanitizeStudyPathSegment(targetNotebookPath)}';
    final lastSlash = normalized.lastIndexOf('/');
    if (lastSlash > 0) {
      await FileManager.createFolder(normalized.substring(0, lastSlash));
    }
    path = normalized;
  } else {
    final folder = safeSubject.isEmpty
        ? '/$safeCategory'
        : '/$safeCategory/$safeSubject';
    await FileManager.createFolder(folder);
    final now = DateTime.now();
    String pad(int n) => n.toString().padLeft(2, '0');
    final stamp = '${now.year}-${pad(now.month)}-${pad(now.day)} '
        '${pad(now.hour)}${pad(now.minute)}${pad(now.second)}';
    final titlePrefix =
        safeSubject.isEmpty ? safeCategory : '$safeSubject-$safeCategory';
    path = await FileManager.suffixFilePathToMakeItUnique(
      '$folder/$titlePrefix $stamp',
    );
  }

  final core = await EditorCoreInfo.loadFromFilePath(path);
  try {
    // Drop trailing blank placeholder pages added by EditorCoreInfo.loadFromFilePath
    // so appended mistakes stay cleanly back-to-back with no stray blank pages.
    while (core.pages.isNotEmpty && core.pages.last.isEmpty) {
      core.pages.removeLast();
    }

    final now = DateTime.now();
    String pad(int n) => n.toString().padLeft(2, '0');
    final dateLabel = '${now.year}-${pad(now.month)}-${pad(now.day)}';

    // Page A: Question page(s) — image + non-spoiler header only.
    for (var i = 0; i < allImages.length; i++) {
      final bytes = allImages[i];
      final decoded = await decodeImageFromList(bytes);
      final width = decoded.width.toDouble();
      final height = decoded.height.toDouble();
      decoded.dispose();
      final page = EditorPage();
      final pageIndex = core.pages.length;
      final topInset = i == 0 ? 72.0 : 20.0;
      if (i == 0) {
        final headerParts = <String>[
          '【$safeCategory · ${mastery.label}】',
          if (safeSubject.isNotEmpty) safeSubject,
          dateLabel,
          if (sourceReference != null && sourceReference.trim().isNotEmpty)
            '来源：${sourceReference.trim()}',
        ];
        page.quill.controller.document.insert(0, headerParts.join('  '));
      }
      final availW = page.size.width - 40;
      final availH = page.size.height - topInset - 24;
      final scale = math.min(availW / width, availH / height);
      page.images.add(
        PngEditorImage(
          id: core.nextImageId++,
          assetCache: core.assetCache,
          extension: '.png',
          imageProvider: MemoryImage(bytes),
          pageIndex: pageIndex,
          pageSize: page.size,
          onMoveImage: null,
          onDeleteImage: null,
          onMiscChange: null,
          newImage: false,
          srcRect: ui.Rect.fromLTWH(0, 0, width, height),
          dstRect: ui.Rect.fromLTWH(20, topInset, width * scale, height * scale),
          naturalSize: ui.Size(width, height),
        ),
      );
      if (i == 0 && allImages.length == 1 && StudyReviewStore.sourcePage(sourceReference) != null) {
        page.studio
          ..excerpt = sourceReference
          ..region = sourceRegion
          ..excerptImage = page.images.first.id;
      }
      core.pages.add(page);
    }

    // Page B: Answer / notes page (separate page to avoid spoiling question).
    final sections = <String>[
      '【解析与复盘 · ${mastery.label}】 $dateLabel',
      if (sourceReference != null && sourceReference.trim().isNotEmpty)
        '来源：${sourceReference.trim()}',
      if (safeSubject.isNotEmpty || tags.isNotEmpty)
        [
          if (safeSubject.isNotEmpty) '学科：$safeSubject',
          if (tags.isNotEmpty) '标签：${tags.join('、')}',
        ].join('  |  '),
      if (input.trim().isNotEmpty) '原题与自注\n${input.trim()}',
      if (result.trim().isNotEmpty)
        'AI 解析 / 总结（供参考，请核对）\n${formatStudyMarkdownForPlainNote(result)}',
    ];
    final content = sections.join('\n\n');
    if (content.isNotEmpty) {
      for (final part in splitStudyPagesByParagraph(content, maxRunes: 900)) {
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

    if (recordForReview) {
      try {
        await StudyReviewStore.add(
          category: safeCategory,
          subject: safeSubject,
          tags: tags,
          mastery: mastery,
          notePath: path,
          sourceReference: sourceReference,
          sourceRegion: sourceRegion,
          userNote: input,
          aiResult: result,
          imageBytes: allImages.isEmpty ? null : allImages.first,
        );
      } catch (_) {
        // Never fail saving the note if the auxiliary review index cannot write.
      }
    }
    return path;
  } finally {
    core.dispose();
  }
}
