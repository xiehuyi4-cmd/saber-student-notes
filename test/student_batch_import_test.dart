import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/student_batch_import.dart';
import 'package:saber/pages/editor/editor.dart';

import 'utils/test_mock_channel_handlers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupMockPathProvider();
  setupMockPrinting();
  setupMockWindowManager();
  FlavorConfig.setup();
  setUpAll(() => FileManager.init(shouldWatchRootDirectory: false));

  test('StudentBatchImport imports multiple notes and PDFs, suffixes duplicates, and skips unsupported files', () async {
    final tempDir = await Directory.systemTemp.createTemp('saber_batch_test_');
    addTearDown(() => tempDir.delete(recursive: true));

    // Create two valid .sbn2 files and one .sba archive.
    final coreA = EditorCoreInfo(filePath: '/source-a')
      ..pages = [EditorPage()];
    final (bsonA, _) = coreA.saveToBinary(currentPageIndex: 0);
    final sbaBytes = await coreA.saveToSba(currentPageIndex: 0);
    coreA.dispose();

    final file1 = File(p.join(tempDir.path, '高数讲义.sbn2'))
      ..writeAsBytesSync(bsonA);
    final file2 = File(p.join(tempDir.path, '线代习题.sba'))
      ..writeAsBytesSync(sbaBytes);
    final pdf1 = File(p.join(tempDir.path, '物理试卷.pdf'))
      ..writeAsBytesSync(utf8.encode('%PDF-1.4\n%mock-1\n'));
    final pdf2 = File(p.join(tempDir.path, '物理试卷_dup.pdf'))
      ..writeAsBytesSync(utf8.encode('%PDF-1.4\n%mock-2\n'));
    final txtFile = File(p.join(tempDir.path, '说明.txt'))
      ..writeAsStringSync('not supported');

    final progressEvents = <String>[];
    final result = await StudentBatchImport.importFiles(
      [
        BatchImportItem(name: '高数讲义.sbn2', path: file1.path),
        BatchImportItem(name: '线代习题.sba', path: file2.path),
        BatchImportItem(name: '物理试卷.pdf', path: pdf1.path),
        BatchImportItem(
          name: '物理试卷.pdf',
          readBytes: () async => Uint8List.fromList(pdf2.readAsBytesSync()),
        ),
        BatchImportItem(name: '说明.txt', path: txtFile.path),
      ],
      parentDir: '/批量测试',
      onProgress: (current, total, name) {
        progressEvents.add('$current/$total:$name');
      },
      loadPdfPageSizes: (_) async => const [Size(600, 800), Size(600, 800)],
    );

    addTearDown(() async {
      for (final imported in result.importedPaths) {
        await FileManager.deleteFile(
          '$imported${Editor.extension}',
          alsoUpload: false,
        );
      }
    });

    expect(progressEvents.length, 5);
    expect(result.importedCount, 4);
    expect(result.skippedNames, ['说明.txt']);
    expect(result.failedNames, isEmpty);
    expect(result.summaryMessage(), contains('已批量导入 4 个文件'));
    expect(result.summaryMessage(), contains('跳过 1 个不支持格式'));

    // Every imported note exists on disk, and duplicate PDF names get unique paths.
    expect(result.importedPaths.toSet().length, 4);
    for (final imported in result.importedPaths) {
      expect(FileManager.doesFileExist('$imported${Editor.extension}'), isTrue);
    }

    // Verify the headlessly imported PDF note contains 2 PDF pages + 1 trailing blank page
    // and stored its deduplicated PDF asset at .sbn2.0.
    final pdfNotePath = result.importedPaths[2];
    expect(
      FileManager.doesFileExist('$pdfNotePath${Editor.extension}.0'),
      isTrue,
    );
    final loadedPdfNote = await EditorCoreInfo.loadFromFilePath(pdfNotePath);
    try {
      final pdfPages = loadedPdfNote.pages
          .where((page) => page.backgroundImage is PdfEditorImage)
          .toList();
      expect(pdfPages.length, 2);
      expect((pdfPages[0].backgroundImage! as PdfEditorImage).pdfPage, 0);
      expect((pdfPages[1].backgroundImage! as PdfEditorImage).pdfPage, 1);
    } finally {
      loadedPdfNote.dispose();
    }
  });

  test('StudentBatchImport resolves clean filename when item.path is null', () async {
    final core = EditorCoreInfo(filePath: '/mem-source')
      ..pages = [EditorPage()];
    final (bson, _) = core.saveToBinary(currentPageIndex: 0);
    core.dispose();

    final result = await StudentBatchImport.importFiles(
      [
        BatchImportItem(
          name: '纯字节导入.sbn2',
          readBytes: () async => bson,
        ),
      ],
      parentDir: '/内存导入',
    );
    addTearDown(() async {
      for (final imported in result.importedPaths) {
        await FileManager.deleteFile(
          '$imported${Editor.extension}',
          alsoUpload: false,
        );
      }
    });

    expect(result.importedPaths, ['/内存导入/纯字节导入']);
    expect(
      FileManager.doesFileExist('/内存导入/纯字节导入${Editor.extension}'),
      isTrue,
    );
  });
}
