import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/data/is_this_a_test.dart';

/// Brief, non-blocking cold-launch bookplate animation for Saber.
///
/// Draws a single variable-width calligraphic "S" flourish over a faint
/// dot-grid paper surface, reveals the wordmark with a crisp accent ink rule,
/// and softly dissolves to expose the already-mounted home workspace beneath.
///
/// - Plays once per cold app session (never on background resume).
/// - Tap anywhere to skip immediately (`160ms` ease-out fade).
/// - Respects `MediaQuery.disableAnimationsOf(context)` with a gentle `220ms`
///   opacity dissolve.
class LaunchSplashOverlay extends StatefulWidget {
  const new({
    super.key,
    required this.child,
    this.forceShowForTesting = false,
  });

  final Widget child;

  /// Allows widget tests to exercise the animation deterministically even
  /// when [isThisATest] is true.
  @visibleForTesting
  final bool forceShowForTesting;

  static var _hasPlayedThisSession = false;

  @visibleForTesting
  static void resetSessionForTesting() {
    _hasPlayedThisSession = false;
  }

  @override
  State<LaunchSplashOverlay> createState() => _LaunchSplashOverlayState();
}

class _LaunchSplashOverlayState extends State<LaunchSplashOverlay>
    with TickerProviderStateMixin {
  static const _totalDuration = Duration(milliseconds: 1120);
  static const _reducedDuration = Duration(milliseconds: 220);
  static const _skipDuration = Duration(milliseconds: 160);
  static const _easeOutCurve = Cubic(0.23, 1.0, 0.32, 1.0);

  AnimationController? _mainController;
  AnimationController? _skipController;
  var _dismissed = false;
  var _started = false;
  var _reducedMotion = false;

  bool get _shouldAnimate =>
      widget.forceShowForTesting ||
      (!isThisATest && !LaunchSplashOverlay._hasPlayedThisSession);

  @override
  void initState() {
    super.initState();
    if (!_shouldAnimate) {
      _dismissed = true;
    } else if (!widget.forceShowForTesting) {
      LaunchSplashOverlay._hasPlayedThisSession = true;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_dismissed || _started) return;
    _started = true;
    _reducedMotion = MediaQuery.disableAnimationsOf(context);

    final controller = AnimationController(
      vsync: this,
      duration: _reducedMotion ? _reducedDuration : _totalDuration,
    );
    controller.addStatusListener((status) {
      if (status == .completed && mounted) {
        setState(() => _dismissed = true);
      }
    });
    _mainController = controller;
    controller.forward();
  }

  void _skip() {
    if (_dismissed || _skipController != null) return;
    _mainController?.stop();
    final skip = AnimationController(vsync: this, duration: _skipDuration);
    skip.addStatusListener((status) {
      if (status == .completed && mounted) {
        setState(() => _dismissed = true);
      }
    });
    _skipController = skip;
    setState(() {});
    skip.forward();
  }

  @override
  void dispose() {
    _mainController?.dispose();
    _skipController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_dismissed || _mainController == null) {
      return widget.child;
    }

    final colorScheme = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;
    final paperColor = isDark ? SaberTheme.darkCanvas : SaberTheme.lightCanvas;
    final inkColor = isDark ? SaberTheme.darkInk : SaberTheme.lightInk;
    final accentColor = colorScheme.primary;
    final dotColor = inkColor.withValues(alpha: isDark ? 0.08 : 0.065);

    final listenable = _skipController != null
        ? Listenable.merge([_mainController!, _skipController!])
        : _mainController!;

    return Stack(
      fit: .passthrough,
      children: [
        widget.child,
        Positioned.fill(
          child: AnimatedBuilder(
            animation: listenable,
            builder: (context, _) {
              final raw = _mainController!.value;
              final skipProgress = _skipController?.value ?? 0.0;
              final skipOpacity =
                  1.0 -
                  _easeOutCurve.transform(skipProgress.clamp(0.0, 1.0).toDouble());

              final double overlayOpacity;
              final double overlayScale;
              final double strokeProgress;
              final double wordmarkProgress;
              final double ruleProgress;

              if (_reducedMotion) {
                overlayOpacity =
                    (1.0 - _easeOutCurve.transform(raw)) * skipOpacity;
                overlayScale = 1.0;
                strokeProgress = 1.0;
                wordmarkProgress = 1.0;
                ruleProgress = 1.0;
              } else {
                strokeProgress = _easeOutCurve.transform(
                  (raw / 0.50).clamp(0.0, 1.0).toDouble(),
                );
                wordmarkProgress = _easeOutCurve.transform(
                  ((raw - 0.34) / 0.32).clamp(0.0, 1.0).toDouble(),
                );
                ruleProgress = _easeOutCurve.transform(
                  ((raw - 0.44) / 0.26).clamp(0.0, 1.0).toDouble(),
                );
                final exitT = _easeOutCurve.transform(
                  ((raw - 0.74) / 0.26).clamp(0.0, 1.0).toDouble(),
                );
                overlayOpacity = (1.0 - exitT) * skipOpacity;
                overlayScale = 1.0 + 0.024 * exitT;
              }

              return GestureDetector(
                key: const ValueKey('launch_splash_overlay'),
                behavior: .opaque,
                onTap: _skip,
                child: Opacity(
                  opacity: overlayOpacity.clamp(0.0, 1.0).toDouble(),
                  child: Transform.scale(
                    scale: overlayScale,
                    child: ColoredBox(
                      color: paperColor,
                      child: CustomPaint(
                        painter: _DotGridPaperPainter(dotColor: dotColor),
                        child: Center(
                          child: Column(
                            mainAxisSize: .min,
                            children: [
                              SizedBox(
                                width: 112,
                                height: 84,
                                child: CustomPaint(
                                  painter: _CalligraphyFlourishPainter(
                                    progress: strokeProgress,
                                    inkColor: inkColor,
                                    accentColor: accentColor,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Opacity(
                                opacity: wordmarkProgress,
                                child: Transform.translate(
                                  offset: Offset(
                                    0,
                                    (1.0 - wordmarkProgress) * 8.0,
                                  ),
                                  child: Text(
                                    'Saber',
                                    style: TextStyle(
                                      fontSize: 28,
                                      fontWeight: .w600,
                                      letterSpacing:
                                          1.6 - 1.2 * wordmarkProgress,
                                      height: 1.1,
                                      color: inkColor,
                                      decoration: .none,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: 52,
                                height: 2.5,
                                child: Center(
                                  child: Transform.scale(
                                    scaleX: ruleProgress
                                        .clamp(0.001, 1.0)
                                        .toDouble(),
                                    child: Opacity(
                                      opacity: (ruleProgress * 0.9)
                                          .clamp(0.0, 1.0)
                                          .toDouble(),
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: accentColor,
                                          borderRadius: const .all(
                                            .circular(2),
                                          ),
                                        ),
                                        child: const SizedBox.expand(),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _DotGridPaperPainter extends CustomPainter {
  const new({required this.dotColor});

  final Color dotColor;

  @override
  void paint(Canvas canvas, Size size) {
    const spacing = 26.0;
    final paint = Paint()
      ..color = dotColor
      ..style = .fill;

    final startX = (size.width % spacing) * 0.5;
    final startY = (size.height % spacing) * 0.5;
    for (var y = startY; y < size.height; y += spacing) {
      for (var x = startX; x < size.width; x += spacing) {
        canvas.drawCircle(Offset(x, y), 0.9, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotGridPaperPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor;
}

class _CalligraphyFlourishPainter extends CustomPainter {
  const new({
    required this.progress,
    required this.inkColor,
    required this.accentColor,
  });

  final double progress;
  final Color inkColor;
  final Color accentColor;

  static Path _buildSpinePath(Size size) {
    final sx = size.width / 112.0;
    final sy = size.height / 84.0;
    return Path()
      ..moveTo(82 * sx, 18 * sy)
      ..cubicTo(62 * sx, 4 * sy, 28 * sx, 8 * sy, 28 * sx, 28 * sy)
      ..cubicTo(28 * sx, 46 * sy, 86 * sx, 42 * sy, 84 * sx, 60 * sy)
      ..cubicTo(82 * sx, 76 * sy, 46 * sx, 80 * sy, 22 * sx, 68 * sy);
  }

  static double _smoothstep(double edge0, double edge1, double x) {
    final t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final drawT = progress.clamp(0.0, 1.0);
    if (drawT <= 0.005) return;

    final spine = _buildSpinePath(size);
    final metrics = spine.computeMetrics().toList(growable: false);
    if (metrics.isEmpty) return;
    final metric = metrics.first;
    final activeLength = metric.length * drawT;
    if (activeLength <= 0.5) return;

    const sampleCount = 56;
    final leftSide = <Offset>[];
    final rightSide = <Offset>[];
    Offset? tipPosition;

    for (var i = 0; i <= sampleCount; i++) {
      final frac = i / sampleCount;
      final dist = activeLength * frac;
      final tangent = metric.getTangentForOffset(dist);
      if (tangent == null) continue;

      final u = (dist / metric.length).clamp(0.0, 1.0);
      final vec = tangent.vector;
      final vecLen = vec.distance;
      if (vecLen < 0.0001) continue;
      final nx = -vec.dy / vecLen;
      final ny = vec.dx / vecLen;

      final entryTaper = _smoothstep(0.0, 0.14, u);
      final exitTaper = _smoothstep(0.0, 0.22, 1.0 - u);
      final tipTaper = drawT < 0.99 ? _smoothstep(0.0, 0.08, 1.0 - frac) : 1.0;
      final nibAngle = math.atan2(vec.dy, vec.dx);
      final nibMod = 0.68 + 0.32 * math.sin(nibAngle - 0.55).abs();
      final halfWidth =
          0.7 + 2.75 * entryTaper * exitTaper * tipTaper * nibMod;

      final pos = tangent.position;
      leftSide.add(Offset(pos.dx + nx * halfWidth, pos.dy + ny * halfWidth));
      rightSide.add(Offset(pos.dx - nx * halfWidth, pos.dy - ny * halfWidth));
      tipPosition = pos;
    }

    if (leftSide.length < 2) return;

    final ribbon = Path()..moveTo(leftSide.first.dx, leftSide.first.dy);
    for (var i = 1; i < leftSide.length; i++) {
      ribbon.lineTo(leftSide[i].dx, leftSide[i].dy);
    }
    for (var i = rightSide.length - 1; i >= 0; i--) {
      ribbon.lineTo(rightSide[i].dx, rightSide[i].dy);
    }
    ribbon.close();

    canvas.drawPath(
      ribbon,
      Paint()
        ..color = inkColor
        ..style = .fill
        ..isAntiAlias = true,
    );

    // Subtle ink-nib accent glint tracking the active writing tip.
    if (tipPosition != null && drawT > 0.02 && drawT < 0.98) {
      final tipAlpha = _smoothstep(0.02, 0.12, drawT) *
          (1.0 - _smoothstep(0.84, 0.98, drawT));
      canvas.drawCircle(
        tipPosition,
        8.0,
        Paint()
          ..color = accentColor.withValues(alpha: 0.16 * tipAlpha)
          ..style = .fill,
      );
      canvas.drawCircle(
        tipPosition,
        2.8,
        Paint()
          ..color = accentColor.withValues(alpha: 0.85 * tipAlpha)
          ..style = .fill,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CalligraphyFlourishPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.inkColor != inkColor ||
      oldDelegate.accentColor != accentColor;
}
