import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/navbar/responsive_navbar.dart';
import 'package:saber/components/theming/saber_theme.dart';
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
    await LocaleSettings.setLocale(AppLocale.zhHansCn);
    final font = File('/tmp/saber-home-cjk.ttf');
    if (font.existsSync()) {
      final loader = FontLoader('HomeCjk');
      loader.addFont(Future.value(ByteData.sublistView(await font.readAsBytes())));
      await loader.load();
    }
    final flutterRoot = Platform.environment['FLUTTER_ROOT'];
    if (flutterRoot != null) {
      final icons = File('$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      if (icons.existsSync()) {
        final loader = FontLoader('MaterialIcons');
        loader.addFont(Future.value(ByteData.sublistView(await icons.readAsBytes())));
        await loader.load();
      }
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
        final theme = SaberTheme.createThemeFromSeed(
          const Color(0xFF2563EB), brightness, TargetPlatform.android,
        );
        await tester.runAsync(() async {
          await tester.pumpWidget(TranslationProvider(
            child: MaterialApp(
              theme: theme.copyWith(
                textTheme: theme.textTheme.apply(fontFamily: 'HomeCjk'),
                appBarTheme: theme.appBarTheme.copyWith(
                  titleTextStyle: theme.appBarTheme.titleTextStyle?.copyWith(fontFamily: 'HomeCjk'),
                ),
              ),
              home: RepaintBoundary(
                key: key,
                child: const ResponsiveNavbar(body: RecentPage()),
              ),
            ),
          ));
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 400));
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
