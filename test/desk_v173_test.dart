import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/editor/ink_search.dart';
import 'package:saber/data/editor/folio_archive.dart';
import 'package:saber/data/editor/studio.dart';
import 'package:saber/data/student_scratchpad_store.dart';
import 'package:saber/data/tools/select.dart';

void main() {
  test('loop shortcut rejects small symbols, open strokes and doubled loops', () {
    const loop = [
      Offset(50, 0), Offset(80, 10), Offset(100, 40), Offset(100, 60),
      Offset(80, 90), Offset(50, 100), Offset(20, 90), Offset(0, 60),
      Offset(0, 40), Offset(20, 10), Offset(50, 0),
    ];
    expect(Select.closedLoop(loop), isTrue);
    expect(Select.closedLoop(loop.reversed.toList()), isTrue);
    expect(Select.closedLoop(loop.map((e) => e * .2).toList()), isFalse);
    expect(Select.closedLoop(loop.take(10).toList()), isFalse);
    expect(Select.closedLoop([...loop, ...loop]), isFalse);
  });
  test('reordering and adding images keeps PDF and undo references stable', () async {
    final root = await Directory.systemTemp.createTemp('slots-test-');
    addTearDown(() => root.delete(recursive: true));
    final file = await File('${root.path}/n.sbn2').create();
    final old = await File('${file.path}.0').writeAsBytes([1]);
    final pdf = await File('${file.path}.1').writeAsBytes([2]);
    final slots = OrderedAssetCache.forDocument(file);
    expect(slots.addBytes([3]), 2);
    expect(slots.addFile(pdf), 1);
    expect(slots.addFile(old), 0);
    final image = await File('${file.path}.2').writeAsBytes([3]);
    expect(slots.usesFile(2, image), isFalse);
    slots.committed();
    expect(slots.addBytes([3]), 2);
    expect(slots.usesFile(2, image), isTrue);
    expect(await slots.getBytes(slots.addFile(pdf)), [2]);
    expect(await slots.getBytes(slots.addFile(old)), [1]);
  });
  test('practice is independent and survives a page round trip', () {
    final original = ScratchpadData(
      pages: [
        [
          ScratchpadStroke(
            colorValue: 123,
            strokeWidth: 2,
            points: const [Offset(4, 7)],
          ),
        ],
      ],
    );
    final page = PageStudio()
      ..margin = original
      ..practice = ScratchpadData(pages: [[]]);
    final saved = PageStudio.decode(page.encode());
    saved.practice!.pages.first.clear();
    expect(saved.margin!.pages.first.single.points.single, const Offset(4, 7));
    expect(saved.empty, isFalse);
    expect(PageStudio.decode('{}').practice, isNull);
  });
  test('search unifies common math symbols and rejects empty hits', () {
    expect(InkMatch.normalize('F ＝ a × x² − 1'), 'f=a*x^2-1');
    expect(
      InkMatch.parse('/a', 2, ['力矩', -.2, .3, 1.1, .4])!.region,
      const Rect.fromLTRB(0, .3, 1, .4),
    );
    expect(InkMatch.parse('/a', 2, ['力矩', .9, .3, .2, .4]), isNull);
    expect(InkMatch.parse('/a', 2, ['力矩', double.nan, 0, 1, 1]), isNull);
  });
  test(
    'incremental checkpoints deduplicate PDF data, rotate and verify bytes',
    () async {
      final temp = await Directory.systemTemp.createTemp('folio-test-');
      addTearDown(() => temp.delete(recursive: true));
      final file = File('${temp.path}/old.sbn2');
      final dir = Directory('${temp.path}/history');
      await File('${file.path}.0').writeAsBytes([234, 123, 99]);
      for (var i = 0; i < 14; i++) {
        await file.writeAsBytes([i]);
        expect(
          await FolioArchive.checkpoint(dir, file, 1, i, force: true),
          isTrue,
        );
      }
      expect(
        await FolioArchive.checkpoint(dir, file, 1, 14, force: true),
        isFalse,
      );
      final versions = await FolioArchive.list(dir);
      expect(versions, hasLength(FolioArchive.limit));
      expect(versions.map((v) => v.blocks[1]).toSet(), hasLength(1));
      expect(await versions.first.read(0), [13]);
      expect(await versions.last.read(0), [2]);
      expect(await versions.last.read(1), [234, 123, 99]);
      await File('${dir.path}/${versions.first.blocks[0]}').writeAsBytes([30]);
      await expectLater(versions.first.read(0), throwsFormatException);
      expect(await file.readAsBytes(), [13]);
    },
  );
}
