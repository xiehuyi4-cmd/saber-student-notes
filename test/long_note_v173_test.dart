import 'dart:io';

import 'package:bson/bson.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:sbn/tool_id.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlavorConfig.setup();

  test(
    '500 sheets and a final page of 10000 strokes survive a disk round trip',
    () async {
      final directory = Directory.systemTemp.createTempSync('saber_long_note_');
      addTearDown(() => directory.deleteSync(recursive: true));
      final file = File('${directory.path}/long.sbn2');
      const path = '/long';
      const count = 500;
      const denseCount = 10000;
      final source = EditorCoreInfo(filePath: path);
      try {
        for (var p = 0; p < count; p++) {
          final page = EditorPage();
          source.pages.add(page);
          final n = p == count - 1 ? denseCount : 1;
          for (var i = 0; i < n; i++) {
            final x = 12.0 + (i % 100) * 5;
            final y = 16.0 + (i ~/ 100) * 7;
            final stroke =
                Stroke(
                    page: page,
                    pageIndex: p,
                    toolId: ToolId.fountainPen,
                    color: Colors.black,
                    pressureEnabled: true,
                    options: StrokeOptions(size: 2, isComplete: true),
                  )
                  ..addPoint(Offset(x, y), .25)
                  ..addPoint(Offset(x + 2, y + 3), .75)
                  ..addPoint(Offset(x + 4, y + 1), .5);
            page.insertStroke(stroke);
          }
        }
        final target = source.pages.last.studio.ensureAnchor();
        source.pages.first.studio.links.add(target);
        final (bytes, assets) = source.saveToBinary(
          currentPageIndex: count - 1,
        );
        expect(assets.length, 0);
        await file.writeAsBytes(bytes, flush: true);
      } finally {
        source.dispose();
      }
      // The normal loader dispatches >2 MiB to a background isolate. Exercise
      // its BSON decoder and page constructor directly to avoid host plugins.
      final encoded = await file.readAsBytes();
      final json = BsonCodec.deserialize(BsonBinary.from(encoded));
      final preview = EditorCoreInfo.fromJson(
        json,
        filePath: path,
        onlyFirstPage: true,
      );
      try {
        expect(preview.pages, hasLength(1));
        expect(preview.pages.first.strokes, hasLength(1));
      } finally {
        preview.dispose();
      }
      final restored = EditorCoreInfo.fromJson(
        json,
        filePath: path,
        onlyFirstPage: false,
      );
      addTearDown(restored.dispose);
      expect(restored.readablePageCount, count);
      expect(restored.initialPageIndex, count - 1);
      for (var i = 0; i < count - 1; i++) {
        expect(restored.pages[i].strokes.single.pageIndex, i);
      }
      final dense = restored.pages[count - 1];
      expect(restored.pages.first.studio.links.single, dense.studio.anchor);
      expect(dense.strokes, hasLength(denseCount));
      final positions = <Offset>{};
      for (final stroke in dense.strokes) {
        if (stroke.pageIndex != count - 1 || stroke.length != 3) {
          fail('Unexpected point count or sheet at ${stroke.lastSample}');
        }
        positions.add(stroke.lastSample);
      }
      expect(positions, hasLength(denseCount));
      expect(positions, contains(const Offset(16, 17)));
      expect(positions, contains(const Offset(511, 710)));
      expect(dense.strokes.last.pointVectors[1].pressure, .75);
    },
  );
}
