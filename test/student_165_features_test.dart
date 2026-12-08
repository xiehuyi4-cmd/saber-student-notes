import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_canvas_background_painter.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/editor/vocab_quick_drawer.dart';
import 'package:saber/components/home/note_selection_bar.dart';
import 'package:saber/components/student_ai/vocab_notebook_view.dart';
import 'package:saber/components/theming/launch_splash_overlay.dart';
import 'package:saber/components/toolbar/pen_feel_dialog.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/student_ai/study_prompts.dart';
import 'package:saber/data/student_ai/vocab_store.dart';
import 'package:saber/data/tools/handwriting_beautifier.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/scribble_eraser.dart';
import 'package:saber/i18n/extensions/canvas_background_pattern_localized.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/home/browse.dart';
import 'package:sbn/canvas_background_pattern.dart';
import 'package:sbn/tool_id.dart';

import 'utils/test_mock_channel_handlers.dart';

Stroke _makeStroke(
  EditorPage page,
  List<Offset> offsets, {
  ToolId toolId = ToolId.fountainPen,
  bool pressureEnabled = false,
  List<double>? pressures,
  double size = 5,
}) {
  final stroke = Stroke(
    color: Colors.black,
    pressureEnabled: pressureEnabled,
    options: StrokeOptions(size: size, isComplete: true),
    pageIndex: 0,
    page: page,
    toolId: toolId,
  );
  for (var i = 0; i < offsets.length; i++) {
    stroke.addPoint(
      offsets[i],
      pressures != null && i < pressures.length ? pressures[i] : null,
    );
  }
  return stroke;
}

