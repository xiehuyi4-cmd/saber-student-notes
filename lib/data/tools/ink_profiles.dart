import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/handwriting_beautifier.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/memory_tape.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pencil.dart';

class InkPreset {
  const new({
    required this.id,
    required this.name,
    required this.smoothing,
    required this.streamline,
    required this.thinning,
    required this.taper,
    required this.beautifyLevel,
    this.nibProfile = .roundPen,
    this.pressureCurve = .balanced,
  });

  final String id;
  final String name;
  final double smoothing;
  final double streamline;
  final double thinning;
  final double taper;
  final HandwritingBeautifyLevel beautifyLevel;
  final CalligraphyNibProfile nibProfile;
  final StylusPressureCurve pressureCurve;
}

const _presets = <InkPreset>[
  InkPreset(
    id: 'gel',
    name: '子弹中性笔',
    smoothing: 0.48,
    streamline: 0.42,
    thinning: 0.22,
    taper: 0.34,
    beautifyLevel: .crisp,
    nibProfile: .gelBullet,
    pressureCurve: .lightEffortless,
  ),
  InkPreset(
    id: 'chisel',
    name: '35° 扁尖硬笔',
    smoothing: 0.56,
    streamline: 0.46,
    thinning: 0.68,
    taper: 0.58,
    beautifyLevel: .crisp,
    nibProfile: .chisel35,
    pressureCurve: .balanced,
  ),
  InkPreset(
    id: 'fountain',
    name: '秀丽钢笔',
    smoothing: 0.62,
    streamline: 0.60,
    thinning: 0.64,
    taper: 0.55,
    beautifyLevel: .natural,
    nibProfile: .roundPen,
    pressureCurve: .balanced,
  ),
  InkPreset(
    id: 'steady',
    name: '稳重防抖',
    smoothing: 0.65,
    streamline: 0.72,
    thinning: 0.45,
    taper: 0.35,
    beautifyLevel: .crisp,
    nibProfile: .roundPen,
    pressureCurve: .balanced,
  ),
  InkPreset(
    id: 'rapid',
    name: '锐利速记',
    smoothing: 0.30,
    streamline: 0.25,
    thinning: 0.35,
    taper: 0.20,
    beautifyLevel: .natural,
    nibProfile: .gelBullet,
    pressureCurve: .lightEffortless,
  ),
  InkPreset(
    id: 'bold',
    name: '钢笔强笔锋',
    smoothing: 0.60,
    streamline: 0.58,
    thinning: 0.75,
    taper: 0.75,
    beautifyLevel: .natural,
    nibProfile: .chisel35,
    pressureCurve: .firmControl,
  ),
  InkPreset(
    id: 'signature',
    name: '签字笔',
    smoothing: 0.54,
    streamline: 0.38,
    thinning: 0.16,
    taper: 0.14,
    beautifyLevel: .natural,
    nibProfile: .gelBullet,
    pressureCurve: .balanced,
  ),
  InkPreset(
    id: 'original',
    name: '默认原版',
    smoothing: 0.50,
    streamline: 0.50,
    thinning: 0.50,
    taper: 0.0,
    beautifyLevel: .off,
    nibProfile: .roundPen,
    pressureCurve: .balanced,
  ),
];

/// A profile changes future strokes only. The file format and the four
/// user-defined shortcut slots remain independent of the six pen buttons.
abstract final class InkProfiles {
  static const presets = _presets;
  static const tools = [
    (id: 'gel', name: '中性笔'),
    (id: 'fountain', name: '钢笔'),
    (id: 'pencil', name: '自动铅笔'),
    (id: 'rapid', name: '速记笔'),
    (id: 'signature', name: '签字笔'),
    (id: 'highlighter', name: '荧光笔'),
  ];

  static Map<String, dynamic> _read() {
    final raw = stows.inkProfiles.value;
    if (raw.isNotEmpty) {
      try {
        final value = jsonDecode(raw);
        if (value is Map<String, dynamic>) return value;
      } on FormatException {
        // A damaged preference must never prevent opening the editor.
      }
    }
    return {};
  }

  static String active(Pen pen) {
    if (pen is Pencil) return 'pencil';
    if (pen is Highlighter) return 'highlighter';
    final id = _read()[pen.toolId.name];
    if (id is String && presets.any((p) => p.id == id)) return id;
    return pen.toolId == .ballpointPen ? 'gel' : 'fountain';
  }

  static String toolbarId(Pen pen) => switch (active(pen)) {
    'bold' => 'signature',
    'chisel' || 'original' || 'steady' => 'fountain',
    final id => id,
  };

