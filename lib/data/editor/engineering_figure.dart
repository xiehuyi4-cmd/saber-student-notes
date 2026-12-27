import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

enum DiagramGroup {
  statics('力学'),
  drawing('尺规'),
  plots('函数'),
  formulas('公式');

  const DiagramGroup(this.title);
  final String title;
}

enum DiagramType {
  beam('简支梁', DiagramGroup.statics),
  force('集中力', DiagramGroup.statics, 'F'),
  distributed('均布载荷', DiagramGroup.statics, 'q'),
  moment('力矩', DiagramGroup.statics, 'M'),
  fixed('固定端', DiagramGroup.statics),
  hinge('固定铰支座', DiagramGroup.statics),
  roller('滚动支座', DiagramGroup.statics),
  dimension('尺寸标注', DiagramGroup.drawing, '100 mm'),
  ruler('直尺', DiagramGroup.drawing),
  triangle('三角板', DiagramGroup.drawing),
  angle('量角器', DiagramGroup.drawing),
  circle('圆规', DiagramGroup.drawing),
  parallel('平行线', DiagramGroup.drawing),
  normal('垂线', DiagramGroup.drawing),
  axes('坐标轴', DiagramGroup.plots),
  line('直线', DiagramGroup.plots),
  parabola('抛物线', DiagramGroup.plots),
  sine('正弦', DiagramGroup.plots),
  cosine('余弦', DiagramGroup.plots),
  formula('常用公式', DiagramGroup.formulas, 'ΣFₓ = 0   ΣFᵧ = 0   ΣM = 0');

  const DiagramType(this.title, this.group, [this.label = '']);
  final String title;
  final String label;
  final DiagramGroup group;
}

String engineeringNumber(double n) {
  if (n.abs() < .005) return '0';
  return n.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
}

/// Pin at A, roller at B. One vertical downward point load; no self-weight.
class SimplySupportedBeam {
  const SimplySupportedBeam({this.span = 6, this.load = 12, this.distance = 2})
    : assert(span > 0 && distance >= 0 && distance <= span && load >= 0);

  final double span;
  final double load;
  final double distance;
  double get right => load * distance / span;
  double get left => load - right;
}

/// Angles are measured counterclockwise from the positive x axis.
double snapEngineeringAngle(double angle, {bool snap = true}) =>
    (snap ? (angle / 15).round() * 15.0 : angle.roundToDouble()).clamp(
      -180.0,
      180.0,
    );

/// Uses a single vector scene for live preview and transparent PNG generation.
/// Bounds include bearing labels, arrowheads and antialiasing at every angle.
class EngineeringFigure extends CustomPainter {
  const EngineeringFigure(
    this.type, {
    this.ink = const Color(0xff1b4143),
    this.rotation = 0,
    this.angle = 45,
    this.label = '',
    this.scale = 1,
    this.weight = 2,
    this.value = 1,
    this.shift = 0,
    this.clockwise = false,
    this.showReactions = true,
    this.beam = const SimplySupportedBeam(),
  });
  final DiagramType type;
  final Color ink;
  final double rotation, angle, scale, weight, value, shift;
  final String label;
  final bool clockwise, showReactions;
  final SimplySupportedBeam beam;

  double get _radians => -rotation * math.pi / 180;
  Size get _size => switch (type) {
    .beam => const Size(580, 340),
    .force => const Size(300, 96),
    .distributed => const Size(370, 160),
    .moment => const Size(216, 216),
    .fixed || .hinge || .roller => const Size(170, 150),
    .dimension => const Size(370, 112),
    .ruler => const Size(370, 88),
    .triangle => const Size(346, 222),
    .angle => const Size(374, 232),
    .circle => const Size(316, 316),
    .parallel || .normal => const Size(370, 204),
    .formula => const Size(510, 96),
    _ => const Size(496, 330),
  };
  Size get bounds {
    final w = _size.width;
    final h = _size.height;
    final c = math.cos(_radians).abs();
    final s = math.sin(_radians).abs();
    return Size(w * c + h * s, h * c + w * s);
  }

