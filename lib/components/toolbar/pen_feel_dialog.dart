import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/handwriting_beautifier.dart';
import 'package:saber/data/tools/pen.dart';

class _PenFeelPreset {
  const new({
    required this.name,
    required this.smoothing,
    required this.streamline,
    required this.thinning,
    required this.taper,
    required this.beautifyLevel,
  });

  final String name;
  final double smoothing;
  final double streamline;
  final double thinning;
  final double taper;
  final HandwritingBeautifyLevel beautifyLevel;
}

const _penFeelPresets = <_PenFeelPreset>[
  _PenFeelPreset(
    name: '秀丽钢笔',
    smoothing: 0.62,
    streamline: 0.60,
    thinning: 0.64,
    taper: 0.55,
    beautifyLevel: .natural,
  ),
  _PenFeelPreset(
    name: '稳重防抖',
    smoothing: 0.65,
    streamline: 0.72,
    thinning: 0.45,
    taper: 0.35,
    beautifyLevel: .crisp,
  ),
  _PenFeelPreset(
    name: '锐利速记',
    smoothing: 0.30,
    streamline: 0.25,
    thinning: 0.35,
    taper: 0.20,
    beautifyLevel: .natural,
  ),
  _PenFeelPreset(
    name: '钢笔强笔锋',
    smoothing: 0.60,
    streamline: 0.58,
    thinning: 0.75,
    taper: 0.75,
    beautifyLevel: .natural,
  ),
  _PenFeelPreset(
    name: '默认原版',
    smoothing: 0.50,
    streamline: 0.50,
    thinning: 0.50,
    taper: 0.0,
    beautifyLevel: .off,
  ),
];

/// Modal dialog for tuning handwriting beautification, calligraphic taper,
/// smoothing, streamline stabilization, and pressure thinning.
class PenFeelDialog extends StatefulWidget {
  const new({super.key, required this.pen});

  final Pen pen;

  @override
  State<PenFeelDialog> createState() => _PenFeelDialogState();
}

class _PenFeelDialogState extends State<PenFeelDialog> {
  void _persist() {
    if (widget.pen.toolId == .fountainPen) {
      stows.lastFountainPenOptions.notifyListeners();
    } else if (widget.pen.toolId == .ballpointPen) {
      stows.lastBallpointPenOptions.notifyListeners();
    }
  }

  void _apply({
    double? smoothing,
    double? streamline,
    double? thinning,
    double? taper,
    HandwritingBeautifyLevel? beautifyLevel,
  }) {
    setState(() {
      if (smoothing != null) widget.pen.options.smoothing = smoothing;
      if (streamline != null) widget.pen.options.streamline = streamline;
      if (thinning != null) widget.pen.options.thinning = thinning;
      if (taper != null) {
        HandwritingBeautifier.applyTaper(widget.pen.options, taper);
      }
      if (beautifyLevel != null) {
        stows.handwritingBeautifyLevel.value = beautifyLevel;
      }
    });
    _persist();
  }

