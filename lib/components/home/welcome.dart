import 'package:material_ui/material_ui.dart';

/// Empty library illustration. The actions live directly above this section.
class const Welcome({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == Brightness.dark;
    return Center(
      child: Padding(
        padding: const .fromLTRB(24, 34, 24, 100),
        child: Column(
          mainAxisSize: .min,
          children: [
            ExcludeSemantics(
              child: SizedBox(
                width: 240,
                height: 190,
                child: CustomPaint(painter: _NotebookPainter(isDark)),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '你的笔记，从这里开始',
              textAlign: .center,
              style: TextStyle(
                color: colors.onSurface,
                fontSize: 20,
                fontWeight: .w600,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '新建一页，或导入资料开始批注',
              textAlign: .center,
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotebookPainter extends CustomPainter {
  const _NotebookPainter(this.dark);
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..isAntiAlias = true;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    paint.color = dark ? const Color(0xFF303D48) : const Color(0xFFE4EDEB);
    canvas.drawOval(const Rect.fromLTWH(-92, -67, 184, 145), paint);

    canvas.save();
    canvas.translate(-37, 1);
    canvas.rotate(-0.17);
    paint.color = dark ? const Color(0xFF6B7C8D) : const Color(0xFFB8C8D6);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-50, -63, 103, 135), const Radius.circular(8)), paint);
    paint.color = dark ? const Color(0xFF8799A6) : const Color(0xFFD1DEE5);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-45, -58, 91, 124), const Radius.circular(5)), paint);
    canvas.restore();

    canvas.save();
    canvas.translate(32, 5);
    canvas.rotate(0.11);
    paint.color = dark ? const Color(0xFF666256) : const Color(0xFFE7D7BC);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-55, -68, 110, 145), const Radius.circular(8)), paint);
    paint.color = dark ? const Color(0xFFCFCCC1) : const Color(0xFFFFFDF7);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-50, -64, 100, 137), const Radius.circular(5)), paint);
    paint.color = dark ? const Color(0xFF93AAA5) : const Color(0xFFAAC7BC);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-34, -42, 35, 5), const Radius.circular(3)), paint);
    paint.color = dark ? const Color(0xFFA9B0AC) : const Color(0xFFD5DED9);
    for (var i = 0; i < 5; i++) {
      final width = i == 4 ? 42.0 : 67.0;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(-34, -21 + i * 13.0, width, 2), const Radius.circular(1)), paint);
    }
    paint.color = dark ? const Color(0xFFC8A67D) : const Color(0xFFE0B989);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-34, 52, 22, 5), const Radius.circular(3)), paint);
    canvas.restore();

    paint.color = dark ? const Color(0xFF8CA9A0) : const Color(0xFF9ABEB1);
    canvas.drawCircle(const Offset(-88, 35), 4, paint);
    paint.color = dark ? const Color(0xFFC2A278) : const Color(0xFFE2BC8A);
    canvas.drawCircle(const Offset(93, -40), 6, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _NotebookPainter oldDelegate) => dark != oldDelegate.dark;
}
