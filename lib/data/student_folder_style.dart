import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/prefs.dart';

/// Muted, minimalist subject-folder color system and canonical folder path
/// normalizer shared across Home, Browse, Move Dialog, and Left Sidebar.
class StudentFolderStyle {
  const new._();

  /// Six understated, low-glare accent dots for subject classification.
  static const List<({String name, Color color})> palette = [
    (name: '默认蓝', color: Color(0xFF2563EB)),
    (name: '松石绿', color: Color(0xFF0F766E)),
    (name: '暖琥珀', color: Color(0xFFB45309)),
    (name: '陶土红', color: Color(0xFFC2410C)),
    (name: '暮光靛', color: Color(0xFF4F46E5)),
    (name: '暖石墨', color: Color(0xFF52525B)),
  ];

  /// Normalizes any folder path into canonical form:
  /// - Root (`null`, `''`, `'/'`, `'///'`) -> `''`
  /// - Subfolder (`'Math/'`, `'/Math//Algebra/'`) -> `'/Math'` or `'/Math/Algebra'`
  static String normalizeFolderPath(String? raw) {
    if (raw == null) return '';
    final segments = raw
        .replaceAll('\\', '/')
        .split('/')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (segments.isEmpty) return '';
    return '/${segments.join('/')}';
  }

  /// Returns folder path with trailing slash for `FileManager` directory APIs:
  /// - Root -> `'/'`
  /// - Subfolder -> `'/Math/'`
  static String toDirectoryApiPath(String? raw) {
    final norm = normalizeFolderPath(raw);
    return norm.isEmpty ? '/' : '$norm/';
  }

  /// Extracts the canonical parent folder path of a note [filePath].
  /// e.g. `'/电子电工/习题1'` -> `'/电子电工'`; `'/习题1'` -> `''`.
  static String parentFolderOf(String filePath) {
    final norm = normalizeFolderPath(filePath);
    final idx = norm.lastIndexOf('/');
    if (idx <= 0) return '';
    return norm.substring(0, idx);
  }

  /// Returns a human-readable folder display path (e.g. `'全部笔记'` or `'电子电工 / 第一章'`).
  static String formatBreadcrumbLabel(String? raw) {
    final norm = normalizeFolderPath(raw);
    if (norm.isEmpty) return '全部笔记';
    return norm.substring(1).split('/').join(' / ');
  }

  static Map<String, int> _readColorMap() {
    try {
      final decoded = jsonDecode(stows.folderColorsJson.value);
      if (decoded is! Map) return const {};
      final out = <String, int>{};
      for (final entry in decoded.entries) {
        final key = normalizeFolderPath(entry.key.toString());
        final val = entry.value;
        if (key.isNotEmpty && val is int) {
          out[key] = val;
        }
      }
      return out;
    } catch (_) {
      return const {};
    }
  }

  static Color? colorFor(String folderPath) {
    final key = normalizeFolderPath(folderPath);
    if (key.isEmpty) return null;
    final argb = _readColorMap()[key];
    return argb != null ? Color(argb) : null;
  }

  /// Returns the saved subject color or a soft deterministic fallback dot color.
  static Color dotColorFor(String folderPath, Color defaultPrimary) {
    return colorFor(folderPath) ?? defaultPrimary;
  }

  static void setColor(String folderPath, Color? color) {
    final key = normalizeFolderPath(folderPath);
    if (key.isEmpty) return;
    final map = Map<String, int>.from(_readColorMap());
    if (color == null) {
      map.remove(key);
    } else {
      map[key] = color.toARGB32();
    }
    stows.folderColorsJson.value = jsonEncode(map);
  }

  static void renameFolderKey(String oldPath, String newPath) {
    final oldNorm = normalizeFolderPath(oldPath);
    final newNorm = normalizeFolderPath(newPath);
    if (oldNorm.isEmpty || newNorm.isEmpty || oldNorm == newNorm) return;
    final map = Map<String, int>.from(_readColorMap());
    final updated = <String, int>{};
    var changed = false;
    for (final entry in map.entries) {
      if (entry.key == oldNorm) {
        updated[newNorm] = entry.value;
        changed = true;
      } else if (entry.key.startsWith('$oldNorm/')) {
        updated['$newNorm${entry.key.substring(oldNorm.length)}'] = entry.value;
        changed = true;
      } else {
        updated[entry.key] = entry.value;
      }
    }
    if (changed) {
      stows.folderColorsJson.value = jsonEncode(updated);
    }
  }
}
