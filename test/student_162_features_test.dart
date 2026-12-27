import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/preview_card.dart';
import 'package:saber/components/navbar/left_navbar.dart';
import 'package:saber/components/settings/settings_color.dart';
import 'package:saber/components/theming/dynamic_material_app.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

import 'utils/test_mock_channel_handlers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupMockPathProvider();
  setupMockPrinting();
  setupMockWindowManager();
  FlavorConfig.setup();
  setUpAll(() => FileManager.init(shouldWatchRootDirectory: false));

  group('Minimalist design tokens & legacy yellow migration', () {
    test('enforces soft off-white/charcoal palette, 87% dark contrast, and 12px radius', () {
      expect(kSaberCardRadius, 12.0);
      expect(SaberTheme.lightSurface, isNot(Colors.white));
      expect(SaberTheme.lightInk, isNot(Colors.black));
      expect(SaberTheme.darkCanvas, isNot(Colors.black));
      expect(SaberTheme.darkInk.a, closeTo(0.87, 0.01));

      final theme = SaberTheme.createThemeFromSeed(
        const Color(0xFF2563EB),
        .light,
        .android,
      );
      expect(theme.textTheme.bodyMedium?.height, inInclusiveRange(1.5, 1.7));
      expect(SettingsColor.curatedPresets.length, 6);
      expect(
        SettingsColor.curatedPresets.any(
          (p) => DynamicMaterialApp.isLegacyDefaultYellowAccent(p.color),
        ),
        isFalse,
      );
    });

    testWidgets(
      'DynamicMaterialApp auto-clears legacy yellow accent (0xFFFFD32E) on first build',
      (tester) async {
        final router = GoRouter(
          routes: [GoRoute(path: '/', builder: (_, _) => const SizedBox())],
        );
        stows.platform.value = TargetPlatform.android;
        stows.accentColor.value = const Color(0xFFFFD32E);
        stows.studentThemeV2Migrated.value = false;
        stows.studentThemeV3Migrated.value = false;
        addTearDown(() {
          stows.platform.value = stows.platform.defaultValue;
          stows.accentColor.value = stows.accentColor.defaultValue;
          stows.studentThemeV2Migrated.value = false;
          stows.studentThemeV3Migrated.value = false;
        });

        await tester.pumpWidget(
          TranslationProvider(
            child: DynamicMaterialApp(title: 'Saber', router: router),
          ),
        );

        // Immediately ink green on frame 1 (zero muddy yellow flash).
        final app = tester.widget<ExplicitlyThemedApp>(
          find.byType(ExplicitlyThemedApp),
        );
        final primaryHue = HSVColor.fromColor(app.theme.colorScheme.primary).hue;
        expect(primaryHue, inInclusiveRange(167, 177));

        await tester.pump();
        expect(stows.accentColor.value, isNull);
        expect(stows.studentThemeV3Migrated.value, isTrue);
      },
    );
  });

  group('LeftNavbar precision centering & compact Chinese labels', () {
    testWidgets(
      'all 5 collapsed zh-Hans labels render cleanly without truncation and center directly under icons',
      (tester) async {
        await tester.runAsync(() => LocaleSettings.setLocaleRaw('zh-Hans-CN'));
        addTearDown(() async {
          await LocaleSettings.setLocale(AppLocale.en);
        });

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

        expect(LeftNavbar.compactLabelFor('全部笔记'), '笔记');
        expect(find.text('全部笔记'), findsOneWidget); // hidden in expanded SizeTransition

        final railRect = tester.getRect(find.byType(LeftNavbar));
        final railCenterX = railRect.center.dx;

        for (final label in const ['首页', '笔记', '错题本', '白板', '设置']) {
          final finder = find.text(label);
          expect(finder, findsWidgets, reason: 'Missing rail label $label');
          // Pick the visible collapsed caption (first widget with positive width).
          final collapsedCenterX = tester.getCenter(finder.first).dx;
          expect(
            (collapsedCenterX - railCenterX).abs(),
            lessThan(1.5),
            reason:
                'Collapsed label "$label" shifted off center: $collapsedCenterX vs rail $railCenterX',
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  });

  test('PreviewCard.formatSubtitle shows clean dates instead of raw root directory label', () {
    final now = DateTime(2026, 12, 7, 16, 30);
    expect(
      PreviewCard.formatSubtitle('/电工电子练习卷A', DateTime(2026, 12, 7, 14, 5), now: now),
      '今天 14:05',
    );
    expect(
      PreviewCard.formatSubtitle('/理论力学/巩固卷B', DateTime(2026, 12, 6, 10, 0), now: now),
      '理论力学 · 昨天',
    );
    expect(
      PreviewCard.formatSubtitle('/高数', DateTime(2026, 11, 18, 9, 0), now: now),
      '11月18日',
    );
  });

  testWidgets('Editor starts with toolbar tucked for existing notes and toggles cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(home: Editor(path: '/existing-minimal-162')),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    final editor = tester.state<EditorState>(find.byType(Editor));
    addTearDown(editor.cancelAutosaveAndMarkSaved);

    // Only the app bar is shown before the user requests the full tools.
    expect(find.byKey(const ValueKey('editor-toolbar-fab')), findsNothing);
    expect(find.byKey(const ValueKey('editor-document-tabs')), findsNothing);
    await tester.tap(find.byTooltip('展开笔具工具栏'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey('editor-toolbar-fab')), findsNothing);

    await tester.tap(find.byTooltip('收起笔具工具栏（专注阅读）'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byTooltip('展开笔具工具栏'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
