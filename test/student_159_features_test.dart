import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/editor/student_scratchpad.dart';
import 'package:saber/components/toolbar/toolbar.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/student_scratchpad_store.dart';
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
  setUpAll(() => FileManager.init(shouldWatchRootDirectory: false));

  test('ScratchpadViewport keeps focal point anchored on zoom and clamps scale', () {
    final vp = ScratchpadViewport();
    expect(vp.scale, 1.0);
    expect(vp.pan, Offset.zero);

    const focal = Offset(180, 120);
    final worldBefore = vp.screenToWorld(focal);
    vp.zoomAt(focal, 2.5);
    expect(vp.scale, 2.5);
    expect(vp.worldToScreen(worldBefore).dx, closeTo(focal.dx, 1e-6));
    expect(vp.worldToScreen(worldBefore).dy, closeTo(focal.dy, 1e-6));

    vp.zoomAt(focal, 10.0);
    expect(vp.scale, ScratchpadViewport.maxScale);

    vp.zoomAt(focal, 0.1);
    expect(vp.scale, ScratchpadViewport.minScale);

    final panBefore = vp.pan;
    vp.translateBy(const Offset(24, -16));
    expect(vp.pan, panBefore + const Offset(24, -16));

    vp.reset();
    expect(vp.scale, 1.0);
    expect(vp.pan, Offset.zero);
  });

  testWidgets(
    'StudentScratchpadPanel supports zoom controls, two-finger pinch in stylusOnly mode, zoomed erasing, and zero overflow on narrow floating widths',
    (tester) async {
      await tester.runAsync(
        () => StudentScratchpadStore.save(
          ScratchpadData(pages: [<ScratchpadStroke>[]]),
        ),
      );

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      // Verify narrow floating window renders with zero RenderFlex overflow.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 310,
                height: 400,
                child: StudentScratchpadPanel(
                  dockMode: ScratchpadDockMode.floating,
                  onDockModeChanged: (_) {},
                  onMinimize: () {},
                  onClose: () {},
                  opacity: 0.9,
                  onOpacityChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.takeException(), isNull);

      // Mount standard side-dock width for interactive zoom/pinch/erase checks.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 440,
                height: 520,
                child: StudentScratchpadPanel(
                  dockMode: ScratchpadDockMode.side,
                  onDockModeChanged: (_) {},
                  onMinimize: () {},
                  onClose: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
      expect(find.text('100%'), findsOneWidget);

      // 1. Zoom buttons step scale and reset back to 100%.
      await tester.tap(find.byKey(const ValueKey('scratchpad-zoom-in')));
      await tester.pump();
      expect(find.text('125%'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('scratchpad-zoom-in')));
      await tester.pump();
      expect(find.text('156%'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('scratchpad-zoom-reset')));
      await tester.pump();
      expect(find.text('100%'), findsOneWidget);

      // 2. Two-finger pinch cancels finger #1 without committing a stray dot.
      final padRect = tester.getRect(find.byType(StudentScratchpadPanel));
      final center = Offset(padRect.center.dx, padRect.top + 220);
      final f1 = await tester.startGesture(
        center - const Offset(30, 0),
        pointer: 301,
        kind: PointerDeviceKind.touch,
      );
      final f2 = await tester.startGesture(
        center + const Offset(30, 0),
        pointer: 302,
        kind: PointerDeviceKind.touch,
      );
      await f1.moveBy(const Offset(-30, 0));
      await f2.moveBy(const Offset(30, 0));
      await f1.up();
      await f2.up();
      await tester.pump();
      expect(find.text('200%'), findsOneWidget);

      final undoAfterPinch = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.undo),
          matching: find.byType(IconButton),
        ),
      );
      expect(undoAfterPinch.onPressed, isNull);

      // 3. Draw a stylus stroke while zoomed at 200% -> enables stylusOnly + undo.
      final stylus = await tester.startGesture(
        center - const Offset(20, 0),
        pointer: 303,
        kind: PointerDeviceKind.stylus,
      );
      await stylus.moveTo(center + const Offset(20, 0));
      await stylus.up();
      await tester.pump();

      final undoAfterStylus = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.undo),
          matching: find.byType(IconButton),
        ),
      );
      expect(undoAfterStylus.onPressed, isNotNull);

      // 4. Two-finger pinch still zooms even after stylusOnly is enabled,
      // and erasing removes the stroke cleanly.
      final p1 = await tester.startGesture(
        center - const Offset(40, 0),
        pointer: 304,
        kind: PointerDeviceKind.touch,
      );
      final p2 = await tester.startGesture(
        center + const Offset(40, 0),
        pointer: 305,
        kind: PointerDeviceKind.touch,
      );
      await p1.moveBy(const Offset(20, 0));
      await p2.moveBy(const Offset(-20, 0));
      await p1.up();
      await p2.up();
      await tester.pump();
      expect(find.text('100%'), findsOneWidget);

      await tester.tap(find.byTooltip('橡皮擦（划过整笔擦除）'));
      await tester.pump();
      final erase = await tester.startGesture(
        center,
        pointer: 306,
        kind: PointerDeviceKind.stylus,
      );
      await erase.moveBy(const Offset(10, 0));
      await erase.up();
      await tester.pump();

      final undoAfterErase = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.undo),
          matching: find.byType(IconButton),
        ),
      );
      expect(undoAfterErase.onPressed, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'RecentPage uses compact 76dp header with single-tap search on wide tablet',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        TranslationProvider(
          child: const MaterialApp(home: RecentPage()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      final appBarRect = tester.getRect(find.byType(AppBar));
      expect(appBarRect.height, lessThanOrEqualTo(76));
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.byKey(const ValueKey('home-search')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Editor split-screen with scratchpad keeps Toolbar single-row scrollable without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      stows.scratchpadLayout.value = 'side';
      await tester.pumpWidget(
        TranslationProvider(child: MaterialApp(home: Editor())),
      );
      await tester.pump(const Duration(milliseconds: 500));
      final editor = tester.state<EditorState>(find.byType(Editor));
      addTearDown(editor.cancelAutosaveAndMarkSaved);

      await tester.tap(find.byTooltip('展开笔具工具栏'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('打开草稿纸（分屏/浮窗）'));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(StudentScratchpadPanel), findsOneWidget);
      final mainScroll = find.descendant(
        of: find.byType(Toolbar),
        matching: find.byKey(const ValueKey('toolbar-main-scroll')),
      );
      expect(mainScroll, findsOneWidget);
      expect(tester.getRect(mainScroll).height, lessThanOrEqualTo(52));
      expect(tester.takeException(), isNull);
    },
  );
}
