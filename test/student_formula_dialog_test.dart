import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/toolbar/selection_bar.dart';
import 'package:saber/i18n/strings.g.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('formula model is downloaded only after consent', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const channel = MethodChannel('org.saberstudent.notes/formula');
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return call.method == 'available' ? false : true;
        });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(TranslationProvider(child: MaterialApp(
      home: Scaffold(body: SelectionBar(duplicateSelection: () {}, deleteSelection: () {})),
    )));
    await tester.tap(find.byTooltip('离线识别公式'));
    await tester.pumpAndSettle();
    expect(calls, ['available']);
    expect(find.textContaining('CC BY-NC-SA 4.0'), findsOneWidget);
    expect(find.text('请先用套索选中手写公式。'), findsOneWidget);
    await tester.tap(find.text('同意并下载'));
    await tester.pumpAndSettle();
    expect(calls, ['available', 'download']);
    expect(find.text('识别'), findsOneWidget);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, '识别')).onPressed, isNull);
  });
}
