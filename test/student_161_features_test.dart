import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/navbar/left_navbar.dart';
import 'package:saber/components/student_ai/student_ai_dialog.dart';
import 'package:saber/components/student_ai/study_clipper.dart';
import 'package:saber/components/student_ai/study_result_view.dart';
import 'package:saber/data/pdf_font_fallback.dart';
import 'package:saber/data/student_ai/study_ai_client.dart';
import 'package:saber/data/student_ai/study_ai_config.dart';
import 'package:saber/data/student_ai/study_latex.dart';
import 'package:saber/data/student_ai/study_prompts.dart';
import 'package:saber/data/student_batch_import.dart';
import 'package:saber/i18n/strings.g.dart';

Uint8List _fakePngHeaderWithWidth(int width, int height) {
  final bytes = Uint8List(24);
  // PNG signature
  bytes[0] = 0x89;
  bytes[1] = 0x50;
  bytes[2] = 0x4E;
  bytes[3] = 0x47;
  bytes[4] = 0x0D;
  bytes[5] = 0x0A;
  bytes[6] = 0x1A;
  bytes[7] = 0x0A;
  // IHDR chunk tag
  bytes[12] = 0x49;
  bytes[13] = 0x48;
  bytes[14] = 0x44;
  bytes[15] = 0x52;
  // Width big-endian
  bytes[16] = (width >> 24) & 0xFF;
  bytes[17] = (width >> 16) & 0xFF;
  bytes[18] = (width >> 8) & 0xFF;
  bytes[19] = width & 0xFF;
  // Height big-endian
  bytes[20] = (height >> 24) & 0xFF;
  bytes[21] = (height >> 16) & 0xFF;
  bytes[22] = (height >> 8) & 0xFF;
  bytes[23] = height & 0xFF;
  return bytes;
}

