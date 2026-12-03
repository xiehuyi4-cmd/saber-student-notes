import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/student_ai/study_prompts.dart';

void main() {
  test('task prompts retain supplied material and request uncertainty', () {
    for (final task in StudyTask.values) {
      final prompt = makeStudyPrompt(task, ' 力矩 M = Fd ');
      expect(prompt, contains('力矩 M = Fd'));
      expect(prompt, contains('待补充'));
      expect(prompt, contains('不要编造'));
    }
    expect(makeStudyPrompt(StudyTask.mistakeReview, 'x'), contains('错误原因'));
    expect(makeStudyPrompt(StudyTask.knowledgeSummary, 'x'), contains('适用条件'));
  });
  test('empty or excessively long input is rejected', () {
    expect(() => makeStudyPrompt(StudyTask.mistakeReview, '   '), throwsArgumentError);
    expect(() => makeStudyPrompt(StudyTask.knowledgeSummary, 'x' * 8001), throwsArgumentError);
  });
}
