import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/editor/folio_archive.dart';

void main() {
  test(
    'attachment revisions survive same-size replacements and missing blocks',
    () async {
      final temp = Directory.systemTemp.createTempSync('folio-assets-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final main = File('${temp.path}/doc.sbn2');
      final asset = File('${main.path}.0');
      final dir = Directory('${temp.path}/versions');
      await main.writeAsBytes([1]);
      await asset.writeAsBytes([1, 2, 3]);
      expect(await FolioArchive.checkpoint(dir, main, 1, 1), isTrue);
      final first = (await FolioArchive.list(dir)).single;
      await File('${dir.path}/${first.stamp}.rev').rename('${dir.path}/1.rev');
      await asset.writeAsBytes([6, 5, 4]);
      expect(await FolioArchive.checkpoint(dir, main, 1, 2), isTrue);
      final latest = (await FolioArchive.list(dir)).first;
      expect(await latest.read(1), [6, 5, 4]);
      expect(await first.read(1), [1, 2, 3]);
      await File('${dir.path}/${latest.blocks[1]}').delete();
      expect(
        await FolioArchive.checkpoint(dir, main, 1, 2, force: true),
        isFalse,
      );
      expect(await latest.read(1), [6, 5, 4]);
    },
  );
}
