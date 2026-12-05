import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/toolbar/pen_feel_dialog.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/tools/pen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlavorConfig.setup();

  testWidgets('PenFeelDialog applies presets and resets pen stroke feel options', (
    tester,
  ) async {
    final pen = Pen.fountainPen();
    pen.options.smoothing = 0.50;
    pen.options.streamline = 0.50;
    pen.options.thinning = 0.50;

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: PenFeelDialog(pen: pen))),
    );

    await tester.tap(find.text('稳重防抖'));
    await tester.pump();
    expect(pen.options.smoothing, closeTo(0.65, 0.001));
    expect(pen.options.streamline, closeTo(0.72, 0.001));
    expect(pen.options.thinning, closeTo(0.45, 0.001));

    await tester.tap(find.text('钢笔强笔锋'));
    await tester.pump();
    expect(pen.options.thinning, closeTo(0.75, 0.001));

    await tester.tap(find.text('恢复默认'));
    await tester.pump();
    expect(pen.options.smoothing, closeTo(0.50, 0.001));
    expect(pen.options.streamline, closeTo(0.50, 0.001));
    expect(pen.options.thinning, closeTo(0.50, 0.001));
  });
}
