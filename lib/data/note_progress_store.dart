import 'dart:convert';

import 'package:saber/data/prefs.dart';
import 'package:saber/data/student_folder_style.dart';

/// Immutable snapshot of a note's last-viewed page and total page count.
class NoteProgressEntry {
  const new({
    required this.lastPageIndex,
    required this.totalPages,
  });

  /// Zero-based index of the last viewed page.
  final int lastPageIndex;

  /// Total non-placeholder pages in the note (`>= 1`).
  final int totalPages;

  int get displayPage => (lastPageIndex + 1).clamp(1, totalPages);

  double get fraction =>
      totalPages <= 0 ? 0.0 : (displayPage / totalPages).clamp(0.0, 1.0);

  int get percent => (fraction * 100).round().clamp(0, 100);

  Map<String, int> toJson() => {
    'p': lastPageIndex,
    't': totalPages,
  };

  static NoteProgressEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final p = raw['p'];
    final t = raw['t'];
    if (p is! int || t is! int || t <= 0) return null;
    return NoteProgressEntry(
      lastPageIndex: p.clamp(0, t - 1),
      totalPages: t,
    );
  }
}

/// Bounded persistent cache for note reading/writing progress and recent tabs.
///
/// Updated passively whenever a note is opened, paged, or saved in `Editor`,
/// avoiding expensive BSON deserialization on the Home screen.
abstract final class NoteProgressStore {
  static const _maxEntries = 120;
  static const maxOpenTabs = 5;

  static String _canonicalKey(String filePath) =>
      StudentFolderStyle.normalizeFolderPath(filePath);

  static Map<String, NoteProgressEntry> readAll() {
    try {
      final decoded = jsonDecode(stows.noteProgressJson.value);
      if (decoded is! Map) return const {};
      final out = <String, NoteProgressEntry>{};
      for (final entry in decoded.entries) {
        final key = _canonicalKey(entry.key.toString());
        final parsed = NoteProgressEntry.fromJson(entry.value);
        if (key.isNotEmpty && parsed != null) {
          out[key] = parsed;
        }
      }
      return out;
    } catch (_) {
      return const {};
    }
  }

  static NoteProgressEntry? of(String filePath) {
    final key = _canonicalKey(filePath);
    if (key.isEmpty) return null;
    return readAll()[key];
  }

  static void record({
    required String filePath,
    required int pageIndex,
    required int totalPages,
  }) {
    final key = _canonicalKey(filePath);
    if (key.isEmpty || totalPages <= 0) return;

    final clampedTotal = totalPages < 1 ? 1 : totalPages;
    final clampedPage = pageIndex.clamp(0, clampedTotal - 1);
    final current = Map<String, NoteProgressEntry>.from(readAll());
    final existing = current[key];
    if (existing != null &&
        existing.lastPageIndex == clampedPage &&
        existing.totalPages == clampedTotal) {
      return;
    }

    current.remove(key);
    current[key] = NoteProgressEntry(
      lastPageIndex: clampedPage,
      totalPages: clampedTotal,
    );
    while (current.length > _maxEntries) {
      current.remove(current.keys.first);
    }

    stows.noteProgressJson.value = jsonEncode({
      for (final e in current.entries) e.key: e.value.toJson(),
    });
  }

  static void rename(String oldPath, String newPath) {
    final oldKey = _canonicalKey(oldPath);
    final newKey = _canonicalKey(newPath);
    if (oldKey.isEmpty || newKey.isEmpty || oldKey == newKey) return;

    final current = Map<String, NoteProgressEntry>.from(readAll());
    final moved = current.remove(oldKey);
    if (moved != null) {
      current[newKey] = moved;
      stows.noteProgressJson.value = jsonEncode({
        for (final e in current.entries) e.key: e.value.toJson(),
      });
    }

    _updateReferences(oldKey, newKey);
  }

  static void _updateReferences(String key, String? replacement) {
    if (stows.deskSessions.value.isNotEmpty) {
      try {
        final desk = jsonDecode(stows.deskSessions.value) as Map<String, dynamic>;
        final prior = desk.remove(key);
        if (prior != null) {
          if (replacement != null) desk[replacement] = prior;
          stows.deskSessions.value = jsonEncode(desk);
        }
      } on Object {
        // Invalid layout preferences must not block file operations.
      }
    }
    List<String> remap(List<String> paths) => {
      for (final path in paths)
        if (_canonicalKey(path) != key)
          path
        else
          ?replacement,
    }.toList();

    final tabs = stows.openDocumentTabs;
    if (tabs.value.any((path) => _canonicalKey(path) == key)) {
      tabs.value = remap(tabs.value);
    }
    final pins = stows.pinnedNotes;
    if (pins.value.any((path) => _canonicalKey(path) == key)) {
      pins.value = remap(pins.value);
    }
    final bookmarks = stows.noteBookmarks;
    bool matches(String entry) {
      final separator = entry.lastIndexOf('|');
      return separator > 0 && _canonicalKey(entry.substring(0, separator)) == key;
    }

    if (bookmarks.value.any(matches)) {
      bookmarks.value = {
        for (final entry in bookmarks.value)
          if (!matches(entry))
            entry
          else if (replacement != null)
            '$replacement${entry.substring(entry.lastIndexOf('|'))}',
      }.toList();
    }
  }

  static void remove(String filePath) {
    final key = _canonicalKey(filePath);
    if (key.isEmpty) return;

    final current = Map<String, NoteProgressEntry>.from(readAll());
    if (current.remove(key) != null) {
      stows.noteProgressJson.value = jsonEncode({
        for (final e in current.entries) e.key: e.value.toJson(),
      });
    }
    _updateReferences(key, null);
  }

  /// Registers [filePath] in the Editor's recent document tabs bar.
  static void registerOpenTab(String filePath) {
    final key = _canonicalKey(filePath);
    if (key.isEmpty) return;
    final current = [
      for (final t in stows.openDocumentTabs.value)
        if (_canonicalKey(t).isNotEmpty) _canonicalKey(t),
    ];
    if (current.contains(key)) return;
    current.add(key);
    while (current.length > maxOpenTabs) {
      current.removeAt(0);
    }
    stows.openDocumentTabs.value = current;
  }

  static void closeTab(String filePath) {
    final key = _canonicalKey(filePath);
    if (key.isEmpty) return;
    final next = [
      for (final t in stows.openDocumentTabs.value)
        if (_canonicalKey(t) != key) _canonicalKey(t),
    ];
    if (next.length != stows.openDocumentTabs.value.length) {
      stows.openDocumentTabs.value = next;
    }
  }
}
