import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/editor/focus_writing.dart';
import 'package:saber/components/toolbar/pen_feel_dialog.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/_tool.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/ink_profiles.dart';
import 'package:saber/data/tools/memory_tape.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pencil.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlavorConfig.setup();

  setUp(() {
    stows.inkProfiles.value = '';
    stows.inkDock.value = '';
    stows.focusLeftHanded.value = false;
    stows.focusCalibratedIntro.value = false;
    Pen.currentPen = Pen.fountainPen();
    MemoryTape.resetForTesting();
  });

  test('each of the six pens restores its own width and color', () {
    final saved = <String, (int, double)>{};
    for (final (i, item) in InkProfiles.tools.indexed) {
      final pen = InkProfiles.activate(item.id);
      pen.options.size = pen is Highlighter ? 40 : 2.0 + i;
      InkProfiles.setColor(pen, Color(0xFF002030 + i));
      saved[item.id] = (pen.color.toARGB32(), pen.options.size);
    }
    // Reconstruct the tools as on a new editor session.
    Pen.currentPen = Pen.fountainPen();
    Pencil.currentPencil = Pencil();
    Highlighter.currentHighlighter = Highlighter();
    for (final item in InkProfiles.tools.reversed) {
      final pen = InkProfiles.activate(item.id);
      expect(InkProfiles.toolbarId(pen), item.id);
      expect((pen.color.toARGB32(), pen.options.size), saved[item.id]);
    }
    expect(saved, hasLength(6));
  });

  test('replaying pen samples never replaces raw input or editor ink', () {
    final pen = InkProfiles.activate('gel');
    final raw = [
      for (var i = 0; i < 24; i++)
        PointVector(i * 2.0, i.isEven ? 5.2 : 4.8, 0.22 + i * 0.02),
    ];
    final before = raw.map((p) => (p.x, p.y, p.pressure)).toList();
    final ink = Pen.currentStroke;
    final polished = pen.previewSamples(raw);
    expect(polished, isNotEmpty);
    expect(identical(polished, raw), isFalse);
    expect(raw.map((p) => (p.x, p.y, p.pressure)), orderedEquals(before));
    expect(Pen.currentStroke, same(ink));
  });

  test('tape alpha is retained for drawing but never saved as an ordinary marker', () {
    final pen = InkProfiles.activate('highlighter');
    MemoryTape.isTapeModeEnabled.value = true;
    InkProfiles.setColor(pen, const Color(0xFF33DD66));
    expect(pen.color.toARGB32() >> 24, MemoryTape.tapeAlpha);
    expect(Highlighter().color.toARGB32() >> 24, Highlighter.alpha);
  });

  test('invalid preference data recovers and dock coordinates are bounded', () {
    stows.inkProfiles.value = 'bad json';
    final pen = InkProfiles.activate('rapid');
    expect(InkProfiles.active(pen), 'rapid');
    InkDock.save(0.38, true);
    expect(InkDock.current.x, closeTo(0.38, 0.0001));
    expect(InkDock.current.bottom, isTrue);
    stows.inkDock.value = 'Infinity,bottom';
    expect(InkDock.current.x, isNull);
    stows.inkDock.value = '-17,top';
    expect(InkDock.current.x, -1);
  });

  testWidgets('live dual preview accepts the pen, ignores touch and clears', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: PenFeelDialog(pen: Pen.fountainPen())),
    ));
    final panel = find.byKey(const ValueKey('ink-comparison'));
    expect(find.text('原始笔迹'), findsOneWidget);
    expect(find.text('美化预览'), findsOneWidget);
    final start = tester.getCenter(panel) - const Offset(130, 10);
    await tester.tapAt(start);
    await tester.pump();
    expect(find.byTooltip('清空试写'), findsNothing);
    final stylus = await tester.startGesture(start, kind: PointerDeviceKind.stylus);
    for (var i = 0; i < 8; i++) {
      await stylus.moveBy(const Offset(4, 2));
    }
    await stylus.up();
    await tester.pump();
    await tester.tap(find.byTooltip('清空试写'));
    await tester.pump();
    expect(find.byTooltip('清空试写'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('focus controls keep marker active and expose drawing actions', (tester) async {
    tester.view.physicalSize = const Size(1210, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final position = ValueNotifier<Offset?>(null);
    addTearDown(position.dispose);
    final calls = <String>[];
    Tool selected = Pen.currentPen;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: StatefulBuilder(
        builder: (_, update) => FocusWriting(
          position: position,
          writeEnlarged: (_, _) {},
          studio: calls.add,
          partial: false,
          recording: false,
          playing: false,
          tool: selected,
          choose: (value) => update(() => selected = value),
          undo: null,
          redo: null,
          exit: () {},
          scratchpad: () {},
          scratchpadOpen: true,
          page: '1/2',
          pages: () {},
          onPractice: () => calls.add('practice'),
        ),
      )),
    ));
    final tools = find.byKey(const ValueKey('focus-tools'));
    expect(tester.getSize(tools).height, inInclusiveRange(56, 60));
    expect(tester.getCenter(tools).dx, closeTo(605, 1));
    expect(find.text('自动铅笔'), findsNothing);
    expect(find.text('首次试写 · 匹配我的笔感'), findsNothing);
    await tester.tap(find.byTooltip('笔盒'));
    await tester.pumpAndSettle();
    for (final item in InkProfiles.tools) {
      expect(find.byKey(ValueKey('ink-${item.id}')), findsOneWidget);
    }
    await tester.tap(find.text('自动铅笔'));
    await tester.pumpAndSettle();
    expect(selected, isA<Pencil>());
    await tester.tap(find.byTooltip('荧光笔'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('薄荷绿'));
    await tester.pumpAndSettle();
    expect(selected, isA<Highlighter>());
    expect((selected as Pen).color.toARGB32(), 0x6465D9AC);
    await tester.tap(find.byTooltip('橡皮'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('局部'));
    await tester.tap(find.text('遮住重做'));
    await tester.tap(find.byTooltip('书写选项'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('学习与纸张工具'));
    await tester.pumpAndSettle();
    expect(calls, ['erase', 'practice', 'workshop']);
    await tester.tap(find.byTooltip('笔盒'));
    await tester.pumpAndSettle();
    expect(selected, isA<Pencil>());
    await tester.tap(find.byTooltip('笔盒'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('速记笔'));
    await tester.pumpAndSettle();
    expect(InkProfiles.toolbarId(selected as Pen), 'rapid');
    tester.view.physicalSize = const Size(360, 680);
    stows.focusLeftHanded.value = true;
    await tester.pumpAndSettle();
    expect(tester.getRect(tools).width, lessThanOrEqualTo(340));
    await tester.tap(find.byTooltip('笔盒'));
    await tester.pumpAndSettle();
    expect(find.text('签字笔'), findsOneWidget);
    await tester.tap(find.text('签字笔'));
    await tester.pumpAndSettle();
    expect(InkProfiles.toolbarId(selected as Pen), 'signature');
    expect(tester.takeException(), isNull);
  });
}