  @override
  Widget build(BuildContext context) {
    final options = widget.pen.options;
    final colorScheme = Theme.of(context).colorScheme;
    final supportsPressure = widget.pen.pressureEnabled;
    final taperFactor = HandwritingBeautifier.readTaperFactor(options);
    final beautifyLevel = stows.handwritingBeautifyLevel.value;

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.auto_fix_high_outlined, size: 22),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              '手写美化与笔锋 · ${widget.pen.name}',
              overflow: .ellipsis,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 84,
                width: double.infinity,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerLow,
                    borderRadius: const .all(.circular(12)),
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  child: CustomPaint(
                    painter: _StrokePreviewPainter(
                      options: options,
                      color: widget.pen.color,
                      pressureEnabled: supportsPressure,
                      beautifyLevel: beautifyLevel,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final preset in _penFeelPresets)
                    ActionChip(
                      label: Text(preset.name),
                      onPressed: () => _apply(
                        smoothing: preset.smoothing,
                        streamline: preset.streamline,
                        thinning: preset.thinning,
                        taper: preset.taper,
                        beautifyLevel: preset.beautifyLevel,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              const Text(
                '手写字体美化（去毛刺与抖动抚平）',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                beautifyLevel.description,
                style: TextStyle(
                  fontSize: 12,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<HandwritingBeautifyLevel>(
                  key: const ValueKey('handwriting_beautify_selector'),
                  showSelectedIcon: false,
                  segments: [
                    for (final level in HandwritingBeautifyLevel.values)
                      ButtonSegment<HandwritingBeautifyLevel>(
                        value: level,
                        label: Text(level.label),
                      ),
                  ],
                  selected: {beautifyLevel},
                  onSelectionChanged: (selection) {
                    if (selection.isEmpty) return;
                    _apply(beautifyLevel: selection.first);
                  },
                ),
              ),
              const SizedBox(height: 14),
              _FeelSlider(
                label: '起收笔锋 (Taper)',
                subtitle: '为汉字起笔与收笔增加自然出锋，告别平头线条',
                value: taperFactor,
                min: 0.0,
                max: 1.0,
                onChanged: (v) => _apply(taper: v),
              ),
              _FeelSlider(
                label: '流线防抖 (Streamline)',
                subtitle: '数值越高越稳、减少手抖；越低越跟手',
                value: options.streamline.clamp(0.0, 0.95).toDouble(),
                min: 0.0,
                max: 0.95,
                onChanged: (v) => _apply(streamline: v),
              ),
              _FeelSlider(
                label: '笔迹平滑 (Smoothing)',
                subtitle: '让转折和弧线更圆润柔和',
                value: options.smoothing.clamp(0.0, 0.95).toDouble(),
                min: 0.0,
                max: 0.95,
                onChanged: (v) => _apply(smoothing: v),
              ),
              _FeelSlider(
                label: supportsPressure
                    ? '压感粗细变化 (Thinning)'
                    : '笔锋粗细变化 (Thinning)',
                subtitle: supportsPressure
                    ? '数值越高，按压轻重带来的粗细差异越明显'
                    : '圆珠笔无压感，仅在启用压感笔刷（钢笔）时生效',
                value: options.thinning.clamp(0.0, 0.90).toDouble(),
                min: 0.0,
                max: 0.90,
                onChanged: supportsPressure
                    ? (v) => _apply(thinning: v)
                    : null,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => _apply(
            smoothing: 0.50,
            streamline: 0.50,
            thinning: 0.50,
            taper: 0.0,
            beautifyLevel: .natural,
          ),
          child: const Text('恢复默认'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('完成'),
        ),
      ],
    );
  }
}

class _FeelSlider extends StatelessWidget {
  const new({
    required this.label,
    required this.subtitle,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final String subtitle;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                '${(value * 100).round()}%',
                style: TextStyle(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          Text(
            subtitle,
            style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
          ),
          Slider(
            value: value,
            min: min,
            max: max,
            divisions: 19,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _StrokePreviewPainter extends CustomPainter {
  const new({
    required this.options,
    required this.color,
    required this.pressureEnabled,
    required this.beautifyLevel,
  });

  final StrokeOptions options;
  final Color color;
  final bool pressureEnabled;
  final HandwritingBeautifyLevel beautifyLevel;

  @override
  void paint(Canvas canvas, Size size) {
    final rawPoints = <PointVector>[];
    const count = 48;
    for (var i = 0; i < count; i++) {
      final t = i / (count - 1);
      final x = 24 + (size.width - 48) * t;
      final jitter = (i.isEven ? 1.0 : -1.0) * 1.6 * math.sin(t * math.pi);
      final y = size.height / 2 + math.sin(t * math.pi * 2.4) * 18 + jitter;
      final pressure = pressureEnabled
          ? (0.25 + 0.7 * math.sin(t * math.pi)).clamp(0.1, 1.0).toDouble()
          : 0.5;
      rawPoints.add(PointVector(x, y, pressure));
    }

    final previewSize = options.size.clamp(4.0, 14.0).toDouble();
    final points = HandwritingBeautifier.polishPoints(
      rawPoints,
      strokeSize: previewSize,
      pressureEnabled: pressureEnabled,
      level: beautifyLevel,
    );

    final previewOptions = options.copyWith(
      size: previewSize,
      simulatePressure: false,
      isComplete: true,
    );
    final polygon = getStroke(points, options: previewOptions);
    if (polygon.isEmpty) return;

    final path = Path()..moveTo(polygon.first.dx, polygon.first.dy);
    for (var i = 1; i < polygon.length; i++) {
      path.lineTo(polygon[i].dx, polygon[i].dy);
    }
    path.close();

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(covariant _StrokePreviewPainter oldDelegate) => true;
}
