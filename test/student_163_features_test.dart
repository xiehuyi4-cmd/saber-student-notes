import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/grid_folders.dart';
import 'package:saber/components/navbar/left_navbar.dart';
import 'package:saber/components/settings/local_study_profile.dart';
import 'package:saber/components/theming/dynamic_material_app.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/i18n/strings.g.dart';

import 'utils/test_mock_channel_handlers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupMockPathProvider();
  setupMockPrinting();
  setupMockWindowManager();
  FlavorConfig.setup();
  setUpAll(() => FileManager.init(shouldWatchRootDirectory: false));

  test('legacy yellow/amber hue detector catches saved yellow/gold accents without touching curated presets', () {
    expect(
      DynamicMaterialApp.isLegacyDefaultYellowAccent(const Color(0xFFFFD32E)),
      isTrue,
    );
    expect(
      DynamicMaterialApp.isLegacyDefaultYellowAccent(const Color(0xFFD4A017)),
      isTrue,
    );
    expect(
      DynamicMaterialApp.isLegacyDefaultYellowAccent(const Color(0xFFE6B800)),
      isTrue,
    );
    expect(
      DynamicMaterialApp.isLegacyDefaultYellowAccent(const Color(0xFF2563EB)),
      isFalse,
    );
    expect(
      DynamicMaterialApp.isLegacyDefaultYellowAccent(const Color(0xFF18181B)),
      isFalse,
    );
    expect(
      DynamicMaterialApp.isLegacyDefaultYellowAccent(const Color(0xFFC2410C)),
      isFalse,
    );
    expect(
      DynamicMaterialApp.isLegacyDefaultYellowAccent(const Color(0xFF00FF00)),
      isFalse,
    );
  });

  testWidgets('LeftNavbar removes 学习版 badge next to Saber title', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      TranslationProvider(
        child: const MaterialApp(
          home: Scaffold(body: LeftNavbar(selectedIndex: 0)),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Saber'), findsOneWidget);
    expect(find.text('学习版'), findsNothing);
  });

  testWidgets('GridFolders vertically centers folder icon and 新建文件夹 label', (
    tester,
  ) async {
    await tester.runAsync(() => LocaleSettings.setLocaleRaw('zh-Hans-CN'));
    addTearDown(() async {
      await LocaleSettings.setLocale(AppLocale.en);
    });

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                GridFolders(
                  isAtRoot: true,
                  crossAxisCount: 3,
                  folders: const ['理论力学'],
                  onTap: (_) {},
                  createFolder: (_) {},
                  doesFolderExist: (_) => false,
                  renameFolder: (_, _) async {},
                  isFolderEmpty: (_) async => true,
                  deleteFolder: (_) async {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final labelFinder = find.text('新建文件夹');
    expect(labelFinder, findsOneWidget);
    final labelCenterY = tester.getCenter(labelFinder).dy;
    final boxFinder = find.ancestor(
      of: labelFinder,
      matching: find.byWidgetPredicate(
        (w) => w is SizedBox && w.height == 60,
      ),
    );
    expect(boxFinder, findsOneWidget);
    final boxCenterY = tester.getCenter(boxFinder).dy;
    expect(
      (labelCenterY - boxCenterY).abs(),
      lessThan(2.5),
      reason: 'Folder label drifted vertically: $labelCenterY vs box $boxCenterY',
    );
  });

  testWidgets(
    'LocalStudyProfileCard edits offline nickname/bio, triggers backup, and stays overflow-free on narrow widths',
    (tester) async {
      stows.localProfileName.value = '我的学习笔记';
      stows.localProfileBio.value = '离线专注 · 数据安全保存在本机';
      addTearDown(() {
        stows.localProfileName.value = stows.localProfileName.defaultValue;
        stows.localProfileBio.value = stows.localProfileBio.defaultValue;
      });

      var backupTapped = false;
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LocalStudyProfileCard(onBackup: () => backupTapped = true),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('我的学习笔记'), findsOneWidget);
      expect(find.text('离线本机'), findsOneWidget);
      expect(find.textContaining('Nextcloud'), findsNothing);

      await tester.tap(find.text('本地备份'));
      await tester.pump();
      expect(backupTapped, isTrue);

      await tester.tap(find.byKey(const ValueKey('local-profile-edit-btn')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '小林的工科本');
      await tester.enterText(find.byType(TextField).last, '专注力学与电路推导');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('小林的工科本'), findsOneWidget);
      expect(find.text('专注力学与电路推导'), findsOneWidget);

      // Verify zero overflow on narrow 360dp screen.
      tester.view.physicalSize = const Size(360, 740);
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}
