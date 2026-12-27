import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:one_dollar_unistroke_recognizer/one_dollar_unistroke_recognizer.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/navbar/responsive_navbar.dart';
import 'package:saber/components/student_ai/handwriting_recognition_dialog.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/components/toolbar/pen_feel_dialog.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/note_progress_store.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/student_ai/study_review_store.dart';
import 'package:saber/data/student_ai/vocab_store.dart';
import 'package:saber/data/tools/handwriting_beautifier.dart';
import 'package:saber/data/tools/hold_to_shape.dart';
import 'package:saber/data/tools/memory_tape.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:saber/pages/home/recent_notes.dart';
import 'package:sbn/font_fallbacks.dart';
import 'package:sbn/tool_id.dart';

import 'utils/test_mock_channel_handlers.dart';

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
    isolatedRoot = Directory.systemTemp.createTempSync('saber_166_test_');
    FileManager.documentsDirectory = isolatedRoot.path;
    await LocaleSettings.setLocale(AppLocale.zhHansCn);
  });

  tearDownAll(() {
    FileManager.documentsDirectory = previousDocsDir;
    if (isolatedRoot.existsSync()) {
      isolatedRoot.deleteSync(recursive: true);
    }
  });

  setUp(() {
    stows.noteProgressJson.value = '{}';
    stows.openDocumentTabs.value = [];
    stows.recentFiles.value = [];
    stows.pinnedNotes.value = [];
    stows.calligraphyNibProfile.value = .roundPen;
    stows.stylusPressureCurve.value = .balanced;
    stows.handwritingBeautifyLevel.value = .natural;
    StudyReviewStore.pendingCount.value = 0;
    VocabStore.dueCount.value = 0;
    MemoryTape.resetForTesting();
  });

  group('Home Hero Card, Dual-Source Review Strip & Subject Cards', () {
    test('NoteProgressStore caches, clamps, renames, and manages tabs cleanly', () {
      NoteProgressStore.record(
        filePath: '电子电工/电路图笔记/',
        pageIndex: 11,
        totalPages: 24,
      );
      final entry = NoteProgressStore.of('/电子电工/电路图笔记');
      expect(entry, isNotNull);
      expect(entry!.displayPage, 12);
      expect(entry.totalPages, 24);
      expect(entry.percent, 50);

      NoteProgressStore.registerOpenTab('/电子电工/电路图笔记');
      NoteProgressStore.registerOpenTab('/大学物理/普通物理');
      expect(stows.openDocumentTabs.value.length, 2);

      NoteProgressStore.rename('/电子电工/电路图笔记', '/电子电工/模电讲义');
      expect(NoteProgressStore.of('/电子电工/电路图笔记'), isNull);
      expect(NoteProgressStore.of('/电子电工/模电讲义')?.percent, 50);
      expect(stows.openDocumentTabs.value, contains('/电子电工/模电讲义'));
    });

    testWidgets(
      'Populated Home renders Continue-Studying Hero Card, real dual-source review counts, and subject cards across wide/narrow/dark/reduced-motion',
      (tester) async {
        await tester.runAsync(() async {
          for (final folder in const ['大学物理', '理论力学', '电子电工']) {
            await FileManager.createFolder('/$folder');
          }
          const notes = [
            '/电子电工/电工电子 电路图笔记',
            '/大学物理/普通物理学 第8版 下册',
            '/电子电工/电工电子 练习卷A',
            '/理论力学/理论力学 巩固卷B',
          ];
          for (final note in notes.reversed) {
            await FileManager.writeFile(
              '$note${Editor.extension}',
              Uint8List.fromList([1, 2, 3, 4]),
              awaitWrite: true,
            );
          }
        });

        NoteProgressStore.record(
          filePath: '/电子电工/电工电子 电路图笔记',
          pageIndex: 11,
          totalPages: 24,
        );
        StudyReviewStore.pendingCount.value = 12;
        VocabStore.dueCount.value = 8;

        for (final size in const [
          Size(1280, 800),
          Size(390, 844),
          Size(320, 740),
        ]) {
          for (final brightness in Brightness.values) {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);

            final theme = SaberTheme.createThemeFromSeed(
              const Color(0xFF2563EB),
              brightness,
              TargetPlatform.android,
            );

            await tester.runAsync(() async {
              await tester.pumpWidget(
                MediaQuery(
                  data: const MediaQueryData(disableAnimations: true),
                  child: TranslationProvider(
                    child: MaterialApp(
                      theme: theme,
                      home: const ResponsiveNavbar(body: RecentPage()),
                    ),
                  ),
                ),
              );
              await Future<void>.delayed(const Duration(milliseconds: 60));
            });
            await tester.pump(const Duration(milliseconds: 200));

            StudyReviewStore.pendingCount.value = 12;
            VocabStore.dueCount.value = 8;
            await tester.pump();

            expect(
              find.byKey(const ValueKey('home-hero-card')),
              findsOneWidget,
            );
            expect(find.text('继续上次学习'), findsOneWidget);
            expect(find.text('电工电子 电路图笔记'), findsOneWidget);
            expect(find.text('上次看到第 12 / 24 页'), findsOneWidget);
            final position = find.descendant(
              of: find.byKey(const ValueKey('home-hero-card')),
              matching: find.byType(LinearProgressIndicator),
            );
            expect(tester.widget<LinearProgressIndicator>(position).value, 0.5);
            expect(
              find.text('今日待复习 · 12 道错题，8 个生词'),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey('home-create-note')),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey('home-import-note')),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey('home-open-study')),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey('home-create-subject')),
              findsOneWidget,
            );
            expect(tester.takeException(), isNull);
          }
        }
      },
    );
  });

  group('Handwriting stroke physics, adaptive taper & calligraphic nibs', () {
    test('simulated-pressure corner stroke never wipes points on lift-off', () {
      final page = EditorPage(size: const Size(1000, 1400));
      addTearDown(page.dispose);
      // Finger / null-pressure Chinese 横折 stroke with simulatePressure: true
      final stroke = Stroke(
        color: Colors.black,
        pressureEnabled: true,
        options: StrokeOptions(size: 5, simulatePressure: true),
        pageIndex: 0,
        page: page,
        toolId: ToolId.fountainPen,
      );
      const pts = [
        Offset(100, 100),
        Offset(120, 100),
        Offset(140, 100),
        Offset(160, 100),
        Offset(160, 120),
        Offset(160, 140),
        Offset(160, 160),
      ];
      for (final pt in pts) {
        stroke.addPoint(pt);
      }
      stroke.options.isComplete = true;
      stroke.markPolygonNeedsUpdating();

      final polygon = stroke.highQualityPolygon;
      expect(polygon, isNotEmpty);
      expect(stroke.length, greaterThanOrEqualTo(4));
    });

    test('adapts taper proportionally so short dots/subscripts stay full while long strokes taper', () {
      final base = StrokeOptions(size: 6, isComplete: true);
      HandwritingBeautifier.applyTaper(base, 0.85);

      // Tiny subscript/dot (~9px arc length)
      const shortDot = [
        PointVector(10, 10, 0.5),
        PointVector(14, 11, 0.5),
        PointVector(18, 12, 0.5),
      ];
      final adaptedShort = HandwritingBeautifier.adaptOptionsForStroke(
        base,
        shortDot,
        toolId: ToolId.fountainPen,
      );
      expect(adaptedShort.end.customTaper!, lessThan(4.0));

      // Long expressive stroke (~140px arc length)
      final longStroke = [
        for (var i = 0; i < 15; i++) PointVector(10 + i * 10.0, 20, 0.5),
      ];
      final adaptedLong = HandwritingBeautifier.adaptOptionsForStroke(
        base,
        longStroke,
        toolId: ToolId.fountainPen,
        hasCorners: true,
      );
      expect(adaptedLong.end.customTaper!, greaterThan(20.0));
      // Corner-bearing stroke caps internal streamline while base stays intact.
      expect(adaptedLong.streamline, lessThanOrEqualTo(0.28));
    });

    test('35-degree chisel nib modulates horizontal thinner than vertical and 45-deg right-falling stroke', () {
      final horiz = RealtimeStrokeStabilizer.chiselFactorForSegment(
        Offset.zero,
        const Offset(40, 0),
      );
      final vert = RealtimeStrokeStabilizer.chiselFactorForSegment(
        Offset.zero,
        const Offset(0, 40),
      );
      final naStroke = RealtimeStrokeStabilizer.chiselFactorForSegment(
        Offset.zero,
        const Offset(30, 30),
      );
      expect(horiz, lessThan(vert));
      expect(horiz, lessThan(naStroke));
      expect(
        StylusPressureCurve.lightEffortless.map(0.25),
        greaterThan(StylusPressureCurve.firmControl.map(0.25)),
      );
    });

    test('velocity-assisted exit flick tapers terminal pressure cleanly', () {
      final pts = <PointVector>[
        const PointVector(0, 0, 0.6),
        const PointVector(8, 0, 0.6),
        const PointVector(16, 0, 0.6),
        const PointVector(24, 0, 0.6),
        const PointVector(42, 4, 0.58),
        const PointVector(68, 12, 0.56), // fast exit flick
      ];
      final tapered = HandwritingBeautifier.applyVelocityExitTaper(
        pts,
        strokeSize: 5,
      );
      expect(tapered.last.pressure!, lessThan(pts.last.pressure! * 0.75));
    });

    testWidgets('PenFeelDialog applies Gel Bullet and 35° Chisel presets', (
      tester,
    ) async {
      final pen = Pen.fountainPen();
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: PenFeelDialog(pen: pen))),
      );

      await tester.tap(find.text('子弹中性笔').first);
      await tester.pump();
      expect(stows.calligraphyNibProfile.value, CalligraphyNibProfile.gelBullet);
      expect(
        stows.stylusPressureCurve.value,
        StylusPressureCurve.lightEffortless,
      );

      await tester.tap(find.text('35° 扁尖硬笔').first);
      await tester.pump();
      expect(stows.calligraphyNibProfile.value, CalligraphyNibProfile.chisel35);
      expect(tester.takeException(), isNull);
    });
  });

  group('Engineering one-stroke arrows, angle snap & Memory Tape', () {
    test('detects one-stroke arrow, snaps 45°/90° vectors, and converts to 5-point vector arrow', () {
      expect(
        snapEngineeringEndpoint(
          const Offset(100, 100),
          Offset(100 + 80 * math.cos(47 * math.pi / 180), 100 + 80 * math.sin(47 * math.pi / 180)),
        ).dx,
        closeTo(100 + 80 * math.cos(45 * math.pi / 180), 0.5),
      );

      final page = EditorPage(size: const Size(1000, 1400));
      addTearDown(page.dispose);
      final arrowStroke = Stroke(
        color: Colors.black,
        pressureEnabled: false,
        options: StrokeOptions(size: 4),
        pageIndex: 0,
        page: page,
        toolId: ToolId.fountainPen,
      );
      // Straight shaft from (100, 200) -> (260, 200) then backward barb to (232, 182)
      for (var i = 0; i <= 10; i++) {
        arrowStroke.addPoint(Offset(100 + i * 16.0, 200));
      }
      arrowStroke.addPoint(const Offset(246, 191));
      arrowStroke.addPoint(const Offset(232, 182));

      final arrow = HoldToShapeTracker.detectOneStrokeArrow(arrowStroke);
      expect(arrow, isNotNull);
      expect(arrow!.tail.dx, closeTo(100, 0.1));
      expect(arrow.tip.dx, closeTo(260, 0.5));
      expect(arrow.tip.dy, closeTo(200, 0.5));

      final shape = RecognizedUnistroke(
        DefaultUnistrokeNames.line,
        1.0,
        originalPoints: [arrow.tail, arrow.tip],
        referenceUnistrokes: default$1Unistrokes,
      );
      final converted = convertDetectedShapeToStroke(
        arrowStroke,
        shape,
        detectedArrow: arrow,
      );
      expect(converted.length, 5);
    });

    test('MemoryTape encodes tape strokes, hit-tests tap points, and toggles reveal states', () {
      final page = EditorPage(size: const Size(1000, 1400));
      addTearDown(page.dispose);

      final tape = Stroke(
        color: MemoryTape.encodeTapeColor(Colors.amber),
        pressureEnabled: false,
        options: StrokeOptions(size: 36, isComplete: true),
        pageIndex: 0,
        page: page,
        toolId: ToolId.highlighter,
      )
        ..addPoint(const Offset(120, 300))
        ..addPoint(const Offset(320, 300));

      expect(MemoryTape.isTapeStroke(tape), isTrue);
      expect(MemoryTape.isRevealed(tape), isFalse);

      final hit = MemoryTape.hitTestTape([tape], const Offset(210, 306));
      expect(hit, same(tape));

      expect(MemoryTape.toggleReveal(tape), isTrue);
      expect(MemoryTape.isRevealed(tape), isTrue);

      MemoryTape.setPageRevealed([tape], false);
      expect(MemoryTape.isRevealed(tape), isFalse);
    });
  });

  group('CJK typography stacks & transparent ink-matched paste-back', () {
    test('font stacks include HyperOS MiSans, CJK sans/serif, and Kaiti fallbacks', () {
      expect(saberSansSerifFontFallbacks, contains('MiSans'));
      expect(saberSansSerifFontFallbacks, contains('Noto Sans CJK SC'));
      expect(saberSerifFontFallbacks, contains('Noto Serif CJK SC'));
      expect(saberHandwritingFontFallbacks, contains('KaiTi'));
    });

    test('dominantInkColorFor inherits pen ink color and guards against white ink', () {
      final page = EditorPage(size: const Size(1000, 1400));
      addTearDown(page.dispose);
      final blueStroke = Stroke(
        color: const Color(0xFF1E40AF),
        pressureEnabled: false,
        options: StrokeOptions(size: 4),
        pageIndex: 0,
        page: page,
        toolId: ToolId.fountainPen,
      )..addPoint(const Offset(10, 10));

      expect(
        HandwritingRecognitionDialog.dominantInkColorFor([blueStroke]),
        const Color(0xFF1E40AF),
      );

      final whiteStroke = Stroke(
        color: Colors.white,
        pressureEnabled: false,
        options: StrokeOptions(size: 4),
        pageIndex: 0,
        page: page,
        toolId: ToolId.fountainPen,
      )..addPoint(const Offset(10, 10));
      expect(
        HandwritingRecognitionDialog.dominantInkColorFor([whiteStroke]),
        const Color(0xFF1C1B19),
      );
    });
  });
}
