import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_canvas_background_painter.dart';
import 'package:saber/data/editor/paper_guides.dart';
import 'package:saber/data/prefs.dart';
import 'package:sbn/canvas_background_pattern.dart';

typedef PaperChoice = ({
  CanvasBackgroundPattern pattern,
  PaperGuides guides,
  bool edge,
  double? calibratedCell,
});

/// A temporary choice. Dismissing the sheet never changes the notebook.
Future<PaperChoice?> choosePaper(
  BuildContext context, {
  required CanvasBackgroundPattern pattern,
  required PaperGuides guides,
  required int lineHeight,
  required bool edge,
  required bool overPdf,
  required bool writable,
}) {
  final options = <(String, CanvasBackgroundPattern, bool, bool)>[
    ('空白', .none, false, false),
    ('淡点阵', .dots, false, false),
    ('横线', .lined, false, false),
    ('方格', .grid, false, false),
    ('5 mm 方格', .grid, true, false),
    ('工程制图', .grid, true, true),
    ('康奈尔', .cornell, false, false),
  ];
  var diameter = guides.diameter;
  var spacing = guides.spacing(lineHeight).clamp(16, 80);
  var strength = guides.strength;
  var metric = pattern == .grid && guides.metric;
  var major = metric && guides.major;
  var measure = false;
  final saved = stows.paperCalibration.value;
  var length = saved > 0 ? saved : 126.0;
  var pitchChanged = guides.pitch != 0;
  var changed = false;
  return showDialog<PaperChoice>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (context, refresh) {
      final cs = ColorScheme.of(context);
      final result = changed ? PaperGuides(
        diameter: diameter, pitch: pitchChanged ? spacing : 0,
        strength: strength, metric: metric, major: major,
      ) : guides;
      Widget slider(String label, double n, double min, double max, int divisions,
          ValueChanged<double> onChange, String value) => Row(children: [
        SizedBox(width: 50, child: Text(label)),
        Expanded(child: Slider(
          min: min, max: max, divisions: divisions, value: n,
          onChanged: (v) => refresh(() { changed = true; onChange(v); }),
        )),
        SizedBox(width: 46, child: Text(value, textAlign: .end)),
      ]);
      return AlertDialog(
        scrollable: true,
        title: const Text('书写画布'),
        content: SizedBox(width: 478, child: Column(
          crossAxisAlignment: .stretch, mainAxisSize: .min,
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('标准纸张')),
                ButtonSegment(value: true, label: Text('无边书写')),
              ],
              selected: {edge},
              onSelectionChanged: (value) => refresh(() => edge = value.first),
            ),
            const SizedBox(height: 12),
            Text(edge ? '铺满宽度，隐藏分页间隙。导出时仍按原页分页。' :
                '自动适配窗口宽度，保留窄纸边。', style: Theme.of(context).textTheme.bodySmall),
            if (overPdf) const Padding(padding: .only(top: 10),
              child: Text('模板只用于本册空白纸，不覆盖 PDF 或图片。')),
            if (writable) ...[
              const SizedBox(height: 16),
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final item in options)
                  ChoiceChip(
                    showCheckmark: false,
                    label: Text(item.$1),
                    selected: pattern == item.$2 && metric == item.$3 && major == item.$4,
                    onSelected: (_) => refresh(() {
                      changed = true;
                      pattern = item.$2;
                      metric = item.$3;
                      major = item.$4;
                      if (!metric) measure = false;
                    }),
                  ),
              ]),
              if (pattern != .none) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: const .all(.circular(8)),
                  child: SizedBox(height: 92, child: FittedBox(
                    fit: .cover,
                    child: CustomPaint(
                      size: const Size(1000, 1400),
                      painter: CanvasBackgroundPainter(
                        invert: Theme.brightnessOf(context) == .dark,
                        backgroundColor: const Color(0xFFFFFEFB),
                        backgroundPattern: pattern,
                        primaryColor: cs.brightness == .dark
                            ? const Color(0xFFCADCE4) : const Color(0xFF647F92),
                        secondaryColor: cs.primary,
                        lineThickness: 3, lineHeight: lineHeight,
                        guides: result,
                      ),
                    ),
                  )),
                ),
                if (pattern == .dots) ...[
                  slider('点径', diameter, 1, 4, 30, (v) => diameter = v, diameter.toStringAsFixed(1)),
                  slider('间距', spacing.toDouble(), 16, 80, 32, (v) {
                    pitchChanged = true;
                    spacing = v.round();
                  }, '$spacing'),
                ],
                slider('深浅', strength.toDouble(), 8, 50, 42,
                    (v) => strength = v.round(), '$strength%'),
                if (metric) ...[
                  Text(major ? '每五格加粗。A4 短边分为 42 格。' : 'A4 短边分为 42 格。',
                    style: Theme.of(context).textTheme.bodySmall),
                  SwitchListTile(
                    contentPadding: .zero,
                    title: const Text('按屏幕实测显示 5 mm'),
                    value: measure,
                    onChanged: (v) => refresh(() => measure = v),
                  ),
                  if (measure) ...[
                    const Text('用直尺将下方线段调到 30 mm。缩放或换屏后可重新校准。'),
                    const SizedBox(height: 12),
                    LayoutBuilder(builder: (context, bounds) {
                      final limit = bounds.maxWidth.clamp(80.0, 240.0).toDouble();
                      length = length.clamp(55.0, limit).toDouble();
                      return Column(children: [
                        Container(width: length, height: 14,
                          decoration: BoxDecoration(border: Border(
                            left: BorderSide(color: cs.primary),
                            right: BorderSide(color: cs.primary),
                            bottom: BorderSide(color: cs.primary),
                          ))),
                        Slider(min: 55, max: limit, value: length,
                          onChanged: (v) => refresh(() => length = v)),
                      ]);
                    }),
                  ],
                ],
              ],
            ],
          ],
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop<PaperChoice>(ctx, (
              pattern: pattern, guides: result, edge: edge,
              calibratedCell: measure && metric ? length / 6 : null,
            )),
            child: const Text('应用'),
          ),
        ],
      );
    }),
  );
}