void main() {
  final tinyPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFUlEQVR4nGP8//8/AzbAhFV00EoAAFbUAw037MyjAAAAAElFTkSuQmCC',
  );

  group('PDF cover thumbnail sizing & legacy crop detection', () {
    test('computeThumbnailSize preserves aspect ratio without cropping', () {
      final portrait = StudentBatchImport.computeThumbnailSize(
        const Size(595, 842),
      );
      expect(portrait.width, 540);
      expect(portrait.height, closeTo(764, 2));

      final landscape = StudentBatchImport.computeThumbnailSize(
        const Size(842, 595),
      );
      expect(landscape.width, 540);
      expect(landscape.height, closeTo(382, 2));

      final tall = StudentBatchImport.computeThumbnailSize(
        const Size(500, 1500),
      );
      expect(tall.height, 960);
      expect(tall.width, 320);
    });

    test('isLegacyCroppedPdfThumbnailPng detects only 360px PNG covers', () {
      expect(
        StudentBatchImport.isLegacyCroppedPdfThumbnailPng(
          _fakePngHeaderWithWidth(360, 509),
        ),
        isTrue,
      );
      expect(
        StudentBatchImport.isLegacyCroppedPdfThumbnailPng(
          _fakePngHeaderWithWidth(540, 764),
        ),
        isFalse,
      );
      expect(
        StudentBatchImport.isLegacyCroppedPdfThumbnailPng(
          _fakePngHeaderWithWidth(720, 1008),
        ),
        isFalse,
      );
      expect(
        StudentBatchImport.isLegacyCroppedPdfThumbnailPng(Uint8List(8)),
        isFalse,
      );
    });
  });

  group('Android Simplified Chinese PDF font fallback selection', () {
    test('prefers standalone SC TTF/OTF over JP-first .ttc collections', () {
      final withMiSans = selectPreferredCjkFontPath(const [
        '/system/fonts/NotoSansCJK-Regular.ttc',
        '/system/fonts/NotoSerifCJK-Regular.ttc',
        '/system/fonts/MiSans-Regular.ttf',
      ]);
      expect(withMiSans, '/system/fonts/MiSans-Regular.ttf');

      final withVfOnly = selectPreferredCjkFontPath(const [
        '/system/fonts/NotoSansCJK-Regular.ttc',
        '/system/fonts/MiSansVF.ttf',
      ]);
      expect(withVfOnly, '/system/fonts/MiSansVF.ttf');

      final serifPick = selectPreferredCjkFontPath(const [
        '/system/fonts/NotoSansCJK-Regular.ttc',
        '/system/fonts/NotoSerifSC-Regular.otf',
        '/system/fonts/MiSans-Regular.ttf',
      ], serif: true);
      expect(serifPick, '/system/fonts/NotoSerifSC-Regular.otf');

      final ttcFallback = selectPreferredCjkFontPath(const [
        '/system/fonts/Roboto-Regular.ttf',
        '/system/fonts/NotoSansCJK-Regular.ttc',
      ]);
      expect(ttcFallback, '/system/fonts/NotoSansCJK-Regular.ttc');
    });

    test('recognizes expanded Word/WPS/FangZheng Chinese aliases & styles', () {
      expect(isLikelyCjkFontFace('ABCDEF+FZXBSJW--GB1-0'), isTrue);
      expect(isLikelyCjkFontFace('DengXian-Bold'), isTrue);
      expect(isLikelyCjkFontFace('STZhongsong'), isTrue);
      expect(isLikelySerifCjkFontFace('SimSun'), isTrue);
      expect(isLikelySerifCjkFontFace('FZSSJW--GB1-0'), isTrue);
      expect(isLikelyBoldCjkFontFace('MicrosoftYaHei-Bold'), isTrue);
    });
  });

  group('Markdown + LaTeX StudyResultView & plain note formatting', () {
    test('latex helpers sanitize quirks and convert CJK formulas cleanly', () {
      expect(sanitizeLatexForKatex(r'x \leqslant 30°'), r'x \le 30^\circ');
      expect(containsCjkOrUnsupportedForKatex(r'\frac{1}{2}'), isFalse);
      expect(
        containsCjkOrUnsupportedForKatex(r'\text{合力矩} = 0'),
        isTrue,
      );
      expect(
        containsCjkOrUnsupportedForKatex(r'\because U = IR'),
        isTrue,
      );
      expect(
        latexToReadableUnicode(r'\because F_{\text{摩}} = \mu N \le \frac{1}{2}G'),
        '∵ F_摩 = μ N ≤ 1/2G',
      );
    });

    testWidgets(
      'StudyResultView renders headings, bold, tables, lists, ASCII KaTeX, and CJK math fallback without raw markup',
      (tester) async {
        const sample = '''
### 一、错误原因分析

- **核心结论**：利用 \$\\frac{1}{2}mv^2\$ 结合 \$\\text{合力矩} = 0\$ 求解。
1. 先画受力分析图，注意 \$\\because U = IR\$。

\$\$
E = mc^2
\$\$

> 易错提醒：不要漏掉静摩擦力方向。

| 物理量 | 单位 |
| --- | --- |
| 力矩 | N·m |
''';
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: StudyResultView(text: sample)),
            ),
          ),
        );
        await tester.pump();

        // Both inline ASCII formula and display ASCII formula use Math.tex.
        expect(find.byType(Math), findsNWidgets(2));
        // Headings and bold stripped of raw Markdown markers.
        expect(find.textContaining('一、错误原因分析'), findsOneWidget);
        expect(find.textContaining('###'), findsNothing);
        expect(find.textContaining('**'), findsNothing);
        // CJK-embedded LaTeX converted cleanly instead of showing \text{...}.
        expect(find.textContaining(r'\text{'), findsNothing);
        expect(find.textContaining('合力矩 = 0'), findsOneWidget);
        expect(find.textContaining('∵ U = IR'), findsOneWidget);
        // Table cell rendered.
        expect(find.textContaining('物理量'), findsOneWidget);
        expect(find.textContaining('N·m'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    test('plain note formatter & paragraph pagination avoid raw markers and mid-formula breaks', () {
      const md = '''
### 解题步骤
**第一步**：计算电阻 \$R_1 + R_2 = \\frac{U}{I}\$。

- 注意单位换算为欧姆（\$\\Omega\$）。
''';
      final plain = formatStudyMarkdownForPlainNote(md);
      expect(plain, contains('【解题步骤】'));
      expect(plain, contains('第一步：计算电阻 R₁ + R₂ = U/I。'));
      expect(plain, contains('• 注意单位换算为欧姆（Ω）。'));
      expect(plain, isNot(contains('###')));
      expect(plain, isNot(contains('**')));

      final pages = splitStudyPagesByParagraph(
        '第一段内容。\n\n第二段公式：F = ma。\n\n第三段总结。',
        maxRunes: 18,
      );
      expect(pages.length, 3);
      expect(pages[1], '第二段公式：F = ma。');
    });
  });

  group('StudyAiClient UTF-8 decoding resilience', () {
    test('decodes UTF-8 JSON & error responses cleanly without charset header', () async {
      final mockHttp = MockClient((request) async {
        final payload = utf8.encode(
          jsonEncode({
            'choices': [
              {
                'message': {'content': '错因分析：力矩方向取反，正确结果应为逆时针。'},
              },
            ],
          }),
        );
        return http.Response.bytes(
          payload,
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final client = StudyAiClient(httpClient: mockHttp);
      final chunks = await client
          .generate(
            config: const StudyAiConfig(
              baseUrl: 'https://example.com/v1',
              apiKey: 'sk-utf8',
              model: 'deepseek-chat',
              supportsVision: false,
            ),
            task: StudyTask.mistakeReview,
            text: '某题力矩计算错误',
          )
          .toList();
      expect(chunks.join(), contains('力矩方向取反'));
      client.dispose();
    });
  });

  group('Multi-page mistake picker & dialog page appending', () {
    test('formatPagesReference formats 1, 3, and 6 pages cleanly', () {
      expect(StudyClipper.formatPagesReference('/高数', [0]), '/高数 · 第 1 页');
      expect(
        StudyClipper.formatPagesReference('/高数', [2, 0, 1]),
        '/高数 · 第 1、2、3 页',
      );
      expect(
        StudyClipper.formatPagesReference('/高数', [0, 1, 2, 3, 4, 5]),
        '/高数 · 第 1、2、3 等 6 页',
      );
    });

    testWidgets('pickNotePages supports multi-page checkbox selection', (
      tester,
    ) async {
      List<int>? picked;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  picked = await StudyClipper.pickNotePages(
                    context,
                    pageCount: 5,
                    title: '电工电子练习卷A',
                  );
                },
                child: const Text('打开选页'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开选页'));
      await tester.pumpAndSettle();

      final checkboxes = find.byType(Checkbox);
      expect(checkboxes, findsNWidgets(5));
      await tester.tap(checkboxes.at(0));
      await tester.pump();
      await tester.tap(checkboxes.at(2));
      await tester.pump();

      expect(find.text('已选 2 页'), findsOneWidget);
      await tester.tap(find.text('确认摘录（2 页）'));
      await tester.pumpAndSettle();

      expect(picked, [0, 2]);
    });

    testWidgets('StudentAiDialog allows appending additional pages from note', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final capturedIndices = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: StudentAiDialog(
            sourceImage: tinyPng,
            sourceReference: '/理论力学 · 第 1 页',
            sourcePageIndex: 0,
            pageCount: 4,
            initialConfig: const StudyAiConfig(),
            capturePage: (idx) async {
              capturedIndices.add(idx);
              return tinyPng;
            },
          ),
        ),
      );

      expect(find.text('添加其他页'), findsOneWidget);
      await tester.tap(find.text('添加其他页'));
      await tester.pumpAndSettle();

      final checkboxes = find.byType(Checkbox);
      await tester.tap(checkboxes.at(1));
      await tester.pump();
      await tester.tap(checkboxes.at(3));
      await tester.pump();
      await tester.tap(find.text('确认摘录（2 页）'));
      await tester.pumpAndSettle();

      expect(capturedIndices, [1, 3]);
      expect(find.text('题目截图（共 3 页）'), findsOneWidget);
    });
  });

  testWidgets('LeftNavbar displays compact label without truncation when collapsed', (
    tester,
  ) async {
    expect(LeftNavbar.compactLabelFor('全部文件'), '文件');
    expect(LeftNavbar.compactLabelFor('错题本'), '错题本');

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      TranslationProvider(
        child: const MaterialApp(
          home: Scaffold(body: LeftNavbar(selectedIndex: 0)),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