  double evaluate(double x) => switch (type) {
    .sine => value * math.sin(x) + shift,
    .cosine => value * math.cos(x) + shift,
    .parabola => value * x * x + shift,
    .line => value * x + shift,
    _ => throw StateError('No function selected'),
  };
  String get equation {
    final term = switch (type) {
      .sine => 'sin(x)',
      .cosine => 'cos(x)',
      .parabola => 'x²',
      .line => 'x',
      _ => '',
    };
    if (term.isEmpty) return '';
    if (value == 0) return 'y = ${engineeringNumber(shift)}';
    final a = value == 1
        ? ''
        : value == -1
        ? '−'
        : engineeringNumber(value);
    final b = shift == 0
        ? ''
        : ' ${shift < 0 ? '−' : '+'} ${engineeringNumber(shift.abs())}';
    return 'y = $a$term$b';
  }

  Future<Uint8List> png() async {
    final recorder = ui.PictureRecorder();
    final size = bounds * (3 * scale);
    paint(Canvas(recorder), size);
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(
        size.width.ceil(),
        size.height.ceil(),
      );
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) throw StateError('PNG encoding failed');
        return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  @override
  bool shouldRepaint(EngineeringFigure oldDelegate) => true;

  @override
  void paint(Canvas canvas, Size size) {
    final factor = math.min(
      size.width / bounds.width,
      size.height / bounds.height,
    );
    if (!factor.isFinite || factor <= 0) return;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(factor);
    canvas.rotate(_radians);
    final d = _Drafting(canvas, ink, weight);
    switch (type) {
      case .beam:
        d.beam(beam, showReactions);
      case .force:
        d.arrow(const Offset(-126, 14), const Offset(126, 14));
        d.text(label, 0, -17, width: 256);
      case .distributed:
        d.line(-154, -24, 154, -24);
        for (var i = 0; i < 9; i++) {
          final x = -154 + i * 38.5;
          d.arrow(Offset(x, -24), Offset(x, 58));
        }
        d.text(label, 0, -52, width: 300);
      case .moment:
        const radius = 78.0;
        final sweep = (clockwise ? 1 : -1) * math.pi * 1.6;
        const start = -math.pi * .4;
        canvas.drawArc(
          Rect.fromCircle(center: Offset.zero, radius: radius),
          start,
          sweep,
          false,
          d.pen(),
        );
        d.head(
          Offset.fromDirection(start + sweep, radius),
          start + sweep + sweep.sign * math.pi / 2,
        );
        d.text(label, 0, 0, width: 110);
      case .hinge || .roller:
        d.support(0, -38, roller: type == DiagramType.roller, scale: 1.6);
      case .fixed:
        d.line(-32, -60, -32, 60);
        for (var i = 0; i < 10; i++) {
          final y = -60 + i * 12.0;
          d.line(-32, y, -46, y + 12, width: 1.4);
        }
        d.line(-32, 0, 62, 0, width: 5);
      case .dimension:
        d.line(-156, -32, -156, 41);
        d.line(156, -32, 156, 41);
        d.arrow(const Offset(-156, 21), const Offset(156, 21), both: true);
        d.text(label, 0, -5, width: 270);
      case .ruler:
        d.line(-150, 23, 150, 23);
        for (var i = 0; i <= 100; i++) {
          final x = i * 3.0 - 150;
          final major = i.remainder(10) == 0;
          d.line(
            x,
            23,
            x,
            major
                ? 1
                : i.remainder(5) == 0
                ? 9
                : 15,
            width: major ? weight : 1,
          );
          if (major) d.text('${i ~/ 10}', x, -16, size: 14, width: 27);
        }
      case .triangle:
        final ratio = math.tan(angle * math.pi / 180);
        final width = math.min(290.0, 176 / ratio);
        final height = width * ratio;
        canvas.translate((width - 290) * .5, (height - 176) * .5);
        final r = 145 - width;
        d.line(r, 88, 145, 88);
        d.line(145, 88, 145, 88 - height);
        d.line(r, 88, 145, 88 - height);
        d.line(130, 88, 130, 73);
        d.line(130, 73, 145, 73);
        d.text('${angle.round()}°', r - 9, 47, size: 16, width: 40);
      case .angle:
        canvas.translate(0, 57);
        d.line(-152, 0, 152, 0);
        canvas.drawArc(
          Rect.fromCircle(center: Offset.zero, radius: 144),
          math.pi,
          math.pi,
          false,
          d.pen(),
        );
        for (var i = 0; i <= 180; i += 5) {
          final t = -i * math.pi / 180;
          final p = Offset.fromDirection(t, 144);
          final q = Offset.fromDirection(t, i.remainder(15) == 0 ? 131 : 138);
          canvas.drawLine(p, q, d.pen(1.3));
          if (i.remainder(30) == 0) {
            final o = Offset.fromDirection(t, 161);
            d.text('$i', o.dx, o.dy, width: 42, size: 14);
          }
        }
        final t = -angle * math.pi / 180;
        canvas.drawLine(
          Offset.zero,
          Offset.fromDirection(t, 144),
          d.pen(weight + 1, d.accent),
        );
        canvas.drawArc(
          Rect.fromCircle(center: Offset.zero, radius: 42),
          0,
          t,
          false,
          d.pen(2, d.accent),
        );
        d.text('${angle.round()}°', 0, 30, size: 20);
      case .circle:
        final circle = Rect.fromCircle(center: Offset.zero, radius: value);
        if (angle == 360) {
          canvas.drawOval(circle, d.pen());
        } else {
          canvas.drawArc(circle, 0, -angle * math.pi / 180, false, d.pen());
        }
      case .parallel:
        for (final y in [-value / 2, value / 2]) {
          d.line(-160, y, 160, y);
        }
      case .normal:
        d.line(-160, 72, 160, 72);
        d.line(0, 72, 0, -78);
        d.line(0, 52, 20, 52);
        d.line(20, 52, 20, 72);
      case .formula:
        d.text(label, 0, 0, width: 475, size: 32);
      case .axes || .line || .parabola || .sine || .cosine:
        d.plot(this);
    }
    canvas.restore();
  }
}

