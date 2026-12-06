import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/student_ai/study_review_store.dart';

/// Packs all Saber notes + assets + mistake review index into a single local ZIP,
/// and restores safely with path-traversal protection.
class StudentBackup {
  static Future<({Uint8List bytes, int noteFileCount, int reviewFileCount})>
      createBackupZip() async {
    final archive = Archive();
    var noteFiles = 0;
    var reviewFiles = 0;

    final docsDir = Directory(FileManager.documentsDirectory);
    if (docsDir.existsSync()) {
      for (final entity in docsDir.listSync(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final rel = p.relative(entity.path, from: docsDir.path).replaceAll('\\', '/');
        if (rel.startsWith('..') || rel.isEmpty) continue;
        final data = await entity.readAsBytes();
        archive.addFile(ArchiveFile('notes/$rel', data.length, data));
        noteFiles++;
      }
    }

    final reviewDir = await StudyReviewStore.reviewDirectory();
    if (reviewDir.existsSync()) {
      for (final entity in reviewDir.listSync(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final rel = p.relative(entity.path, from: reviewDir.path).replaceAll('\\', '/');
        if (rel.startsWith('..') || rel.isEmpty) continue;
        final data = await entity.readAsBytes();
        archive.addFile(ArchiveFile('review/$rel', data.length, data));
        reviewFiles++;
      }
    }

    if (noteFiles == 0 && reviewFiles == 0) {
      throw StateError('当前没有可备份的笔记或错题文件');
    }

    final encoded = ZipEncoder().encode(archive);
    return (
      bytes: Uint8List.fromList(encoded),
      noteFileCount: noteFiles,
      reviewFileCount: reviewFiles,
    );
  }

  static bool _isSafeRelativePath(String rel) {
    if (rel.isEmpty || rel.startsWith('/') || rel.startsWith('\\')) return false;
    final parts = rel.split(RegExp(r'[/\\]'));
    return parts.every((part) => part.isNotEmpty && part != '.' && part != '..');
  }

  static Future<({int restoredNotes, int restoredReview})> restoreBackupZip(
    Uint8List zipBytes,
  ) async {
    final archive = ZipDecoder().decodeBytes(zipBytes);
    final docsRoot = p.normalize(FileManager.documentsDirectory);
    final reviewRoot = p.normalize((await StudyReviewStore.reviewDirectory()).path);

    var restoredNotes = 0;
    var restoredReview = 0;

    for (final entry in archive) {
      if (!entry.isFile) continue;
      final name = entry.name.replaceAll('\\', '/');
      final String root;
      final String rel;
      final bool isNote;
      if (name.startsWith('notes/')) {
        root = docsRoot;
        rel = name.substring('notes/'.length);
        isNote = true;
      } else if (name.startsWith('review/')) {
        root = reviewRoot;
        rel = name.substring('review/'.length);
        isNote = false;
      } else {
        continue;
      }
      if (!_isSafeRelativePath(rel)) {
        throw FormatException('备份包含不安全的路径：$name');
      }
      final targetPath = p.normalize(p.join(root, rel));
      if (!p.isWithin(root, targetPath)) {
        throw FormatException('备份路径越界：$name');
      }
      final file = File(targetPath);
      await file.parent.create(recursive: true);
      final output = OutputMemoryStream();
      entry.writeContent(output);
      await file.writeAsBytes(output.getBytes(), flush: true);
      if (isNote) {
        restoredNotes++;
      } else {
        restoredReview++;
      }
    }

    if (restoredNotes == 0 && restoredReview == 0) {
      throw const FormatException('所选 ZIP 不是有效的 Saber 备份文件');
    }

    if (FileManager.fileWriteStream.hasListener) {
      FileManager.fileWriteStream.add(
        const FileOperation(FileOperationType.write, '/'),
      );
    }
    return (restoredNotes: restoredNotes, restoredReview: restoredReview);
  }
}
