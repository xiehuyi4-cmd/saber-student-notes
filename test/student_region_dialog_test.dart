import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/student_ai/study_region_dialog.dart';

void main() {
  testWidgets('selecting a rectangle returns a cropped image', (tester) async {
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFUlEQVR4nGP8//8/AzbAhFV00EoAAFbUAw037MyjAAAAAElFTkSuQmCC');
    StudyRegionSelection? selection;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(
      body: TextButton(onPressed: () async {
        selection = await showDialog<StudyRegionSelection>(
          context: context, builder: (_) => StudyRegionDialog(png: png),
        );
      }, child: const Text('打开')),
    ))));
    await tester.tap(find.text('打开'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    final detector = find.byKey(const ValueKey('study-region-drag'));
    final rect = tester.getRect(detector);
    final gesture = await tester.startGesture(rect.topLeft + Offset(rect.width * 0.15, rect.height * 0.15));
    await gesture.moveBy(const Offset(20, 20));
    await gesture.moveTo(rect.topLeft + Offset(rect.width * 0.7, rect.height * 0.7));
    await gesture.up();
    await tester.pump();
    await tester.tap(find.text('使用选区'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(selection, isNotNull);
    expect(selection!.wholePage, isFalse);
    final decoded = await tester.runAsync(() => decodeImageFromList(selection!.bytes));
    expect(decoded!.width, inInclusiveRange(3, 5));
    expect(decoded.height, inInclusiveRange(3, 5));
    decoded.dispose();
  });
}