class _Drafting {
  _Drafting(this.canvas, this.ink, this.weight);
  final Canvas canvas;
  final Color ink;
  final double weight;
  Color get accent => ink.computeLuminance() > .5
      ? const Color(0xffffa591)
      : const Color(0xffb3452f);

  Paint pen([double? width, Color? color]) => Paint()
    ..color = color ?? ink
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = width ?? weight;

  void line(double x1, double y1, double x2, double y2, {double? width}) =>
      canvas.drawLine(Offset(x1, y1), Offset(x2, y2), pen(width));

  void text(
    String label,
    double x,
    double y, {
    double width = 160,
    double size = 22,
    Color? color,
  }) {
    if (label.trim().isEmpty) return;
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: color ?? ink,
          fontSize: size,
          fontWeight: FontWeight.w500,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    canvas.save();
    canvas.translate(x, y);
    canvas.scale((width / painter.width).clamp(.05, 1.0));
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    canvas.restore();
    painter.dispose();
  }

  void head(Offset end, double direction, {Color? color}) {
    final length = 11 + weight;
    final p1 = end - Offset.fromDirection(direction - .33, length);
    final p2 = end - Offset.fromDirection(direction + .33, length);
    canvas.drawPath(
      Path()
        ..moveTo(end.dx, end.dy)
        ..lineTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy)
        ..close(),
      Paint()..color = color ?? ink,
    );
  }

  void arrow(Offset start, Offset end, {bool both = false, Color? color}) {
    final dir = (end - start).direction;
    canvas.drawLine(start, end, pen(weight, color));
    head(end, dir, color: color);
    if (both) head(start, dir + math.pi, color: color);
  }

  void support(double x, double y, {required bool roller, double scale = 1}) {
    canvas.save();
    canvas.translate(x, y);
    canvas.scale(scale);
    final base = roller ? 20.0 : 28.0;
    canvas.drawCircle(Offset.zero, 4, pen());
    canvas.drawPath(
      Path()
        ..moveTo(0, 4)
        ..lineTo(-16, base)
        ..lineTo(16, base)
        ..close(),
      pen(),
    );
    if (roller) {
      for (final dx in [-9.0, 9.0]) {
        canvas.drawCircle(Offset(dx, 24), 4, pen(1.4));
      }
    }
    line(-25, 28, 25, 28);
    for (var i = 0; i < 7; i++) {
      final px = -19 + i * 7.0;
      line(px, 28, px - 6, 35, width: 1.2);
    }
    canvas.restore();
  }

  void beam(SimplySupportedBeam b, bool reactions) {
    final loadX = 436 * b.distance / b.span - 218;
    line(-218, -22, 218, -22, width: weight + 3);
    support(-218, -15, roller: false);
    support(218, -15, roller: true);
    text('A', -245, -36, size: 19);
    text('B', 245, -36, size: 19);
    arrow(Offset(loadX, -113), Offset(loadX, -26), color: accent);
    text(
      '${engineeringNumber(b.load)} kN',
      loadX,
      -137,
      width: 135,
      size: 21,
      color: accent,
    );
    if (reactions) {
      for (final (x, n) in [(-218.0, b.left), (218.0, b.right)]) {
        arrow(Offset(x, 79), Offset(x, 30));
        text(
          '${engineeringNumber(n)} kN',
          x - x.sign * 71,
          56,
          width: 110,
          size: 19,
        );
      }
    }
    for (final x in [-218.0, loadX, 218.0]) {
      line(x, 102, x, 144, width: 1.4);
      line(x - 5, 137, x + 5, 127, width: 2);
    }
    line(-218, 132, 218, 132, width: 1.2);
    for (final (x, distance) in [
      (-218.0, b.distance),
      (218.0, b.span - b.distance),
    ]) {
      final outside = (x - loadX).abs() < 68;
      if (outside) line(x, 132, x.sign * 279, 132, width: 1.2);
      text(
        '${engineeringNumber(distance)} m',
        outside ? x.sign * 252 : (x + loadX) / 2,
        111,
        width: 58,
        size: 18,
      );
    }
  }

  void plot(EngineeringFigure f) {
    // One unit has the same physical length on each axis.
    const step = 27.0;
    canvas.save();
    canvas.translate(0, 12);
    arrow(const Offset(-202, 0), const Offset(208, 0));
    arrow(const Offset(0, 128), const Offset(0, -125));
    text('x', 222, 0, size: 18);
    text('y', 15, -121, size: 18);
    for (var i = -7; i <= 7; i++) {
      if (i == 0) continue;
      final at = i * step;
      line(at, 0, at, -5, width: 1.3);
      if (i.isEven) text('$i', at, 14, size: 14);
      if (i.abs() <= 4) {
        line(0, -at, 5, -at, width: 1.3);
        if (i.isEven) text('$i', -15, -at, size: 14);
      }
    }
    text('0', -10, 12, size: 14);
    if (f.type != DiagramType.axes) {
      text(f.equation, 0, -150, size: 19, color: accent, width: 350);
      canvas.clipRect(const Rect.fromLTRB(-202, -125, 208, 128));
      final path = Path();
      for (var i = -404; i <= 416; i++) {
        final x = i / 2;
        final y = -step * f.evaluate(x / step);
        if (i == -404) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, pen(weight + .8, accent));
    }
    canvas.restore();
  }
}
