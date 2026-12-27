import 'package:material_ui/material_ui.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/handwriting_beautifier.dart';
import 'package:saber/data/tools/stylus_calibration.dart';

class StylusCalibrationDialog extends StatefulWidget {
  const new({super.key});

  @override
  State<StylusCalibrationDialog> createState() => _StylusCalibrationDialogState();
}

class _StylusCalibrationDialogState extends State<StylusCalibrationDialog> {
  final _lines = <List<(Offset, double)>>[];
  int? _pointer;
  StylusCalibration? _result;
  var _finger = false;
  var _preview = false;
  var _personalize = true;

  // Measure short direction reversals rather than treating a long turn or
  // the corner of a Chinese character as vibration.
  bool get _needsSteadying {
    var count = 0;
    var jitter = 0;
    for (final line in _lines) {
      for (var i = 2; i < line.length; i++) {
        final a = line[i - 1].$1 - line[i - 2].$1;
        final b = line[i].$1 - line[i - 1].$1;
        if (a.distance < 0.15 || b.distance < 0.15) continue;
        count++;
        if (a.distance < 3 && b.distance < 3 && a.dx * b.dx + a.dy * b.dy < 0) jitter++;
      }
    }
    return count > 12 && jitter / count > 0.07;
  }

  void _applyFeel() {
    final steady = _needsSteadying;
    final light = _result!.firm < 0.55;
    final range = _result!.firm - _result!.light;
    final options = stows.lastFountainPenOptions.value
      ..smoothing = steady ? 0.62 : 0.42
      ..streamline = steady ? 0.57 : 0.29
      ..thinning = range > 0.38 ? 0.48 : 0.3;
    HandwritingBeautifier.applyTaper(options, steady ? 0.35 : 0.23);
    stows.handwritingBeautifyLevel.value = steady ? .crisp : .natural;
    stows.stylusPressureCurve.value = light ? .lightEffortless : .balanced;
    stows.calligraphyNibProfile.value = range > 0.38 ? .roundPen : .gelBullet;
    stows.lastFountainPenOptions.notifyListeners();
  }

  void _sample(PointerEvent event) {
    if (event is PointerDownEvent && _pointer == null) {
      if (event.kind != .stylus) {
        setState(() => _finger = true);
        return;
      }
      _finger = false;
      _pointer = event.pointer;
      _lines.add([]);
    }
    if (_pointer != event.pointer) return;
    final span = event.pressureMax - event.pressureMin;
    final p = span > 0
        ? ((event.pressure - event.pressureMin) / span).clamp(0.0, 1.0)
        : 0.0;
    if (!event.pressure.isFinite || !span.isFinite || _lines.last.length >= 2048) return;
    _lines.last.add((event.localPosition, p));
    setState(() {});
  }

  void _finish(PointerEvent event) {
    if (_pointer != event.pointer) return;
    _pointer = null;
    if (event is PointerCancelEvent || _lines.last.length < 4) _lines.removeLast();
    if (!_preview && _lines.length >= 3) {
      _result = StylusCalibration.measure(
        _lines.expand((line) => line.map((sample) => sample.$2)),
      );
    }
    setState(() {});
  }

  void _clear() => setState(() {
    _pointer = null;
    _lines.clear();
    _result = null;
    _finger = false;
    _preview = false;
  });

  @override
  Widget build(BuildContext context) {
    final cs = ColorScheme.of(context);
    final ready = _result != null;
    final stored = stows.stylusCalibration.value.isNotEmpty;
    final count = _lines.length - (_pointer == null ? 0 : 1);
    final label = _finger
        ? '请使用手写笔，手指触摸不会计入校准'
        : _preview
        ? '再写几个字，试试校准后的轻重变化'
        : ready
        ? '已采集到有效压感，可以先试写再应用'
        : count >= 3
        ? '压感变化较小，请再画一条由轻到重的长线'
        : '轻写、正常写、稍用力写三条曲线，再试写「永」和 x²';
    final height = (MediaQuery.sizeOf(context).height * 0.31).clamp(130.0, 238.0);
    return AlertDialog(
      title: const Text('手写笔校准'),
      scrollable: true,
      content: SizedBox(
        width: 520,
        child: Column(
          crossAxisAlignment: .start,
          mainAxisSize: .min,
          children: [
            Text(label, style: TextStyle(color: cs.onSurfaceVariant)),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: const .all(.circular(14)),
              child: Listener(
                key: const ValueKey('calibration-pad'),
                behavior: .opaque,
                onPointerDown: _sample,
                onPointerMove: _sample,
                onPointerUp: _finish,
                onPointerCancel: _finish,
                child: CustomPaint(
                  painter: _SamplePainter(
                    _lines, _preview ? _result : null, cs.primary,
                    cs.surfaceContainerLow, cs.outlineVariant,
                  ),
                  child: SizedBox(height: height, width: double.infinity),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    ready ? '轻压 ${(_result!.light * 100).round()}%    重压 ${(_result!.firm * 100).round()}%'
                        : '已采集 $count 笔',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                if (ready)
                  TextButton(
                    onPressed: () => setState(() => _preview = !_preview),
                    child: Text(_preview ? '原始压感' : '试写对比'),
                  ),
                TextButton(onPressed: _clear, child: const Text('重写')),
              ],
            ),
            if (ready)
              CheckboxListTile(
                dense: true,
                contentPadding: .zero,
                value: _personalize,
                title: Text('同时匹配笔感 · ${_needsSteadying ? '清晰工整' : '自然微修'} · ${_result!.firm - _result!.light > 0.38 ? '圆尖钢笔' : '子弹中性笔'}'),
                onChanged: (v) => setState(() => _personalize = v ?? false),
              ),
            Text('仅在本机保存设置，试写笔迹不会保存。移除校准只重置压感范围。',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          ],
        ),
      ),
      actions: [
        if (stored)
          TextButton(
            onPressed: () {
              stows.stylusCalibration.value = '';
              Navigator.pop(context);
            },
            child: const Text('移除校准'),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: ready ? () {
            stows.stylusCalibration.value = _result!.encode();
            if (_personalize) _applyFeel();
            Navigator.pop(context, true);
          } : null,
          child: const Text('应用校准'),
        ),
      ],
    );
  }
}

class const _SamplePainter(
  final List<List<(Offset, double)>> lines,
  final StylusCalibration? calibration,
  final Color ink,
  final Color paper,
  final Color grid,
) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = paper);
    final paint = Paint()..color = grid.withValues(alpha: 0.65);
    for (var y = 16.0; y < size.height; y += 20) {
      for (var x = 16.0; x < size.width; x += 20) {
        canvas.drawCircle(Offset(x, y), 0.9, paint);
      }
    }
    paint
      ..color = ink
      ..strokeCap = .round;
    for (final line in lines) {
      for (var i = 1; i < line.length; i++) {
        final (point, p) = line[i];
        paint.strokeWidth = 1.2 + 5 * (calibration?.apply(p) ?? p);
        canvas.drawLine(line[i - 1].$1, point, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_SamplePainter oldDelegate) => true;
}
