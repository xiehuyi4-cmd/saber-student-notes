import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/navbar/bottom_navbar.dart';
import 'package:saber/components/navbar/left_navbar.dart';
import 'package:saber/components/student_ai/study_ai_settings_dialog.dart';
import 'package:saber/components/theming/dynamic_material_app.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/student_ai/study_ai_client.dart';
import 'package:saber/data/student_ai/study_ai_config.dart';
import 'package:saber/data/student_ai/study_review_store.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:saber/pages/home/home.dart';
import 'package:saber/pages/home/study_hub.dart';

import 'utils/test_mock_channel_handlers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupMockPathProvider();
  setupMockPrinting();
  setupMockWindowManager();
  FlavorConfig.setup();
  setUpAll(() => FileManager.init(shouldWatchRootDirectory: false));

  test('HomePage.subpages stays aligned with HomeRoutes.routes (5 tabs)', () {
    expect(HomePage.subpages.length, 5);
    expect(HomeRoutes.routes.length, HomePage.subpages.length);
    expect(HomeRoutes.browseFilePath('/'), startsWith('/home/browse'));
    expect(HomeRoutes.studyPath(), '/home/study');
    expect(
      HomeRoutes.studyPath(notePath: '/高数/第一章'),
      contains('/home/study?path='),
    );
    expect(
      StudyReviewStore.cleanDisplayPath('/理论力学/巩固卷B'),
      '理论力学 / 巩固卷B',
    );
  });

  testWidgets(
    'DynamicMaterialApp defaults to calm ink-green palette on Android and respects explicit user accent',
    (tester) async {
      final router = GoRouter(
        routes: [GoRoute(path: '/', builder: (_, _) => const SizedBox())],
      );
      stows.platform.value = TargetPlatform.android;
      stows.accentColor.value = null;
      addTearDown(() {
        stows.platform.value = stows.platform.defaultValue;
        stows.accentColor.value = stows.accentColor.defaultValue;
      });

      await tester.pumpWidget(
        TranslationProvider(
          child: DynamicMaterialApp(title: 'Saber', router: router),
        ),
      );
      final app = tester.widget<ExplicitlyThemedApp>(
        find.byType(ExplicitlyThemedApp),
      );
      final primaryHue = HSVColor.fromColor(app.theme.colorScheme.primary).hue;
      expect(primaryHue, inInclusiveRange(167, 177));
      expect(app.theme.scaffoldBackgroundColor, SaberTheme.lightCanvas);
      expect(app.theme.colorScheme.surface, SaberTheme.lightSurface);
      expect(app.darkTheme!.scaffoldBackgroundColor, SaberTheme.darkCanvas);
      expect(app.darkTheme!.colorScheme.surface, SaberTheme.darkSurface);
    },
  );

  testWidgets(
    'BottomNavbar (360dp phone) and LeftNavbar (1280dp tablet) render all 5 tabs without overflow',
    (tester) async {
      StudyReviewStore.pendingCount.value = 4;
      addTearDown(() => StudyReviewStore.pendingCount.value = 0);

      // Narrow phone bottom bar with 5 items
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        TranslationProvider(
          child: const MaterialApp(
            home: Scaffold(body: BottomNavbar(selectedIndex: 2)),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('错题本'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Wide tablet left rail with labels + pending badge
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpWidget(
        TranslationProvider(
          child: const MaterialApp(
            home: Scaffold(body: LeftNavbar(selectedIndex: 2)),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('错题本'), findsWidgets);
      expect(find.text('4'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'StudyHubPage renders wide Master-Detail review desk, reveals spoiler mask, and stays overflow-free on narrow widths',
    (tester) async {
      final item = await tester.runAsync(
        () => StudyReviewStore.add(
          category: '错题本',
          subject: '理论力学',
          tags: const ['受力分析', '摩擦角'],
          mastery: StudyMastery.needsReview,
          notePath: '/错题本/理论力学错题集',
          sourceReference: '/理论力学巩固卷B · 第 2 页',
          userNote: '漏画了支座反力 Fy',
          aiResult: '列平衡方程时注意检查全部约束反力。',
        ),
      );
      addTearDown(
        () => tester.runAsync(() => StudyReviewStore.deleteItem(item!.id)),
      );

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        TranslationProvider(
          child: const MaterialApp(home: StudyHubPage()),
        ),
      );
      final masterDetailFinder = find.byKey(
        const ValueKey('study-hub-master-detail'),
      );
      for (var i = 0; i < 40 && masterDetailFinder.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(masterDetailFinder, findsOneWidget);
      expect(find.text('打开错题本手写'), findsOneWidget);
      expect(find.text('解析已遮罩（防剧透模式）'), findsOneWidget);

      await tester.tap(find.text('解析已遮罩（防剧透模式）'));
      await tester.pump();
      expect(find.text('漏画了支座反力 Fy'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Narrow width renders single-column card list with zero overflow
      tester.view.physicalSize = const Size(400, 800);
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.byKey(const ValueKey('study-hub-master-detail')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'StudyAiSettingsDialog applies Kimi preset and tests connection without implicitly saving',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      StudyAiConfig? popped;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    popped = await showDialog<StudyAiConfig>(
                      context: context,
                      builder: (_) => StudyAiSettingsDialog(
                        initialConfig: const StudyAiConfig(apiKey: 'sk-test'),
                        testConnectionOverride: (cfg) async =>
                            StudyAiPingResult(
                              ok: true,
                              message: '连接成功（42 ms · ${cfg.model}）',
                            ),
                      ),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Kimi (Moonshot)'));
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('study-ai-test-connection')));
      await tester.pumpAndSettle();

      expect(find.text('连接成功（42 ms · kimi-k2.6）'), findsOneWidget);
      expect(popped, isNull);

      await tester.tap(find.text('保存配置'));
      await tester.pumpAndSettle();
      expect(popped?.model, 'kimi-k2.6');
      expect(popped?.supportsVision, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Editor opens inline related-mistakes side drawer without leaving note',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        TranslationProvider(child: MaterialApp(home: Editor())),
      );
      await tester.pump(const Duration(milliseconds: 500));
      final editor = tester.state<EditorState>(find.byType(Editor));
      addTearDown(editor.cancelAutosaveAndMarkSaved);

      await tester.tap(find.byKey(const ValueKey('editor-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('editor-note-mistakes-btn')));
      // Allow the drawer transition while the async list is still loading.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('关联错题速览'), findsOneWidget);
      expect(find.text('本笔记相关'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
