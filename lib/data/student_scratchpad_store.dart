import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

enum ScratchpadDockMode { side, bottom, floating }

enum ScratchpadPaperPattern { grid, lined, blank }

/// Viewport transform mapping between screen coordinates and infinite world
/// coordinates for the scratchpad (`screen = world * scale + pan`).
class ScratchpadViewport {
  static const minScale = 0.5;
  static const maxScale = 4.0;

  new({this.scale = 1.0, this.pan = Offset.zero});

  double scale;
  Offset pan;

  Offset screenToWorld(Offset screen) => (screen - pan) / scale;
  Offset worldToScreen(Offset world) => world * scale + pan;

  /// Zooms to [targetScale] while keeping the world point under [focalScreen]
  /// anchored at the exact same screen coordinate.
  void zoomAt(Offset focalScreen, double targetScale) {
    final nextScale = targetScale.clamp(minScale, maxScale);
    if (nextScale == scale) return;
    final worldFocal = screenToWorld(focalScreen);
    scale = nextScale;
    pan = focalScreen - worldFocal * nextScale;
  }

  void translateBy(Offset screenDelta) {
    pan += screenDelta;
  }

  void reset() {
    scale = 1.0;
    pan = Offset.zero;
  }
}

class ScratchpadStroke {
  new({
    required this.colorValue,
    required this.strokeWidth,
    required List<Offset> points,
  }) : points = List<Offset>.from(points);

  final int colorValue;
  final double strokeWidth;
  final List<Offset> points;

  Color get color => Color(colorValue);

  Map<String, dynamic> toJson() => {
    'c': colorValue,
    'w': strokeWidth,
    'p': [
      for (final pt in points) [pt.dx, pt.dy],
    ],
  };

  factory fromJson(Map<String, dynamic> json) {
    final rawPoints = json['p'] as List<dynamic>? ?? const [];
    final pts = <Offset>[];
    for (final entry in rawPoints) {
      if (entry is List && entry.length >= 2) {
        final dx = (entry[0] as num?)?.toDouble();
        final dy = (entry[1] as num?)?.toDouble();
        if (dx != null && dy != null && dx.isFinite && dy.isFinite) {
          pts.add(Offset(dx, dy));
        }
      }
    }
    return ScratchpadStroke(
      colorValue: (json['c'] as int?) ?? 0xFF1E1E1E,
      strokeWidth: ((json['w'] as num?) ?? 3.0).toDouble(),
      points: pts,
    );
  }
}

class ScratchpadData {
  new({
    required this.pages,
    this.currentPage = 0,
    this.pattern = ScratchpadPaperPattern.grid,
  });

  final List<List<ScratchpadStroke>> pages;
  int currentPage;
  ScratchpadPaperPattern pattern;

  Map<String, dynamic> toJson() => {
    'currentPage': currentPage,
    'pattern': pattern.name,
    'pages': [
      for (final page in pages) [for (final s in page) s.toJson()],
    ],
  };

  factory fromJson(Map<String, dynamic> json) {
    final rawPages = json['pages'] as List<dynamic>? ?? const [];
    final parsedPages = <List<ScratchpadStroke>>[];
    for (final rawPage in rawPages) {
      if (rawPage is List) {
        final strokes = <ScratchpadStroke>[];
        for (final item in rawPage) {
          if (item is Map<String, dynamic>) {
            strokes.add(ScratchpadStroke.fromJson(item));
          }
        }
        parsedPages.add(strokes);
      }
    }
    if (parsedPages.isEmpty) parsedPages.add(<ScratchpadStroke>[]);
    final rawCurrent = (json['currentPage'] as int?) ?? 0;
    final clampedPage = rawCurrent.clamp(0, parsedPages.length - 1);
    final patternName = json['pattern'] as String?;
    final pattern = ScratchpadPaperPattern.values.firstWhere(
      (e) => e.name == patternName,
      orElse: () => ScratchpadPaperPattern.grid,
    );
    return ScratchpadData(
      pages: parsedPages,
      currentPage: clampedPage,
      pattern: pattern,
    );
  }
}

/// Persists global scratchpad draft pages locally so students can open, hide,
/// or switch notes without losing ongoing calculations.
abstract class StudentScratchpadStore {
  static Future<File> _file() async {
    Directory root;
    try {
      root = await getApplicationSupportDirectory();
    } catch (_) {
      root = Directory.systemTemp;
    }
    final dir = Directory(p.join(root.path, 'student_scratchpad'));
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, 'scratchpad.json'));
  }

  static Future<ScratchpadData> load() async {
    try {
      final f = await _file();
      if (!f.existsSync()) {
        return ScratchpadData(pages: [<ScratchpadStroke>[]]);
      }
      final raw = await f.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return ScratchpadData.fromJson(decoded);
      }
    } catch (_) {
      // Fall back to fresh blank draft if corrupted.
    }
    return ScratchpadData(pages: [<ScratchpadStroke>[]]);
  }

  static Future<void> save(ScratchpadData data) async {
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode(data.toJson()), flush: true);
    } catch (_) {
      // Best-effort draft persistence.
    }
  }
}
