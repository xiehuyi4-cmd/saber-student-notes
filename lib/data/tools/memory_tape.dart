import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';

/// Active-recall Memory Tape (遮挡背诵胶带) utilities.
///
/// Memory Tape strips are persisted seamlessly inside `.sbn2` pages as
/// straight `ToolId.highlighter` strokes tagged with [tapeAlpha] (`246`),
/// preserving full backward compatibility with undo/redo, eraser, and backups.
/// Tapping a tape strip toggles its temporary reveal state during review.
abstract final class MemoryTape {
  /// Sentinel alpha byte (`0xF6 = 246`) distinguishing opaque study-occlusion
  /// tape strips from normal translucent highlighter ink (`alpha = 100`).
  static const tapeAlpha = 246;

  /// Whether the Highlighter tool currently draws active-recall Memory Tape.
  static final isTapeModeEnabled = ValueNotifier<bool>(false);

  /// Global session toggle to temporarily peek under every tape strip on page.
  static final revealAllInSession = ValueNotifier<bool>(false);

  /// Incremented whenever individual tape strips are revealed or re-covered.
  static final revision = ValueNotifier<int>(0);

  static final Set<Stroke> _revealedStrokes = Set<Stroke>.identity();

  /// Encodes a highlighter [color] with [tapeAlpha] so it renders and persists
  /// as a Memory Tape strip.
  static Color encodeTapeColor(Color color) => color.withAlpha(tapeAlpha);

  /// Restores normal highlighter translucency (`alpha = 100`) when leaving tape mode.
  static Color decodeNormalHighlighterColor(Color color, int normalAlpha) =>
      color.withAlpha(normalAlpha);

  /// Returns `true` if [stroke] is a persisted Memory Tape occlusion strip.
  static bool isTapeStroke(Stroke stroke) {
    if (stroke.toolId != .highlighter) return false;
    final alphaByte = (stroke.color.a * 255.0).round();
    return alphaByte == tapeAlpha;
  }

  /// Returns `true` if [stroke] is currently uncovered for self-testing.
  static bool isRevealed(Stroke stroke) =>
      revealAllInSession.value || _revealedStrokes.contains(stroke);

  /// Toggles the temporary reveal state of a single [tapeStroke].
  static bool toggleReveal(Stroke tapeStroke) {
    final nowRevealed = !_revealedStrokes.remove(tapeStroke);
    if (nowRevealed) {
      _revealedStrokes.add(tapeStroke);
    }
    revision.value++;
    return nowRevealed;
  }

  /// Sets reveal state for all [pageStrokes] on the active page.
  static void setPageRevealed(Iterable<Stroke> pageStrokes, bool revealed) {
    var changed = false;
    for (final s in pageStrokes) {
      if (!isTapeStroke(s)) continue;
      if (revealed) {
        if (_revealedStrokes.add(s)) changed = true;
      } else {
        if (_revealedStrokes.remove(s)) changed = true;
      }
    }
    if (revealAllInSession.value != revealed) {
      revealAllInSession.value = revealed;
      changed = true;
    }
    if (changed) {
      revision.value++;
    }
  }

  static void resetForTesting() {
    _revealedStrokes.clear();
    isTapeModeEnabled.value = false;
    revealAllInSession.value = false;
    revision.value++;
  }

  /// Hit-tests [tapPoint] against Memory Tape strips on a page (topmost first).
  static Stroke? hitTestTape(List<Stroke> pageStrokes, Offset tapPoint) {
    for (var i = pageStrokes.length - 1; i >= 0; i--) {
      final stroke = pageStrokes[i];
      if (!isTapeStroke(stroke)) continue;
      final pts = stroke.pointVectors;
      if (pts.isEmpty) continue;
      final halfThickness = math.max(stroke.options.size * 0.56, 14.0);
      final first = Offset(pts.first.x, pts.first.y);
      final last = Offset(pts.last.x, pts.last.y);
      if (_distanceToSegment(tapPoint, first, last) <= halfThickness) {
        return stroke;
      }
    }
    return null;
  }

  static double _distanceToSegment(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final lenSq = ab.dx * ab.dx + ab.dy * ab.dy;
    if (lenSq <= 0.001) return (p - a).distance;
    final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / lenSq)
        .clamp(0.0, 1.0);
    final proj = Offset(a.dx + ab.dx * t, a.dy + ab.dy * t);
    return (p - proj).distance;
  }
}
