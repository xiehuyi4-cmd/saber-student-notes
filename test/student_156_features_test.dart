import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/canvas_gesture_detector.dart';
import 'package:saber/components/settings/update_manager.dart';
import 'package:saber/components/student_ai/study_note_picker.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/student_ai/study_note_save.dart';
import 'package:saber/data/student_ai/study_review_store.dart';
import 'package:saber/data/student_backup.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/quick_pen_presets.dart';
import 'package:saber/pages/editor/editor.dart';

import 'utils/test_mock_channel_handlers.dart';

Future<void> _pumpUntil(
  WidgetTester tester,
  Finder finder, {
  int maxTries = 60,
}) async {
  for (var i = 0; i < maxTries; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupMockPathProvider();
  setupMockPrinting();
  setupMockWindowManager();
  FlavorConfig.setup();
  setUpAll(() => FileManager.init(shouldWatchRootDirectory: false));

  testWidgets(
    'two-finger tap triggers undo, three-finger tap triggers redo, and pinch drag does not',
    (tester) async {
      var undos = 0;
      var redos = 0;
      final page = EditorPage();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CanvasGestureDetector(
              filePath: '/gesture-tap-test',
              isDrawGesture: (_) => false,
              onInteractionEnd: (_) {},
              onContactCountChanged: (_) {},
              onDrawStart: (_) {},
              onDrawUpdate: (_) {},
              onDrawEnd: (_) {},
              onHovering: () {},
              onHoveringEnd: () {},
              onStylusButtonChanged: (_) {},
              updatePointerData: (_, _) {},
              undo: () => undos++,
              redo: () => redos++,
              pages: [page],
              initialPageIndex: null,
              pageBuilder: (_, _) => const ColoredBox(
                color: Colors.white,
                child: SizedBox(width: 400, height: 600),
              ),
              isTextEditing: () => false,
              placeholderPageBuilder: (_, _) => const ColoredBox(
                color: Colors.white,
                child: SizedBox(width: 400, height: 600),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // 1. Two-finger tap -> undo
      final g1 = await tester.startGesture(
        const Offset(120, 120),
        pointer: 101,
        kind: PointerDeviceKind.touch,
      );
      final g2 = await tester.startGesture(
        const Offset(180, 120),
        pointer: 102,
        kind: PointerDeviceKind.touch,
      );
      await g1.up();
      await g2.up();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(undos, 1);
      expect(redos, 0);

      // 2. Three-finger tap -> redo
      final r1 = await tester.startGesture(
        const Offset(100, 140),
        pointer: 201,
        kind: PointerDeviceKind.touch,
      );
      final r2 = await tester.startGesture(
        const Offset(160, 140),
        pointer: 202,
        kind: PointerDeviceKind.touch,
      );
      final r3 = await tester.startGesture(
        const Offset(220, 140),
        pointer: 203,
        kind: PointerDeviceKind.touch,
      );
      await r1.up();
      await r2.up();
      await r3.up();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(undos, 1);
      expect(redos, 1);

      // 3. Two-finger pinch/drag (> 22px) -> must NOT undo
      final p1 = await tester.startGesture(
        const Offset(120, 200),
        pointer: 301,
        kind: PointerDeviceKind.touch,
      );
      final p2 = await tester.startGesture(
        const Offset(180, 200),
        pointer: 302,
        kind: PointerDeviceKind.touch,
      );
      await p1.moveBy(const Offset(-40, 0));
      await p2.moveBy(const Offset(40, 0));
      await p1.up();
      await p2.up();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(undos, 1);
    },
  );

  test('QuickPenPresetStore activates presets and persists custom slots', () {
    stows.quickPenPresets.value = [];
    final defaults = QuickPenPresetStore.load();
    expect(defaults.length, 4);

    final redPen = defaults[1].activate();
    expect(redPen, isA<Pen>());
    expect((redPen as Pen).color.toARGB32(), const Color(0xFFD32F2F).toARGB32());

    final hl = defaults[3].activate();
    expect(hl, isA<Highlighter>());

    final custom = QuickPenPreset(
      label: '绿笔',
      kind: QuickPenKind.fountain,
      colorValue: Colors.green.toARGB32(),
      size: 7,
    );
    QuickPenPresetStore.saveSlot(0, custom);
    final reloaded = QuickPenPresetStore.load();
    expect(reloaded.first.colorValue, Colors.green.toARGB32());
    expect(reloaded.first.size, 7);
    stows.quickPenPresets.value = [];
  });

  test('StudentBackup packs and restores notes and review items safely', () async {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFUlEQVR4nGP8//8/AzbAhFV00EoAAFbUAw037MyjAAAAAElFTkSuQmCC',
    );
    final savedPath = await saveStudyNote(
      input: '备份测试题',
      result: '备份测试解析',
      sourceImage: png,
      targetNotebookPath: '/错题本/备份验证集',
    );
    final backup = await StudentBackup.createBackupZip();
    expect(backup.noteFileCount, greaterThanOrEqualTo(1));
    expect(backup.reviewFileCount, greaterThanOrEqualTo(1));
    expect(backup.bytes, isNotEmpty);

    // Delete original note, then restore from backup ZIP.
    await FileManager.deleteFile('$savedPath${Editor.extension}', alsoUpload: false);
    expect(FileManager.doesFileExist('$savedPath${Editor.extension}'), isFalse);

    final restored = await StudentBackup.restoreBackupZip(backup.bytes);
    expect(restored.restoredNotes, greaterThanOrEqualTo(1));
    expect(FileManager.doesFileExist('$savedPath${Editor.extension}'), isTrue);

    await FileManager.deleteFile('$savedPath${Editor.extension}', alsoUpload: false);

    // Reject path traversal entries inside malicious ZIPs.
    final malicious = Archive()
      ..addFile(ArchiveFile('notes/../escape.txt', 3, utf8.encode('bad')));
    final badBytes = Uint8List.fromList(ZipEncoder().encode(malicious));
    expect(
      () => StudentBackup.restoreBackupZip(badBytes),
      throwsA(isA<FormatException>()),
    );
  });

  test('UpdateManager points to user repo and recognizes Android ARM64 APK', () async {
    expect(UpdateManager.versionUrl.toString(), contains('xiehuyi4-cmd/saber-student-notes'));
    expect(UpdateManager.apiUrl.toString(), contains('xiehuyi4-cmd/saber-student-notes'));
    expect(UpdateManager.getUpdateStatus(1560000, 1570000), UpdateStatus.updateRecommended);
    expect(UpdateManager.getUpdateStatus(1560000, 1560000), UpdateStatus.upToDate);

    final mockRelease = jsonEncode({
      'assets': [
        {
          'name': 'Saber-1.38.0-1570000-arm64-release.apk',
          'browser_download_url': 'https://example.com/Saber-1.38.0-1570000-arm64-release.apk',
        },
      ],
    });
    final url = await UpdateManager.getLatestDownloadUrl(
      mockRelease,
      TargetPlatform.android,
    );
    expect(url, 'https://example.com/Saber-1.38.0-1570000-arm64-release.apk');
  });

  testWidgets('StudyNotePicker exposes image clipper and open-in-editor review shortcut', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final item = await tester.runAsync(
      () => StudyReviewStore.add(
        category: '错题本',
        subject: '数学',
        tags: const ['高频考点'],
        mastery: StudyMastery.needsReview,
        notePath: '/错题本/数学错题集',
        userNote: '待手写重做',
      ),
    );
    addTearDown(
      () => tester.runAsync(() => StudyReviewStore.deleteItem(item!.id)),
    );

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: StudyNotePicker())),
    );
    await tester.pump();
    expect(find.text('图片/拍照录错题'), findsOneWidget);

    await tester.tap(find.text('复习错题本（二刷）'));
    await _pumpUntil(tester, find.text('打开错题本手写'));
    expect(find.text('打开错题本手写'), findsWidgets);
  });
}
