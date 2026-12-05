import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/save_indicator.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

import 'utils/test_editor.dart';
import 'utils/test_mock_channel_handlers.dart';

Future<void> _pumpUntilGone(
  WidgetTester tester,
  Finder finder, {
  int maxTries = 120,
}) async {
  for (var i = 0; i < maxTries; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isEmpty) return;
  }
  fail('Timed out waiting for $finder to disappear.');
}

void main() {
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    setupMockPathProvider();
    setupMockPrinting();
    setupMockWindowManager();
    FlavorConfig.setup();
    await FileManager.init(shouldWatchRootDirectory: false);
  });

  testWidgets(
    'tapping back with unsaved stroke saves silently and exits in one tap without SnackBar',
    (tester) async {
      const notePath = '/seamless-exit-test-1';
      addTearDown(() async {
        await FileManager.deleteFile('$notePath${Editor.extension}', alsoUpload: false);
        await FileManager.deleteFile('$notePath${Editor.extension}.p', alsoUpload: false);
      });

      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => Editor(path: notePath),
                    ),
                  ),
                  child: const Text('打开笔记'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开笔记'));
      await tester.pumpAndSettle();

      final editorState = tester.state<EditorState>(find.byType(Editor));
      editorState.drawTestStroke();
      await tester.pump();
      expect(editorState.savingState.value, SavingState.waitingToSave);

      // Tap top-left back button ONCE while changes are pending save.
      await tester.tap(find.byType(SaveIndicator));
      await _pumpUntilGone(tester, find.byType(Editor));

      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('打开笔记'), findsOneWidget);
      expect(FileManager.doesFileExist('$notePath${Editor.extension}'), isTrue);
    },
  );

  testWidgets(
    'system back pop with unsaved stroke saves and pops automatically without SnackBar',
    (tester) async {
      const notePath = '/seamless-exit-test-2';
      addTearDown(() async {
        await FileManager.deleteFile('$notePath${Editor.extension}', alsoUpload: false);
        await FileManager.deleteFile('$notePath${Editor.extension}.p', alsoUpload: false);
      });

      late NavigatorState nav;
      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            home: Builder(
              builder: (context) {
                nav = Navigator.of(context);
                return Scaffold(
                  body: TextButton(
                    onPressed: () => nav.push(
                      MaterialPageRoute<void>(
                        builder: (_) => Editor(path: notePath),
                      ),
                    ),
                    child: const Text('打开笔记'),
                  ),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开笔记'));
      await tester.pumpAndSettle();

      final editorState = tester.state<EditorState>(find.byType(Editor));
      editorState.drawTestStroke();
      await tester.pump();
      expect(editorState.savingState.value, SavingState.waitingToSave);

      // Simulate system Back button / edge swipe ONCE.
      await nav.maybePop();
      await _pumpUntilGone(tester, find.byType(Editor));

      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('打开笔记'), findsOneWidget);
      expect(FileManager.doesFileExist('$notePath${Editor.extension}'), isTrue);
    },
  );
}
