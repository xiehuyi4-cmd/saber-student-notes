import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/student_ai/study_region_dialog.dart';

void main() {
  testWidgets('selecting a rectangle returns a cropped image', (tester) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 100, 100), Paint()..color = Colors.white);
    final picture = recorder.endRecording();
    final image = await picture.toImage(100, 100);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    StudyRegionSelection? selection;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(
      body: TextButton(onPressed: () async {
        selection = await showDialog<StudyRegionSelection>(
          context: context, builder: (_) => StudyRegionDialog(png: data!.buffer.asUint8List()),
        );
      }, child: const Text('打开')),
    ))));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    final detector = find.byKey(const ValueKey('study-region-drag'));
    final rect = tester.getRect(detector);
    final gesture = await tester.startGesture(rect.topLeft + Offset(rect.width * 0.15, rect.height * 0.15));
    await gesture.moveBy(const Offset(20, 20));
    await gesture.moveTo(rect.topLeft + Offset(rect.width * 0.7, rect.height * 0.7));
    await gesture.up();
    await tester.pump();
    await tester.tap(find.text('使用选区'));
    await tester.pumpAndSettle();
    expect(selection, isNotNull);
    expect(selection!.wholePage, isFalse);
    final decoded = await decodeImageFromList(selection!.bytes);
    expect(decoded.width, inInclusiveRange(35, 55));
    expect(decoded.height, inInclusiveRange(35, 55));
    decoded.dispose();
  });
}
