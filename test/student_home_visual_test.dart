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
import 'package:saber/data/note_progress_store.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/student_ai/study_review_store.dart';
import 'package:saber/data/student_ai/vocab_store.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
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

  const notes = [
    '/电路分析/一阶电路的暂态响应',
    '/高等数学/多元函数微分法',
    '/大学物理/机械振动与波',
    '/英语/精读笔记 · Unit 6',
  ];
  const samples = ['Topology week 1', 'Metric Spaces Week 1', 'HG Week 7', 'Coding review 1'];
  for (final populated in [false, true]) {
  for (final size in const [Size(320, 740), Size(390, 844), Size(1024, 800), Size(1080, 720)]) {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets('Home populated=$populated fits $size in $brightness and exposes quick actions', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        stows.recentFiles.value = [];
        stows.pinnedNotes.value = [];
        stows.noteBookmarks.value = [];
        if (populated) {
          await tester.runAsync(() async {
            for (final path in notes.reversed) {
              await FileManager.writeFile('$path${Editor.extension}', [1], awaitWrite: true);
              final sample = File('test/demo_notes/${samples[notes.indexOf(path)]}.sbn2.p');
              FileManager.getFile('$path${Editor.extension}.p').writeAsBytesSync(sample.readAsBytesSync());
            }
          });
          stows.pinnedNotes.value = [notes[1]];
          stows.noteBookmarks.value = ['${notes[1]}|7', '${notes.first}|11'];
          NoteProgressStore.record(filePath: notes.first, pageIndex: 11, totalPages: 24);
        }
        final key = GlobalKey();
        final theme = SaberTheme.createThemeFromSeed(
          const Color(0xFF246958), brightness, TargetPlatform.android,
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
        if (populated) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 180)));
          StudyReviewStore.pendingCount.value = 3;
          VocabStore.dueCount.value = 8;
        }
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byKey(const ValueKey('home-create-note')), findsOneWidget);
        expect(find.byKey(const ValueKey('home-import-note')), findsOneWidget);
        expect(find.byKey(const ValueKey('home-open-study')), findsOneWidget);
        if (populated) {
          expect(find.text('12 / 24 页'), findsOneWidget);
          expect(find.descendant(
            of: find.byKey(ValueKey('recent-${notes.first}')),
            matching: find.byType(Image),
          ), findsOneWidget);
          expect(find.text('继续'), findsOneWidget);
          expect(find.text('一阶电路的暂态响应'), findsOneWidget);
          expect(find.byType(LinearProgressIndicator), findsNothing);
          expect(
            find.descendant(
              of: find.byKey(ValueKey('recent-${notes.first}')),
              matching: find.text('一阶电路的暂态响应'),
            ),
            findsOneWidget,
          );
        } else {
          expect(find.text('还没有笔记'), findsOneWidget);
        }
        expect(find.text('.study_vocab'), findsNothing);
        if (size.width < 600) {
          final home = tester.getRect(find.text('首页'));
          final settings = tester.getRect(find.text('设置'));
          expect(home.left, greaterThan(0));
          expect(settings.right, lessThan(size.width));
        }
        final layoutError = tester.takeException();
        await tester.runAsync(() async {
          final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final folder = Directory('build/home-previews')..createSync(recursive: true);
          File('${folder.path}/${populated ? 'study' : 'home'}-${size.width.toInt()}-${brightness.name}.png')
              .writeAsBytesSync(bytes!.buffer.asUint8List());
          image.dispose();
        });
        expect(layoutError, isNull);
        if (populated && size.width == 1024 && brightness == Brightness.light) {
          await tester.tap(find.byKey(const ValueKey('home-bookmarks')));
          await tester.pumpAndSettle();
          final bookmark = find.byKey(ValueKey('bookmark-${notes.first}-11'));
          expect(bookmark, findsOneWidget);
          Navigator.of(tester.element(bookmark)).pop();
          await tester.pumpAndSettle();
          stows.homeLayout.value = .compactList;
          await tester.longPress(find.byKey(ValueKey('recent-${notes.first}')));
          await tester.pumpAndSettle();
          expect(find.text('已选 1 项'), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('note_selection_cancel_button')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('home-search')));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField), '函数   高等');
          await tester.pumpAndSettle();
          expect(find.byKey(ValueKey('CompactNoteRow${notes[1]}')), findsOneWidget);
          expect(find.byKey(ValueKey('CompactNoteRow${notes[0]}')), findsNothing);
          await tester.tap(find.byTooltip('清空搜索'));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('home-pins')));
          await tester.pumpAndSettle();
          expect(find.byKey(ValueKey('CompactNoteRow${notes[1]}')), findsOneWidget);
          expect(find.byKey(ValueKey('CompactNoteRow${notes[0]}')), findsNothing);
        }
      });
    }
  }
  }
}
