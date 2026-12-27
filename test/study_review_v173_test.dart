import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/course_folder_dialog.dart';
import 'package:saber/components/home/review_practice.dart';
import 'package:saber/data/student_ai/study_exam_pdf.dart';
import 'package:saber/data/student_ai/study_review_store.dart';
import 'package:saber/data/student_scratchpad_store.dart';

StudyReviewItem _item(String id, {String subject = '理论力学'}) => StudyReviewItem(
  id: id, createdAt: DateTime(2026, 1, 1),
  category: '错题本', subject: subject, tags: const ['静力学'],
  mastery: .needsReview, notePath: '/练习/力学',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 1, 1, 13, 30);

  test('course folders support optional fall semester and chapter names', () {
    expect(CourseFolderDialog.coursePath('大一上', ' 力学 ', '绪论'), '/大一上/力学/绪论');
    expect(CourseFolderDialog.coursePath('', '力学', ''), '/力学');
    expect(CourseFolderDialog.coursePath('', '../力学', ''), isNull);
    expect(CourseFolderDialog.coursePath('', '力学', '.study_vocab'), isNull);
    expect(CourseFolderDialog.coursePath('', '力学', r'a\b'), isNull);
  });

  test('legacy cards stay due until graded, mastered ones stay archived', () {
    final legacy = StudyReviewItem.fromJson(_item('a').toJson());
    expect(legacy.due(now), isTrue);
    expect(legacy.copyWith(mastery: .mastered).due(now), isFalse);
    expect(legacy.masks, isEmpty);
    expect(legacy.attempts, isEmpty);
  });

  test('review intervals use calendar days, with a same-day retry', () {
    expect(ReviewGrade.blank.nextDue(now), DateTime(2026, 1, 1, 14));
    expect(ReviewGrade.blank.nextDue(DateTime(2026, 1, 1, 23, 58)), DateTime(2026, 1, 1, 23, 59, 59));
    expect(ReviewGrade.approach.nextDue(now), DateTime(2026, 1, 2));
    expect(ReviewGrade.arithmetic.nextDue(now), DateTime(2026, 1, 4));
    expect(ReviewGrade.understood.nextDue(now), DateTime(2026, 1, 8));
    final first = _item('a').withAttempt(ReviewAttempt(now, .fluent, ''));
    expect(first.dueAt, DateTime(2026, 1, 16));
    expect(first.due(now), isFalse);
    expect(first.due(first.dueAt!), isTrue);
    final second = first.withAttempt(ReviewAttempt(first.dueAt!, .fluent, ''));
    expect(second.dueAt, DateTime(2026, 2, 15));
    expect(second.copyWith(userNote: '补充').dueAt, second.dueAt);
  });

  test('same subject and either a matching cause or concept link the cards', () {
    final a = _item('a').withAttempt(ReviewAttempt(now, .approach, '审题'));
    final b = _item('b').copyWith(tags: const []).withAttempt(ReviewAttempt(now, .blank, '审题'));
    final c = _item('c', subject: '大学物理');
    final d = _item('d');
    expect(a.related([a, b, c, d]), [b, d]);
  });

  test('exam deduplicates, prioritizes due cards and diversifies causes', () {
    final a = _item('a').withAttempt(ReviewAttempt(now, .approach, '审题'));
    final b = _item('b').withAttempt(ReviewAttempt(now, .approach, '审题'));
    final c = _item('c').withAttempt(ReviewAttempt(now, .approach, '概念'));
    final d = _item('d').withAttempt(ReviewAttempt(now, .fluent, ''));
    expect(StudyReviewStore.practiceExam([b, a, d, a, c], DateTime(2026, 1, 2), limit: 3), [a, c, b]);
  });

  test('retries persist, concurrent note writes survive, masks export without changing source', () async {
    final dir = Directory.systemTemp.createTempSync('saber-review-173-');
    addTearDown(() => dir.deleteSync(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFUlEQVR4nGP8//8/AzbAhFV00EoAAFbUAw037MyjAAAAAElFTkSuQmCC',
    );
    final item = await StudyReviewStore.add(
      category: '错题本', subject: '力学', tags: const [], mastery: .needsReview,
      notePath: '/题集', imageBytes: png,
    );
    addTearDown(() => StudyReviewStore.deleteItem(item.id));
    final draft = ScratchpadData(pages: [[
      ScratchpadStroke(colorValue: 0xff000000, strokeWidth: 3,
          points: const [Offset(10, 10), Offset(40, 15)]),
    ]]);
    const masks = [Rect.fromLTRB(0.2, 0.1, 0.9, 0.5)];
    await Future.wait([
      StudyReviewStore.recordAttempt(item.id, .arithmetic,
          cause: '符号', draft: draft, masks: masks, at: now),
      StudyReviewStore.updateUserNote(item.id, '注意顺时针'),
    ]);
    final saved = (await StudyReviewStore.loadAll()).firstWhere((v) => v.id == item.id);
    expect(saved.userNote, '注意顺时针');
    expect(saved.attempts.single.grade, ReviewGrade.arithmetic);
    expect(saved.cause, '符号');
    expect(saved.masks, masks);
    expect(saved.dueAt, DateTime(2026, 1, 4));
    final ink = await StudyReviewStore.readSheet(saved.attempts.single);
    expect(ink!.toJson(), draft.toJson());
    final bytes = await StudyExamPdf.generatePdf(items: [saved], title: '考前练习卷', includeSolutions: false);
    expect(ascii.decode(bytes.sublist(0, 4)), '%PDF');
    expect(File(saved.imagePath!).readAsBytesSync(), png);
  });

  testWidgets('practice opens with answers hidden and adapts to narrow displays', (tester) async {
    final item = _item('practice').copyWith(userNote: '校核力矩');
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final size in const [Size(1080, 720), Size(360, 740)]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(MaterialApp(home: ReviewPractice(key: ValueKey(size), item: item)));
      await tester.pumpAndSettle();
      expect(find.text('校核力矩'), findsNothing);
      await tester.tap(find.text('核对思路与答案'));
      await tester.pumpAndSettle();
      expect(find.text('重新遮住'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
