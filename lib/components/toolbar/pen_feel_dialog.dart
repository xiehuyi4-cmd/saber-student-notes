import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/toolbar/stylus_calibration_dialog.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/handwriting_beautifier.dart';
import 'package:saber/data/tools/ink_profiles.dart';
import 'package:saber/data/tools/pen.dart';

/// Modal dialog for tuning handwriting beautification, calligraphic nib shape,
/// glass pressure curve, taper, smoothing, streamline, and pressure thinning.
class PenFeelDialog extends StatefulWidget {
  const new({super.key, required this.pen});

  final Pen pen;

  @override
  State<PenFeelDialog> createState() => _PenFeelDialogState();
}

class _PenFeelDialogState extends State<PenFeelDialog> {
  void _persist() => InkProfiles.remember(widget.pen);

  void _apply({
    double? smoothing,
    double? streamline,
    double? thinning,
    double? taper,
    HandwritingBeautifyLevel? beautifyLevel,
    CalligraphyNibProfile? nibProfile,
    StylusPressureCurve? pressureCurve,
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
      if (nibProfile != null) {
        stows.calligraphyNibProfile.value = nibProfile;
      }
      if (pressureCurve != null) {
        stows.stylusPressureCurve.value = pressureCurve;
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
    final nibProfile = stows.calligraphyNibProfile.value;
    final pressureCurve = stows.stylusPressureCurve.value;
    final active = InkProfiles.active(widget.pen);

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.auto_fix_high_outlined, size: 22),
          SizedBox(width: 8),
          Flexible(
            child: Text(
              '笔感与防抖',
              overflow: .ellipsis,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _InkComparison(pen: widget.pen),
              Row(children: [
                const Text('笔宽'),
                Expanded(child: Slider(
                  value: options.size.clamp(widget.pen.sizeMin, widget.pen.sizeMax),
                  min: widget.pen.sizeMin,
                  max: widget.pen.sizeMax,
                  divisions: widget.pen.sizeStepsBetweenMinAndMax,
                  onChanged: (value) {
                    setState(() => options.size = value);
                    _persist();
                  },
                )),
                Text(options.size.toStringAsFixed(0)),
              ]),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final preset in InkProfiles.presets)
                    ChoiceChip(
                      selected: active == preset.id,
                      showCheckmark: false,
                      visualDensity: .compact,
                      labelPadding: const .symmetric(horizontal: 4),
                      label: Text(preset.name, style: const TextStyle(fontSize: 13)),
                      onSelected: (_) => setState(() {
                        InkProfiles.select(widget.pen, preset.id);
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 10),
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
              const SizedBox(height: 4),
              Text(
                beautifyLevel.description,
                style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              const Text(
                '笔尖',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                nibProfile.subtitle,
                style: TextStyle(
                  fontSize: 12,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<CalligraphyNibProfile>(
                  key: const ValueKey('calligraphy_nib_selector'),
                  showSelectedIcon: false,
                  segments: [
                    for (final nib in CalligraphyNibProfile.values)
                      ButtonSegment<CalligraphyNibProfile>(
                        value: nib,
                        label: Text(nib.label),
                      ),
                  ],
                  selected: {nibProfile},
                  onSelectionChanged: (selection) {
                    if (selection.isEmpty) return;
                    _apply(nibProfile: selection.first);
                  },
                ),
              ),
              if (supportsPressure) ...[
                const SizedBox(height: 10),
                const Text(
                  '压感曲线',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<StylusPressureCurve>(
                    key: const ValueKey('stylus_pressure_curve_selector'),
                    showSelectedIcon: false,
                    segments: [
                      for (final curve in StylusPressureCurve.values)
                        ButtonSegment<StylusPressureCurve>(
                          value: curve,
                          label: Text(curve.label),
                        ),
                    ],
                    selected: {pressureCurve},
                    onSelectionChanged: (selection) {
                      if (selection.isEmpty) return;
                      _apply(pressureCurve: selection.first);
                    },
                  ),
                ),
              ],
              const SizedBox(height: 14),
              _FeelSlider(
                label: '起笔与收笔',
                subtitle: '长撇长捺自然出锋，保留短点和公式角标的粗细',
                value: taperFactor,
                min: 0.0,
                max: 1.0,
                onChanged: (v) => _apply(taper: v),
              ),
              _FeelSlider(
                label: '防抖',
                subtitle: '调高后长线更稳，调低后更跟手',
                value: options.streamline.clamp(0.0, 0.95).toDouble(),
                min: 0.0,
                max: 0.95,
                onChanged: (v) => _apply(streamline: v),
              ),
              _FeelSlider(
                label: '笔迹平滑',
                subtitle: '让弧线与压感过渡更细腻圆润',
                value: options.smoothing.clamp(0.0, 0.95).toDouble(),
                min: 0.0,
                max: 0.95,
                onChanged: (v) => _apply(smoothing: v),
              ),
              _FeelSlider(
                label: supportsPressure
                    ? '压感粗细变化'
                    : '笔锋粗细变化',
                subtitle: supportsPressure
                    ? '数值越高，按压轻重带来的粗细差异越明显'
                    : '圆珠笔无压感，切换 35° 扁尖硬笔可获得方向粗细感',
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
        if (widget.pen.toolId == .fountainPen)
          TextButton.icon(
            onPressed: () async {
              final applied = await showDialog<bool>(
                context: context,
                builder: (_) => const StylusCalibrationDialog(),
              );
              if (!mounted || applied != true) return;
              setState(_persist);
            },
            icon: const Icon(Icons.gesture_rounded, size: 18),
            label: const Text('校准压感'),
          ),
        TextButton(
          onPressed: () => _apply(
            smoothing: 0.50,
            streamline: 0.50,
            thinning: 0.50,
            taper: 0.0,
            beautifyLevel: .natural,
            nibProfile: .roundPen,
            pressureCurve: .balanced,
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

/// One normalized sample is shown on both sheets. Trial ink stays entirely
/// inside the dialog and is never added to the document.
class _InkComparison extends StatefulWidget {
  const new({required this.pen});
  final Pen pen;

  @override
  State<_InkComparison> createState() => _InkComparisonState();
}

class _InkComparisonState extends State<_InkComparison> {
  final _lines = <List<PointVector>>[];
  int? _pointer;
  double _offset = 0;

  void _sample(PointerEvent event, double width) {
    if (event is PointerDownEvent) {
      if (_pointer != null || event.kind == .touch) return;
      _pointer = event.pointer;
      _offset = event.localPosition.dx >= width ? width : 0;
      if (_lines.length >= 18) _lines.removeAt(0);
      _lines.add([]);
    }
    if (_pointer != event.pointer) return;
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _pointer = null;
      if (event is PointerCancelEvent) setState(_lines.removeLast);
      return;
    }
    if (_lines.last.length >= 512) return;
    final span = event.pressureMax - event.pressureMin;
    final pressure = event.pressure.isFinite && span.isFinite && span > 0
        ? ((event.pressure - event.pressureMin) / span).clamp(0.0, 1.0)
        : 0.5;
    final x = ((event.localPosition.dx - _offset) / width).clamp(0.0, 1.0);
    final y = (event.localPosition.dy / 78).clamp(0.0, 1.0);
    setState(() => _lines.last.add(PointVector(x, y, pressure)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    final color = widget.pen.color;
    final paper = color.computeLuminance() > 0.6
        ? const Color(0xFF262C2C) : const Color(0xFFFFFDF7);
    final ink = paper.computeLuminance() < 0.5
        ? const Color(0xFFB3CEC5) : const Color(0xFF416055);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: paper,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: const .all(.circular(12)),
      ),
      child: Stack(
        children: [
          Column(
            children: [
              DefaultTextStyle(
                style: TextStyle(color: ink, fontSize: 12, fontWeight: .w500),
                child: const Padding(
                  padding: .only(top: 8, left: 12, right: 12),
                  child: Row(children: [
                    Expanded(child: Text('原始笔迹', maxLines: 1)),
                    Expanded(child: Text('美化预览', maxLines: 1)),
                  ]),
                ),
              ),
              SizedBox(
                height: 78,
                child: LayoutBuilder(builder: (context, constraints) {
                  final width = math.max(1.0, constraints.maxWidth / 2);
                  void sample(PointerEvent event) => _sample(event, width);
                  return GestureDetector(
                    // Stylus trials must not drag the surrounding dialog.
                    // A finger can still scroll the settings as usual.
                    supportedDevices: const {
                      PointerDeviceKind.stylus,
                      PointerDeviceKind.invertedStylus,
                      PointerDeviceKind.mouse,
                    },
                    onPanUpdate: (_) {},
                    child: Listener(
                      key: const ValueKey('ink-comparison'),
                      behavior: .opaque,
                      onPointerDown: sample,
                      onPointerMove: sample,
                      onPointerUp: sample,
                      onPointerCancel: sample,
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: _StrokePreviewPainter(pen: widget.pen, lines: _lines),
                          child: Center(child: VerticalDivider(
                            width: 1, color: ink.withValues(alpha: 0.16),
                            indent: 4, endIndent: 10,
                          )),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ],
          ),
          Positioned(
            top: 0, right: 4,
            child: _lines.isEmpty
                ? Padding(
                    padding: const .only(top: 8, right: 6),
                    child: Text('可试写', style: TextStyle(fontSize: 11, color: ink)),
                  )
                : IconButton(
                    iconSize: 17,
                    tooltip: '清空试写',
                    color: ink,
                    onPressed: () => setState(() {
                      _pointer = null;
                      _lines.clear();
                    }),
                    icon: const Icon(Icons.refresh_rounded),
                  ),
          ),
        ],
      ),
    );
  }
}

class _StrokePreviewPainter extends CustomPainter {
  const new({required this.pen, required this.lines});

  final Pen pen;
  final List<List<PointVector>> lines;

  static final _demo = List<PointVector>.generate(48, (i) {
    final t = i / 47;
    final jitter = (i.isEven ? 1.0 : -1.0) * 0.026 * math.sin(t * math.pi);
    return PointVector(
      0.09 + 0.82 * t,
      0.48 + math.sin(t * math.pi * 2.4) * 0.215 + jitter,
      0.24 + 0.68 * math.sin(t * math.pi),
    );
  });

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width / 2;
    if (width <= 0) return;
    final previewSize = pen.options.size.clamp(1.0, 25.0);
    final paint = Paint()..color = pen.color;
    for (final line in lines.isEmpty ? [_demo] : lines) {
      if (line.isEmpty) continue;
      final raw = [
        for (final p in line) PointVector(p.x * width, p.y * size.height, p.pressure),
      ];
      final polished = pen.previewSamples(raw);
      for (final after in const [false, true]) {
        final points = after ? polished : raw;
        if (points.isEmpty) continue;
        canvas.save();
        if (after) canvas.translate(width, 0);
        canvas.clipRect(Rect.fromLTWH(0, 0, width, size.height));
        if (points.length == 1) {
          canvas.drawCircle(Offset(points.first.x, points.first.y), previewSize / 2, paint);
        } else {
          final (samples, corners) = after
              ? HandwritingBeautifier.anchorSharpCorners(points)
              : (points, false);
          final options = after
              ? HandwritingBeautifier.adaptOptionsForStroke(
                  pen.options.copyWith(
                    size: previewSize,
                    simulatePressure: false,
                    isComplete: true,
                    thinning: !pen.pressureEnabled && stows.calligraphyNibProfile.value == .chisel35
                        ? math.max(0.58, pen.options.thinning) : pen.options.thinning,
                  ),
                  samples,
                  toolId: pen.toolId,
                  hasCorners: corners,
                )
              : StrokeOptions(
                  size: previewSize, smoothing: 0, streamline: 0,
                  thinning: pen.pressureEnabled ? pen.options.thinning : 0,
                  simulatePressure: false, isComplete: true,
                );
          final polygon = getStroke(samples, options: options);
          if (polygon.isNotEmpty) {
            canvas.drawPath(Path()..addPolygon(polygon, true), paint);
          }
        }
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StrokePreviewPainter oldDelegate) => true;
}