  static void _sync(Pen pen) {
    final color = pen.color.toARGB32();
    switch (pen.toolId) {
      case .fountainPen:
        stows.lastFountainPenColor.value = color;
        stows.lastFountainPenOptions.notifyListeners();
      case .ballpointPen:
        stows.lastBallpointPenColor.value = color;
        stows.lastBallpointPenOptions.notifyListeners();
      case .pencil:
        stows.lastPencilColor.value = color;
        stows.lastPencilOptions.notifyListeners();
      case .highlighter:
        stows.lastHighlighterColor.value = pen.color.withAlpha(Highlighter.alpha).toARGB32();
        stows.lastHighlighterOptions.notifyListeners();
      default:
        return;
    }
  }

  static void remember(Pen pen) {
    _sync(pen);
    // Pencil and marker have their own native stows, including brush size.
    if (pen.toolId != .fountainPen && pen.toolId != .ballpointPen) return;
    final data = _read();
    final id = active(pen);
    data['${pen.toolId.name}/$id'] = {
      'color': pen.color.toARGB32(),
      'size': pen.options.size,
      'smoothing': pen.options.smoothing,
      'streamline': pen.options.streamline,
      'thinning': pen.options.thinning,
      'taper': HandwritingBeautifier.readTaperFactor(pen.options),
      'polish': stows.handwritingBeautifyLevel.value.name,
      'nib': stows.calligraphyNibProfile.value.name,
      'curve': stows.stylusPressureCurve.value.name,
    };
    stows.inkProfiles.value = jsonEncode(data);
  }

  static void setColor(Pen pen, Color color) {
    pen.color = pen is Highlighter
        ? color.withAlpha(MemoryTape.isTapeModeEnabled.value
            ? MemoryTape.tapeAlpha : Highlighter.alpha)
        : color;
    remember(pen);
  }

  /// Explicitly choosing a feel in the dialog restores the factory tuning.
  /// The toolbar additionally recalls personalized adjustments to each pen.
  static void select(Pen pen, String id, {bool recallTuning = false}) {
    if (pen.toolId != .fountainPen && pen.toolId != .ballpointPen) return;
    final preset = presets.where((p) => p.id == id).firstOrNull;
    if (preset == null) return;
    remember(pen);
    final data = _read();
    final stored = data['${pen.toolId.name}/$id'];
    final entry = stored is Map<String, dynamic> ? stored : <String, dynamic>{};
    final size = entry['size'];
    final color = entry['color'];
    if (color is int && color > 0 && color <= 0xffffffff) {
      pen.color = Color(color);
    }
    final options = pen.options;
    options.size = size is num && size.isFinite
        ? size.toDouble().clamp(pen.sizeMin, pen.sizeMax)
        : switch (id) {
            'gel' || 'rapid' => 4.0,
            'signature' => 6.0,
            _ => 5.0,
          };
    double number(String key, double fallback) {
      final value = entry[key];
      if (recallTuning && value is num && value.isFinite && value >= 0 && value <= 1) {
        return value.toDouble();
      }
      return fallback;
    }
    T setting<T extends Enum>(String key, List<T> values, T fallback) {
      if (!recallTuning) return fallback;
      return values.where((v) => v.name == entry[key]).firstOrNull ?? fallback;
    }
    options.smoothing = number('smoothing', preset.smoothing);
    options.streamline = number('streamline', preset.streamline);
    options.thinning = number('thinning', preset.thinning);
    HandwritingBeautifier.applyTaper(options, number('taper', preset.taper));
    stows.handwritingBeautifyLevel.value =
        setting('polish', HandwritingBeautifyLevel.values, preset.beautifyLevel);
    stows.calligraphyNibProfile.value =
        setting('nib', CalligraphyNibProfile.values, preset.nibProfile);
    stows.stylusPressureCurve.value =
        setting('curve', StylusPressureCurve.values, preset.pressureCurve);
    data[pen.toolId.name] = id;
    stows.inkProfiles.value = jsonEncode(data);
    remember(pen);
  }

  static Pen activate(String id) {
    if (id == 'pencil') return Pencil.currentPencil;
    if (id == 'highlighter') return Highlighter.currentHighlighter;
    final pen = Pen.currentPen.toolId == .fountainPen
        ? Pen.currentPen : Pen.fountainPen();
    select(pen, id, recallTuning: true);
    Pen.currentPen = pen;
    return pen;
  }
}

/// Store normalized coordinates so the same dock works in both orientations.
abstract final class InkDock {
  static ({double? x, bool bottom}) get current {
    final parts = stows.inkDock.value.split(',');
    final x = double.tryParse(parts.first);
    return (
      x: x != null && x.isFinite ? x.clamp(-1.0, 1.0) : null,
      bottom: parts.length == 2 && parts.last == 'bottom',
    );
  }

  static void save(double? x, bool bottom) {
    stows.inkDock.value = '${x?.toStringAsFixed(4) ?? ''},${bottom ? 'bottom' : 'top'}';
  }
}
