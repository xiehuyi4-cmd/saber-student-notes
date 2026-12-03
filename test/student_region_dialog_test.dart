import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
    await tester.dragFrom(rect.topLeft + Offset(rect.width * 0.2, rect.height * 0.2), Offset(rect.width * 0.5, rect.height * 0.5));
    await tester.pump();
    await tester.tap(find.text('使用选区'));
    await tester.pumpAndSettle();
    expect(selection, isNotNull);
    expect(selection!.wholePage, isFalse);
    final decoded = await decodeImageFromList(selection!.bytes);
    expect(decoded.width, inInclusiveRange(45, 55));
    expect(decoded.height, inInclusiveRange(45, 55));
    decoded.dispose();
  });
}