List<Offset> _buildScribbleOffsets({
  required double left,
  required double right,
  required double top,
  required double bottom,
  int passes = 5,
  int stepsPerPass = 8,
}) {
  final pts = <Offset>[];
  for (var p = 0; p < passes; p++) {
    final forward = p.isEven;
    final yStart = top + (bottom - top) * (p / passes);
    final yEnd = top + (bottom - top) * ((p + 1) / passes);
    for (var s = 0; s <= stepsPerPass; s++) {
      if (p > 0 && s == 0) continue;
      final t = s / stepsPerPass;
      final x = forward
          ? left + (right - left) * t
          : right - (right - left) * t;
      final y = yStart + (yEnd - yStart) * t;
      pts.add(Offset(x, y));
    }
  }
  return pts;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupMockPathProvider();
  setupMockPrinting();
  setupMockWindowManager();
  FlavorConfig.setup();

  late Directory isolatedRoot;
  late String previousDocsDir;

  setUpAll(() async {
    await FileManager.init(shouldWatchRootDirectory: false);
    previousDocsDir = FileManager.documentsDirectory;
    isolatedRoot = Directory.systemTemp.createTempSync('saber_165_test_');
    FileManager.documentsDirectory = isolatedRoot.path;
  });

  tearDownAll(() {
    FileManager.documentsDirectory = previousDocsDir;
    if (isolatedRoot.existsSync()) {
      isolatedRoot.deleteSync(recursive: true);
    }
  });

  setUp(() {
    stows.handwritingBeautifyLevel.value = .natural;
    stows.scribbleToErase.value = true;
    LaunchSplashOverlay.resetSessionForTesting();
  });

  tearDown(() {
    BrowsePage.overrideChildren = null;
    stows.handwritingBeautifyLevel.value = .natural;
    stows.scribbleToErase.value = true;
    LaunchSplashOverlay.resetSessionForTesting();
  });

  group('Multi-select cancellation', () {
    testWidgets(
      'NoteSelectionBar renders cancel/count/select-all cleanly without narrow overflow',
      (tester) async {
        var cancelled = false;
        var toggledAll = false;
        var toggledPin = false;

        tester.view.physicalSize = const Size(360, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          TranslationProvider(
            child: MaterialApp(
              home: Scaffold(
                body: const SizedBox.expand(),
                bottomNavigationBar: NoteSelectionBar(
                  selectedFiles: const ['/力学作业', '/物理讲义'],
                  allVisibleFiles: const ['/力学作业', '/物理讲义', '/电工练习'],
                  onCancel: () => cancelled = true,
                  onTogglePin: () => toggledPin = true,
                  onToggleSelectAll: () => toggledAll = true,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.text('取消'), findsOneWidget);
        expect(find.text('已选 2 项'), findsOneWidget);
        expect(find.text('全选'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('note_selection_toggle_all_button')),
        );
        await tester.pump();
        expect(toggledAll, isTrue);

        await tester.tap(find.byIcon(Icons.push_pin_outlined));
        await tester.pump();
        expect(toggledPin, isTrue);

        await tester.tap(
          find.byKey(const ValueKey('note_selection_cancel_button')),
        );
        await tester.pump();
        expect(cancelled, isTrue);
      },
    );

    testWidgets(
      'BrowsePage exits multi-select via Cancel button and tapping blank space',
      (tester) async {
        BrowsePage.overrideChildren = DirectoryChildren(
          const [],
          const ['力学作业', '物理讲义'],
        );

        tester.view.physicalSize = const Size(900, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          TranslationProvider(child: const MaterialApp(home: BrowsePage())),
        );
        await tester.pumpAndSettle();

        expect(find.text('力学作业'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('note_selection_cancel_button')),
          findsNothing,
        );

        // Long-press enters selection mode.
        await tester.longPress(find.text('力学作业'));
        await tester.pump();
        expect(
          find.byKey(const ValueKey('note_selection_cancel_button')),
          findsOneWidget,
        );
        expect(find.text('已选 1 项'), findsOneWidget);

        // Tapping Cancel exits selection mode.
        await tester.tap(
          find.byKey(const ValueKey('note_selection_cancel_button')),
        );
        await tester.pump();
        expect(
          find.byKey(const ValueKey('note_selection_cancel_button')),
          findsNothing,
        );

        // Re-enter selection mode, then tap empty space below cards to cancel.
        await tester.longPress(find.text('力学作业'));
        await tester.pump();
        expect(
          find.byKey(const ValueKey('note_selection_cancel_button')),
          findsOneWidget,
        );

        await tester.tapAt(const Offset(620, 680));
        await tester.pump();
        expect(
          find.byKey(const ValueKey('note_selection_cancel_button')),
          findsNothing,
        );
      },
    );
  });

  group('Handwriting beautifier & taper presets', () {
    test('trims backward lift-off hook while preserving short dots', () {
      final strokePts = <PointVector>[
        for (var i = 0; i < 8; i++) PointVector(100 + i * 10.0, 100, 0.5),
        // Tiny backward lift-off hook
        const PointVector(165, 97, 0.2),
      ];
      final trimmed = HandwritingBeautifier.trimTerminalHooks(
        strokePts,
        strokeSize: 5,
      );
      expect(trimmed.length, 8);
      expect(trimmed.last.x, closeTo(170, 0.01));

      // Tiny punctuation dot should stay intact.
      final dotPts = <PointVector>[
        const PointVector(10, 10, 0.5),
        const PointVector(12, 11, 0.5),
        const PointVector(14, 12, 0.5),
        const PointVector(13, 12, 0.4),
      ];
      final untouched = HandwritingBeautifier.trimTerminalHooks(
        dotPts,
        strokeSize: 5,
      );
      expect(untouched.length, dotPts.length);
    });

    test(
      'smooths jitter along straight segments while keeping 90-degree corners sharp',
      () {
        // Horizontal line with alternating +-2.5px hand tremor turning 90 deg down
        // (like Chinese stroke 横折).
        final pts = <PointVector>[
          const PointVector(0, 0, 0.5),
          const PointVector(10, 2.5, 0.5),
          const PointVector(20, -2.5, 0.5),
          const PointVector(30, 2.5, 0.5),
          const PointVector(40, -2.5, 0.5),
          const PointVector(50, 0, 0.5), // Sharp 90-degree corner!
          const PointVector(50, 12, 0.5),
          const PointVector(52, 24, 0.5),
          const PointVector(48, 36, 0.5),
          const PointVector(50, 48, 0.5),
        ];

        final smoothed = HandwritingBeautifier.smoothPreservingCorners(
          pts,
          level: .crisp,
        );

        // Corner at index 5 stays razor-sharp.
        expect(smoothed[5].x, closeTo(50, 0.01));
        expect(smoothed[5].y, closeTo(0, 0.01));

        // Mid-segment tremor drops markedly.
        final rawJitter = pts[2].y.abs() + pts[3].y.abs();
        final smoothedJitter = smoothed[2].y.abs() + smoothed[3].y.abs();
        expect(smoothedJitter, lessThan(rawJitter * 0.55));
      },
    );

    test('smooths pressure spikes and suppresses lift-off blob', () {
      final pts = <PointVector>[
        const PointVector(0, 0, 0.4),
        const PointVector(10, 0, 0.5),
        const PointVector(20, 0, 0.95), // noisy spike
        const PointVector(30, 0, 0.5),
        const PointVector(40, 0, 0.45),
        const PointVector(50, 0, 0.95), // abrupt lift-off spike
      ];

      final polished = HandwritingBeautifier.smoothPressure(
        pts,
        level: .natural,
      );
      expect(polished[2].pressure!, lessThan(0.90));
      expect(polished.last.pressure!, lessThan(0.55));
    });

    test('taper factor round-trips cleanly with asymmetric start/end', () {
      final options = StrokeOptions(size: 5);
      HandwritingBeautifier.applyTaper(options, 0.55);
      expect(options.start.taperEnabled, isTrue);
      expect(options.end.taperEnabled, isTrue);
      expect(options.end.customTaper!, greaterThan(options.start.customTaper!));
      expect(HandwritingBeautifier.readTaperFactor(options), closeTo(0.55, 0.02));

      HandwritingBeautifier.applyTaper(options, 0.0);
      expect(options.start.taperEnabled, isFalse);
      expect(options.end.taperEnabled, isFalse);
      expect(HandwritingBeautifier.readTaperFactor(options), 0.0);
    });

    testWidgets(
      'PenFeelDialog updates beautify level and applies calligraphic taper preset',
      (tester) async {
        final pen = Pen.fountainPen();
        HandwritingBeautifier.applyTaper(pen.options, 0.0);

        await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: PenFeelDialog(pen: pen))),
        );

        await tester.tap(find.text('秀丽钢笔'));
        await tester.pump();
        expect(pen.options.start.taperEnabled, isTrue);
        expect(pen.options.end.taperEnabled, isTrue);
        expect(
          HandwritingBeautifier.readTaperFactor(pen.options),
          closeTo(0.55, 0.02),
        );

        await tester.tap(find.text('清晰工整'));
        await tester.pump();
        expect(stows.handwritingBeautifyLevel.value, HandwritingBeautifyLevel.crisp);
      },
    );
  });

  group('Goodnotes scribble-to-erase', () {
    test('erases only covered strokes and leaves distant strokes untouched', () {
      final page = EditorPage(size: const Size(1000, 1400));
      addTearDown(page.dispose);

      final target = _makeStroke(page, [
        for (var i = 0; i < 10; i++) Offset(200 + i * 8.0, 220),
      ]);
      final distant = _makeStroke(page, [
        for (var i = 0; i < 10; i++) Offset(620 + i * 8.0, 220),
      ]);

      final scribble = _makeStroke(
        page,
        _buildScribbleOffsets(left: 192, right: 280, top: 205, bottom: 238),
      );

      expect(ScribbleEraser.isScribbleGesture(scribble), isTrue);
      final toErase = ScribbleEraser.findStrokesToErase(
        scribble,
        [target, distant],
      );
      expect(toErase, [target]);
    });

    test('never triggers on blank space with no underlying ink', () {
      final page = EditorPage(size: const Size(1000, 1400));
      addTearDown(page.dispose);

      final scribble = _makeStroke(
        page,
        _buildScribbleOffsets(left: 100, right: 190, top: 100, bottom: 140),
      );
      expect(ScribbleEraser.isScribbleGesture(scribble), isTrue);
      expect(ScribbleEraser.findStrokesToErase(scribble, const []), isEmpty);
    });

    test('rejects Chinese 之, math W, circle, straight line, and ShapePen', () {
      final page = EditorPage(size: const Size(1000, 1400));
      addTearDown(page.dispose);

      final underlying = _makeStroke(page, [
        for (var i = 0; i < 10; i++) Offset(120 + i * 10.0, 140),
      ]);

      // Chinese 之-like stroke
      final zhi = _makeStroke(page, const [
        Offset(120, 110),
        Offset(150, 110),
        Offset(180, 110),
        Offset(155, 132),
        Offset(128, 152),
        Offset(150, 158),
        Offset(180, 164),
        Offset(210, 168),
        Offset(235, 170),
        Offset(250, 170),
      ]);
      expect(ScribbleEraser.isScribbleGesture(zhi), isFalse);

      // Math W stroke
      final letterW = _makeStroke(page, const [
        Offset(100, 100),
        Offset(110, 130),
        Offset(120, 160),
        Offset(132, 132),
        Offset(144, 105),
        Offset(156, 132),
        Offset(168, 160),
        Offset(180, 130),
        Offset(192, 100),
        Offset(196, 95),
      ]);
      expect(ScribbleEraser.isScribbleGesture(letterW), isFalse);

      // Circle
      final circle = _makeStroke(page, [
        for (var i = 0; i <= 24; i++)
          Offset(
            160 + 35 * math.cos(i / 24 * 2 * math.pi),
            140 + 35 * math.sin(i / 24 * 2 * math.pi),
          ),
      ]);
      expect(ScribbleEraser.isScribbleGesture(circle), isFalse);

      // Single cross-out line
      final line = _makeStroke(page, [
        for (var i = 0; i < 12; i++) Offset(100 + i * 12.0, 140),
      ]);
      expect(ScribbleEraser.isScribbleGesture(line), isFalse);

      // ShapePen should never scribble-erase
      final shapeZigzag = _makeStroke(
        page,
        _buildScribbleOffsets(left: 115, right: 215, top: 120, bottom: 160),
        toolId: ToolId.shapePen,
      );
      expect(
        ScribbleEraser.findStrokesToErase(shapeZigzag, [underlying]),
        isEmpty,
      );
    });
  });

  group('Calligraphy launch splash overlay', () {
    testWidgets('plays briefly and auto-dismisses to expose underlying workspace', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: LaunchSplashOverlay(
            forceShowForTesting: true,
            child: Scaffold(body: Center(child: Text('Home Workspace'))),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('launch_splash_overlay')), findsOneWidget);
      expect(find.text('Saber'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pump();
      expect(find.byKey(const ValueKey('launch_splash_overlay')), findsNothing);
      expect(find.text('Home Workspace'), findsOneWidget);
    });

    testWidgets('tapping immediately skips the splash overlay', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: LaunchSplashOverlay(
            forceShowForTesting: true,
            child: Scaffold(body: Center(child: Text('Home Workspace'))),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('launch_splash_overlay')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(find.byKey(const ValueKey('launch_splash_overlay')), findsNothing);
    });

    testWidgets('honors reduced motion with fast gentle fade-out', (tester) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: LaunchSplashOverlay(
              forceShowForTesting: true,
              child: Scaffold(body: Center(child: Text('Home Workspace'))),
            ),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('launch_splash_overlay')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 280));
      await tester.pump();
      expect(find.byKey(const ValueKey('launch_splash_overlay')), findsNothing);
    });
  });

  group('English major vocab flashcards, AI prompts & paper templates', () {
    test('VocabStore persists, deduplicates, exports Anki TSV, and parses AI markdown', () async {
      final first = await VocabStore.addQuick(
        term: 'ubiquitous',
        phonetic: '/juːˈbɪkwɪtəs/',
        partOfSpeech: 'adj.',
        meaning: '无处不在的；随处可见的',
        collocations: 'ubiquitous presence',
        exampleSentence: 'Smartphones have become ubiquitous on campus.',
        sourceNotePath: '/英语精读/Unit1',
        sourcePageIndex: 2,
      );
      expect(first.term, 'ubiquitous');

      // Case-insensitive merge updates existing entry instead of duplicating.
      await VocabStore.addQuick(
        term: 'Ubiquitous',
        meaning: '无处不在的；普遍存在的',
      );
      final all = await VocabStore.loadAll();
      expect(all.length, 1);
      expect(all.single.meaning, '无处不在的；普遍存在的');
      expect(VocabStore.dueCount.value, 1);

      await VocabStore.updateMastery(all.single.id, VocabMastery.mastered);
      expect(VocabStore.dueCount.value, 0);

      final tsv = VocabStore.exportAnkiTsv(all);
      expect(tsv.trim().split('\t').length, 3);
      expect(tsv, contains('ubiquitous'));
      expect(tsv, contains('saber-vocab'));

      final parsed = VocabStore.parseVocabFromAiMarkdown(
        '### 核心词汇\n'
        '- **in light of** (phr.): 鉴于；考虑到\n'
        '- **nuance** (/ˈnjuːɑːns/) (n.): 细微差别\n',
      );
      expect(parsed.length, 2);
      expect(parsed[0].term, 'in light of');
      expect(parsed[0].pos, 'phr.');
      expect(parsed[1].term, 'nuance');
      expect(parsed[1].phonetic, '/ˈnjuːɑːns/');

      await VocabStore.delete(all.single.id);
      expect(await VocabStore.loadAll(), isEmpty);
    });

    testWidgets(
      'VocabQuickDrawer saves inline and VocabNotebookView supports flashcard spoiler masking',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: VocabQuickDrawer(
                notePath: '/英语精读/文学选读',
                currentPageIndex: 0,
              ),
            ),
          ),
        );
        await tester.pump();

        await tester.enterText(find.byType(TextField).at(0), 'ephemeral');
        await tester.enterText(find.byType(TextField).at(1), '短暂的；转瞬即逝的');
        await tester.tap(find.text('记入生词本（第 1 页）'));
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
          if (find.text('本文生词 (1)').evaluate().isNotEmpty) break;
        }

        expect(find.text('ephemeral'), findsOneWidget);
        expect(find.text('本文生词 (1)'), findsOneWidget);

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: VocabNotebookView())),
        );
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
          if (find.text('ephemeral').evaluate().isNotEmpty) break;
        }

        expect(find.text('ephemeral'), findsOneWidget);
        expect(find.text('短暂的；转瞬即逝的'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('vocab_flashcard_toggle')));
        await tester.pump();
        expect(find.text('轻点翻开释义与语境例句'), findsOneWidget);
        expect(find.text('短暂的；转瞬即逝的'), findsNothing);

        await tester.tap(find.text('轻点翻开释义与语境例句'));
        await tester.pump();
        expect(find.text('短暂的；转瞬即逝的'), findsOneWidget);
      },
    );

    test('English paper templates & AI reading prompts meet invariants', () {
      for (final pattern in const [
        CanvasBackgroundPattern.englishReading,
        CanvasBackgroundPattern.vocabDictation,
        CanvasBackgroundPattern.englishFourLine,
      ]) {
        expect(CanvasBackgroundPattern.fromName(pattern.name), pattern);
        expect(pattern.localizedName, isNotEmpty);
        final elements = CanvasBackgroundPainter.getPatternElements(
          pattern: pattern,
          size: const Size(1000, 1400),
          lineHeight: 40,
        ).toList();
        expect(elements, isNotEmpty);
      }

      for (final task in const [
        StudyTask.englishSentenceAnalysis,
        StudyTask.englishTranslationPolish,
      ]) {
        final prompt = makeStudyPrompt(task, 'To be, or not to be.');
        expect(prompt, contains('待补充'));
        expect(prompt, contains('不要编造'));
      }
    });
  });
}
