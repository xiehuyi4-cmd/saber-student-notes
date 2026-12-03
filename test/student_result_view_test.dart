import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/student_ai/study_result_view.dart';

void main() {
  testWidgets('renders formula delimiters and retains surrounding text', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
      body: StudyResultView(text: r'结果：$\frac{1}{2}$，单位 m。'),
    )));
    expect(find.byType(Math), findsOneWidget);
    expect(find.textContaining('结果：'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
