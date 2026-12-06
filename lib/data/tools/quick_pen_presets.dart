import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/_tool.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pencil.dart';

enum QuickPenKind { fountain, ballpoint, highlighter }

/// A customizable 1-tap pen preset (tool type + color + size).
class QuickPenPreset {
  const new({
    required this.label,
    required this.kind,
    required this.colorValue,
    required this.size,
  });

  final String label;
  final QuickPenKind kind;
  final int colorValue;
  final double size;

  Color get color => Color(colorValue);

  Map<String, dynamic> toJson() => {
    'label': label,
    'kind': kind.name,
    'colorValue': colorValue,
    'size': size,
  };

  factory fromJson(Map<String, dynamic> json) => QuickPenPreset(
    label: (json['label'] as String?) ?? '笔刷',
    kind: QuickPenKind.values.firstWhere(
      (k) => k.name == json['kind'],
      orElse: () => QuickPenKind.fountain,
    ),
    colorValue: (json['colorValue'] as int?) ?? Colors.black.toARGB32(),
    size: ((json['size'] as num?) ?? 5).toDouble(),
  );

  /// Whether [tool] currently matches this preset's kind, color, and size.
  bool matches(Tool tool) {
    if (kind == QuickPenKind.highlighter) {
      return tool is Highlighter &&
          tool.color.toARGB32() == colorValue &&
          (tool.options.size - size).abs() < 0.5;
    }
    if (tool is! Pen || tool is Highlighter || tool is Pencil) return false;
    final expectedIcon = kind == QuickPenKind.ballpoint
        ? Pen.ballpointPenIcon
        : Pen.fountainPenIcon;
    return tool.icon == expectedIcon &&
        tool.color.toARGB32() == colorValue &&
        (tool.options.size - size).abs() < 0.5;
  }

  /// Applies this preset and returns the activated [Tool].
  Tool activate() {
    switch (kind) {
      case QuickPenKind.highlighter:
        final hl = Highlighter.currentHighlighter;
        hl.color = Color(colorValue).withAlpha(Highlighter.alpha);
        hl.options.size = size.clamp(hl.sizeMin, hl.sizeMax);
        stows.lastHighlighterColor.value = hl.color.toARGB32();
        stows.lastHighlighterOptions.notifyListeners();
        return hl;
      case QuickPenKind.ballpoint:
        final pen = Pen.ballpointPen();
        pen.color = Color(colorValue);
        pen.options.size = size.clamp(pen.sizeMin, pen.sizeMax);
        stows.lastBallpointPenColor.value = pen.color.toARGB32();
        stows.lastBallpointPenOptions.notifyListeners();
        Pen.currentPen = pen;
        return pen;
      case QuickPenKind.fountain:
        final pen = Pen.fountainPen();
        pen.color = Color(colorValue);
        pen.options.size = size.clamp(pen.sizeMin, pen.sizeMax);
        stows.lastFountainPenColor.value = pen.color.toARGB32();
        stows.lastFountainPenOptions.notifyListeners();
        Pen.currentPen = pen;
        return pen;
    }
  }

  static QuickPenPreset? fromTool(Tool tool, {required String fallbackLabel}) {
    if (tool is Highlighter) {
      return QuickPenPreset(
        label: '荧光',
        kind: QuickPenKind.highlighter,
        colorValue: tool.color.withAlpha(Highlighter.alpha).toARGB32(),
        size: tool.options.size,
      );
    }
    if (tool is Pen && tool is! Pencil) {
      final kind = tool.icon == Pen.ballpointPenIcon
          ? QuickPenKind.ballpoint
          : QuickPenKind.fountain;
      return QuickPenPreset(
        label: fallbackLabel,
        kind: kind,
        colorValue: tool.color.toARGB32(),
        size: tool.options.size,
      );
    }
    return null;
  }
}

class QuickPenPresetStore {
  static final defaults = <QuickPenPreset>[
    QuickPenPreset(
      label: '黑笔',
      kind: QuickPenKind.fountain,
      colorValue: Colors.black.toARGB32(),
      size: 5,
    ),
    QuickPenPreset(
      label: '红批',
      kind: QuickPenKind.ballpoint,
      colorValue: const Color(0xFFD32F2F).toARGB32(),
      size: 4,
    ),
    QuickPenPreset(
      label: '蓝笔',
      kind: QuickPenKind.fountain,
      colorValue: const Color(0xFF1565C0).toARGB32(),
      size: 5,
    ),
    QuickPenPreset(
      label: '荧光',
      kind: QuickPenKind.highlighter,
      colorValue: Colors.yellow.withAlpha(Highlighter.alpha).toARGB32(),
      size: 50,
    ),
  ];

  static List<QuickPenPreset> load() {
    final raw = stows.quickPenPresets.value;
    if (raw.length != defaults.length) return List<QuickPenPreset>.from(defaults);
    try {
      return [
        for (final item in raw)
          QuickPenPreset.fromJson(jsonDecode(item) as Map<String, dynamic>),
      ];
    } catch (_) {
      return List<QuickPenPreset>.from(defaults);
    }
  }

  static void saveSlot(int index, QuickPenPreset preset) {
    final list = load();
    if (index < 0 || index >= list.length) return;
    list[index] = preset;
    stows.quickPenPresets.value = [
      for (final item in list) jsonEncode(item.toJson()),
    ];
  }
}
