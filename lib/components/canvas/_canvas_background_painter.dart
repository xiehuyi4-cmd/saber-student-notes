import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/editor/paper_guides.dart';
import 'package:saber/data/extensions/color_extensions.dart';
import 'package:sbn/canvas_background_pattern.dart';

class CanvasBackgroundPainter extends CustomPainter {
  const new({
    required this.invert,
    required this.backgroundColor,
    this.backgroundPattern = .none,
    required this.lineHeight,
    required this.lineThickness,
    this.primaryColor = Colors.blue,
    this.secondaryColor = Colors.red,
    this.preview = false,
    this.guides = const PaperGuides(),
  });

  final bool invert;
  final Color backgroundColor;

  /// The pattern to use for the background. See [CanvasBackgroundPatterns].
  final CanvasBackgroundPattern backgroundPattern;

  /// The height between each line in the background pattern
  final int lineHeight;
  final int lineThickness;
  final Color primaryColor, secondaryColor;

  /// Whether to draw the background pattern in a preview mode (more opaque).
  final bool preview;
  final PaperGuides guides;

  void _paintMetricGrid(Canvas canvas, Size size, Paint paint, double tone) {
    final pitch = guides.cell(size.shortestSide);
    if (!pitch.isFinite || pitch <= 0 || size.longestSide / pitch > 4000) return;
    for (var axis = 0; axis < 2; axis++) {
      final across = axis == 0;
      final length = across ? size.width : size.height;
      for (var i = 1; i * pitch < length; i++) {
        final major = guides.major && i % 5 == 0;
        paint
          ..color = primaryColor.withValues(alpha: tone * (major ? 1.32 : 0.68))
          ..strokeWidth = lineThickness * (major ? 0.44 : 0.25);
        final d = i * pitch;
        canvas.drawLine(across ? Offset(d, 0) : Offset(0, d),
            across ? Offset(d, size.height) : Offset(size.width, d), paint);
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final canvasRect = Offset.zero & size;
    final paint = Paint();

    paint.color = backgroundColor.withInversion(invert);
    canvas.drawRect(canvasRect, paint);

    if (backgroundPattern == .none) return;
    final tone = preview ? 0.46 : guides.strength / 100;
    if (backgroundPattern == .grid && guides.metric) {
      _paintMetricGrid(canvas, size, paint, tone);
      return;
    }
    paint.strokeWidth = lineThickness *
        (backgroundPattern == .grid || backgroundPattern == .lined ||
            backgroundPattern == .cornell ? 0.32 : 1.0);

    if (backgroundPattern.requiresClipping) {
      canvas.save();
      canvas.clipRect(canvasRect);
    }

    final line = primaryColor.withValues(
      alpha: backgroundPattern == .dots ? tone : tone * 0.8,
    );
    final margin = secondaryColor.withValues(alpha: tone);
    for (final element in getPatternElements(
      pattern: backgroundPattern,
      size: size,
      lineHeight: backgroundPattern == .dots
          ? guides.spacing(lineHeight) : lineHeight.clamp(1, 10000),
    )) {
      paint.color = element.secondaryColor ? margin : line;

      if (element.isLine) {
        canvas.drawLine(element.start, element.end, paint);
      } else {
        canvas.drawCircle(element.start, guides.diameter / 2, paint);
      }
    }

    if (backgroundPattern.requiresClipping) {
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(CanvasBackgroundPainter oldDelegate) =>
      kDebugMode ||
      oldDelegate.invert != invert ||
      oldDelegate.backgroundColor != backgroundColor ||
      oldDelegate.backgroundPattern != backgroundPattern ||
      oldDelegate.lineHeight != lineHeight ||
      oldDelegate.lineThickness != lineThickness ||
      oldDelegate.preview != preview ||
      oldDelegate.guides != guides ||
      oldDelegate.primaryColor != primaryColor ||
      oldDelegate.secondaryColor != secondaryColor;

  static Iterable<PatternElement> getPatternElements({
    required CanvasBackgroundPattern pattern,
    required Size size,
    required int lineHeight,
  }) sync* {
    switch (pattern) {
      case .none:
        return;
      case .collegeLtr:
      case .collegeRtl:
      case .lined:
        // horizontal lines
        for (double y = lineHeight * 2; y < size.height; y += lineHeight) {
          yield PatternElement(
            Offset(0, y),
            Offset(size.width, y),
            isLine: true,
          );
        }

        // vertical line
        if (pattern == .collegeLtr) {
          yield PatternElement(
            Offset(lineHeight * 2, 0),
            Offset(lineHeight * 2, size.height),
            isLine: true,
            secondaryColor: true,
          );
        } else if (pattern == .collegeRtl) {
          yield PatternElement(
            Offset(size.width - lineHeight * 2, 0),
            Offset(size.width - lineHeight * 2, size.height),
            isLine: true,
            secondaryColor: true,
          );
        }
      case .grid:
        for (double y = lineHeight * 2; y < size.height; y += lineHeight) {
          yield PatternElement(
            Offset(0, y),
            Offset(size.width, y),
            isLine: true,
          );
        }
        for (double x = 0; x < size.width; x += lineHeight) {
          yield PatternElement(
            Offset(x, lineHeight * 2),
            Offset(x, size.height),
            isLine: true,
          );
        }
      case .dots:
        for (double y = lineHeight * 2; y <= size.height; y += lineHeight) {
          for (double x = 0; x <= size.width; x += lineHeight) {
            yield PatternElement(Offset(x, y), Offset(x, y), isLine: false);
          }
        }
      case .staffs:
      case .tablature:
        final staffSpaces = pattern == .staffs ? 4 : 5;
        final staffHeight = lineHeight * staffSpaces;
        final staffSpacing = lineHeight * 3;

        for (
          double topOfStaff = staffSpacing.toDouble() - lineHeight;
          topOfStaff + staffHeight < size.height;
          topOfStaff += staffHeight + staffSpacing
        ) {
          // horizontal lines
          for (int line = 0; line < staffSpaces + 1; line++) {
            yield PatternElement(
              Offset(lineHeight.toDouble(), topOfStaff + lineHeight * line),
              Offset(size.width - lineHeight, topOfStaff + lineHeight * line),
              isLine: true,
            );
          }

          // vertical lines on either side
          yield PatternElement(
            Offset(lineHeight.toDouble(), topOfStaff),
            Offset(lineHeight.toDouble(), topOfStaff + staffHeight),
            isLine: true,
          );
          yield PatternElement(
            Offset(size.width - lineHeight, topOfStaff),
            Offset(size.width - lineHeight, topOfStaff + staffHeight),
            isLine: true,
          );
        }
      case .cornell:
        // half-width line for name field
        yield PatternElement(
          Offset(lineHeight.toDouble(), lineHeight * 2),
          Offset(size.width / 2 - lineHeight / 2, lineHeight * 2),
          isLine: true,
        );
        // half-width line for date field
        yield PatternElement(
          Offset(size.width / 2 + lineHeight / 2, lineHeight * 2),
          Offset(size.width - lineHeight, lineHeight * 2),
          isLine: true,
        );
        // full-width line for title field
        yield PatternElement(
          Offset(lineHeight.toDouble(), lineHeight * 3),
          Offset(size.width - lineHeight, lineHeight * 3),
          isLine: true,
        );

        // lines for main notes
        final left = size.width * 0.35; // 35% width reserved for cues column
        final bottom = size.height * 0.7; // 30% height reserved for summary
        for (double y = lineHeight * 5; y < bottom; y += lineHeight) {
          yield PatternElement(
            Offset(left, y),
            Offset(size.width - lineHeight, y),
            isLine: true,
          );
        }
      case .exercise:
      case .mistakeReview:
        // Leave generous room for equations and handwriting. A review page
        // has three stronger separators; all coordinates stay inside the page.
        final spacing = lineHeight * (pattern == .exercise ? 3 : 2);
        for (double y = lineHeight * 2; y < size.height; y += spacing) {
          final row = (y / lineHeight).round();
          yield PatternElement(
            Offset(0, y),
            Offset(size.width, y),
            secondaryColor: pattern == .mistakeReview &&
                (row == 4 || row == 10 || row == 18),
          );
        }
      case .englishReading:
        // Two-column English intensive reading / translation sheet.
        for (double y = lineHeight * 2; y < size.height; y += lineHeight) {
          yield PatternElement(
            Offset(0, y),
            Offset(size.width, y),
            secondaryColor: y == lineHeight * 2,
          );
        }
        yield PatternElement(
          Offset(size.width * 0.5, 0),
          Offset(size.width * 0.5, size.height),
          secondaryColor: true,
        );
      case .vocabDictation:
        // Two-column English vocabulary dictation sheet (left term, right meaning).
        for (double y = lineHeight * 2; y < size.height; y += lineHeight * 2) {
          yield PatternElement(
            Offset(0, y),
            Offset(size.width, y),
            secondaryColor: y == lineHeight * 2,
          );
        }
        yield PatternElement(
          Offset(size.width * 0.38, 0),
          Offset(size.width * 0.38, size.height),
          secondaryColor: true,
        );
      case .englishFourLine:
        // Classic 4-line English penmanship grid with highlighted baseline.
        final bandStep = lineHeight * 5;
        for (double bandTop = lineHeight * 2;
            bandTop + lineHeight * 3 < size.height;
            bandTop += bandStep) {
          for (var line = 0; line < 4; line++) {
            final y = bandTop + line * lineHeight;
            yield PatternElement(
              Offset(0, y),
              Offset(size.width, y),
              secondaryColor: line == 2,
            );
          }
        }
    }
  }
}

class PatternElement {
  final Offset start, end;

  /// Whether this is a line or a dot
  final bool isLine;

  /// Whether this should use a secondary color
  final bool secondaryColor;

  const new(
    this.start,
    this.end, {
    this.isLine = true,
    this.secondaryColor = false,
  });
}
