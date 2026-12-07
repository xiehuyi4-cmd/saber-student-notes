import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/navbar/bottom_navbar.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/home/recent_notes.dart';

import 'utils/test_mock_channel_handlers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupMockPathProvider();
  setupMockPrinting();
  setupMockWindowManager();
  FlavorConfig.setup();
  late Directory root;
  late String oldDirectory;
  setUpAll(() async {
    await FileManager.init(shouldWatchRootDirectory: false);
    oldDirectory = FileManager.documentsDirectory;
    root = Directory.systemTemp.createTempSync('saber_home_visual_');
    FileManager.documentsDirectory = root.path;
    final font = File('/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc');
    if (font.existsSync()) {
      final loader = FontLoader('HomeCjk');
      loader.addFont(Future.value(ByteData.sublistView(await font.readAsBytes())));
      await loader.load();
    }
  });
  tearDownAll(() {
    FileManager.documentsDirectory = oldDirectory;
    root.deleteSync(recursive: true);
  });

  for (final size in [const Size(320, 740), const Size(390, 844), const Size(1024, 800)]) {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets('Home fits $size in $brightness and exposes quick actions', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        stows.recentFiles.value = [];
        final key = GlobalKey();
        await tester.runAsync(() async {
          await tester.pumpWidget(TranslationProvider(
            child: MaterialApp(
              theme: ThemeData(brightness: brightness, fontFamily: 'HomeCjk', useMaterial3: true),
              home: RepaintBoundary(
                key: key,
                child: const Stack(children: [
                  RecentPage(),
                  Align(alignment: Alignment.bottomCenter, child: BottomNavbar()),
                ]),
              ),
            ),
          ));
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const ValueKey('home-create-note')), findsOneWidget);
        expect(find.byKey(const ValueKey('home-import-note')), findsOneWidget);
        expect(find.byKey(const ValueKey('home-open-study')), findsOneWidget);
        expect(find.text('你的笔记，从这里开始'), findsOneWidget);
        final layoutError = tester.takeException();
        await tester.runAsync(() async {
          final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final folder = Directory('build/home-previews')..createSync(recursive: true);
          File('${folder.path}/home-${size.width.toInt()}-${brightness.name}.png')
              .writeAsBytesSync(bytes!.buffer.asUint8List());
        });
        expect(layoutError, isNull);
      });
    }
  }
}
