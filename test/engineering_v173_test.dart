import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/editor/engineering_tools.dart';
import 'package:saber/data/editor/engineering_figure.dart';

void main() {
  test('vertical beam reactions balance force and moment about A', () {
    const example = SimplySupportedBeam();
    expect(example.left, 8);
    expect(example.right, 4);
    for (final distance in [0.0, .5, 2.75, 5.5, 6.0]) {
      final beam = SimplySupportedBeam(distance: distance, load: 7.5);
      expect(beam.left + beam.right, closeTo(beam.load, 1e-9));
      expect(beam.right * beam.span, closeTo(beam.load * distance, 1e-9));
      final reverse = SimplySupportedBeam(
        distance: beam.span - distance,
        load: beam.load,
      );
      expect(beam.left, closeTo(reverse.right, 1e-9));
    }
  });

  test('drafting angle snaps by 15 degrees and expands rotated bounds', () {
    expect(snapEngineeringAngle(-44), -45);
    expect(snapEngineeringAngle(88), 90);
    expect(snapEngineeringAngle(88, snap: false), 88);
    const original = EngineeringFigure(DiagramType.dimension);
    const rotated = EngineeringFigure(DiagramType.dimension, rotation: 90);
    expect(rotated.bounds.width, closeTo(original.bounds.height, 1e-9));
    expect(rotated.bounds.height, closeTo(original.bounds.width, 1e-9));
  });

  test('graph labels and samples use the same scaling and offset', () {
    const curve = EngineeringFigure(DiagramType.parabola, value: -.5, shift: 2);
    expect(curve.equation, 'y = -0.5x² + 2');
    expect(curve.evaluate(2), 0);
    expect(curve.evaluate(-2), 0);
    const wave = EngineeringFigure(DiagramType.sine, value: 2, shift: -1);
    expect(wave.evaluate(math.pi / 2), closeTo(1, 1e-9));
    expect(wave.equation, 'y = 2sin(x) − 1');
    expect(engineeringNumber(100), '100');
    expect(engineeringNumber(-.00001), '0');
  });

  testWidgets('engineering preview and PNG share a transparent scene', (
    tester,
  ) async {
    await tester.runAsync(() async {
      const figure = EngineeringFigure(
        DiagramType.force,
        label: 'P',
        scale: .5,
      );
      final png = await figure.png();
      final image = await decodeImageFromList(png);
      try {
        expect(image.width, (figure.bounds.width * 1.5).ceil());
        expect(image.height, (figure.bounds.height * 1.5).ceil());
        final pixels = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        expect(pixels!.getUint8(3), 0);
        final middle =
            (image.height / 2 + 14 * 1.5).floor() * image.width +
            image.width ~/ 2;
        expect(pixels.getUint8(middle * 4 + 3), greaterThan(0));
      } finally {
        image.dispose();
      }
    });
  });

  for (final width in [400.0, 1024.0]) {
    testWidgets('engineering tools adapt to $width logical pixels', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 680);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showEngineeringTools(context),
                child: const Text('打开工具'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开工具'));
      await tester.pumpAndSettle();
      expect(find.text('简支梁'), findsOneWidget);
      expect(find.text('A 端 8 kN    B 端 4 kN'), findsOneWidget);
      await tester.tap(find.text('尺规'));
      await tester.pumpAndSettle();
      expect(find.text('尺寸标注'), findsOneWidget);
      await tester.tap(find.text('函数'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('正弦'));
      await tester.pumpAndSettle();
      expect(find.text('y = sin(x)'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('关闭工程工具'));
      await tester.pumpAndSettle();
      expect(find.text('工程工具'), findsNothing);
    });
  }
}
