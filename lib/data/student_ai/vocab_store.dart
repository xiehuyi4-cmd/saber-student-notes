import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:saber/data/file_manager/file_manager.dart';

/// Spaced-review mastery levels for English vocabulary & collocation cards.
enum VocabMastery { unfamiliar, vague, mastered }

extension VocabMasteryX on VocabMastery {
  String get label => switch (this) {
    .unfamiliar => '生疏',
    .vague => '模糊',
    .mastered => '已掌握',
  };

  Color accentColor(ColorScheme cs) => switch (this) {
    .unfamiliar => const Color(0xFFC2410C),
    .vague => const Color(0xFFD97706),
    .mastered => const Color(0xFF15803D),
  };
}

class VocabEntry {
  const new({
    required this.id,
    required this.term,
    this.phonetic = '',
    this.partOfSpeech = '',
    required this.meaning,
    this.collocations = '',
    this.exampleSentence = '',
    this.sourceNotePath,
    this.sourcePageIndex,
    this.mastery = VocabMastery.unfamiliar,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String term;
  final String phonetic;
  final String partOfSpeech;
  final String meaning;
  final String collocations;
  final String exampleSentence;
  final String? sourceNotePath;
  final int? sourcePageIndex;
  final VocabMastery mastery;
  final DateTime createdAt;
  final DateTime updatedAt;

  VocabEntry copyWith({
    String? term,
    String? phonetic,
    String? partOfSpeech,
    String? meaning,
    String? collocations,
    String? exampleSentence,
    String? sourceNotePath,
    int? sourcePageIndex,
    VocabMastery? mastery,
    DateTime? updatedAt,
  }) {
    return VocabEntry(
      id: id,
      term: term ?? this.term,
      phonetic: phonetic ?? this.phonetic,
      partOfSpeech: partOfSpeech ?? this.partOfSpeech,
      meaning: meaning ?? this.meaning,
      collocations: collocations ?? this.collocations,
      exampleSentence: exampleSentence ?? this.exampleSentence,
      sourceNotePath: sourceNotePath ?? this.sourceNotePath,
      sourcePageIndex: sourcePageIndex ?? this.sourcePageIndex,
      mastery: mastery ?? this.mastery,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'term': term,
    'phonetic': phonetic,
    'pos': partOfSpeech,
    'meaning': meaning,
    'collocations': collocations,
    'example': exampleSentence,
    'sourceNotePath': sourceNotePath,
    'sourcePageIndex': sourcePageIndex,
    'mastery': mastery.name,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory fromJson(Map<String, dynamic> json) {
    final masteryName = json['mastery'] as String? ?? 'unfamiliar';
    final mastery = VocabMastery.values.firstWhere(
      (m) => m.name == masteryName,
      orElse: () => VocabMastery.unfamiliar,
    );
    final now = DateTime.now();
    return VocabEntry(
      id: (json['id'] as String?) ?? '${now.microsecondsSinceEpoch}',
      term: (json['term'] as String? ?? '').trim(),
      phonetic: (json['phonetic'] as String? ?? '').trim(),
      partOfSpeech: (json['pos'] as String? ?? '').trim(),
      meaning: (json['meaning'] as String? ?? '').trim(),
      collocations: (json['collocations'] as String? ?? '').trim(),
      exampleSentence: (json['example'] as String? ?? '').trim(),
      sourceNotePath: json['sourceNotePath'] as String?,
      sourcePageIndex: (json['sourcePageIndex'] as num?)?.toInt(),
      mastery: mastery,
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ?? now,
      updatedAt:
          DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? now,
    );
  }
}

/// Offline-first storage for English major vocabulary, collocations, and
/// contextual reading flashcards.
abstract final class VocabStore {
  static const _dirName = FileManager.vocabularyDirectory;
  static const _fileName = 'vocab.json';

  static final revision = ValueNotifier<int>(0);
  static final dueCount = ValueNotifier<int>(0);

  static File _storeFile() {
    final dir = Directory(p.join(FileManager.documentsDirectory, _dirName));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return File(p.join(dir.path, _fileName));
  }

  static Future<List<VocabEntry>> loadAll() async {
    final file = _storeFile();
    if (!file.existsSync()) {
      dueCount.value = 0;
      return const [];
    }
    try {
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) {
        dueCount.value = 0;
        return const [];
      }
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final entries = <VocabEntry>[];
      for (final item in decoded) {
        if (item is Map) {
          final entry = VocabEntry.fromJson(Map<String, dynamic>.from(item));
          if (entry.term.isNotEmpty) entries.add(entry);
        }
      }
      entries.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      dueCount.value = entries.where((e) => e.mastery != .mastered).length;
      return entries;
    } catch (_) {
      return const [];
    }
  }

  static Future<void> _saveAll(List<VocabEntry> entries) async {
    final file = _storeFile();
    final encoded = const JsonEncoder.withIndent(
      '  ',
    ).convert([for (final e in entries) e.toJson()]);
    await file.writeAsString(encoded);
    dueCount.value = entries.where((e) => e.mastery != .mastered).length;
    revision.value++;
  }

  static Future<VocabEntry> upsert(VocabEntry entry) async {
    final all = List<VocabEntry>.from(await loadAll());
    final idx = all.indexWhere((e) => e.id == entry.id);
    if (idx >= 0) {
      all[idx] = entry;
    } else {
      all.insert(0, entry);
    }
    await _saveAll(all);
    return entry;
  }

  static Future<VocabEntry> addQuick({
    required String term,
    required String meaning,
    String phonetic = '',
    String partOfSpeech = '',
    String collocations = '',
    String exampleSentence = '',
    String? sourceNotePath,
    int? sourcePageIndex,
  }) async {
    final now = DateTime.now();
    final normalizedTerm = term.trim();
    final all = List<VocabEntry>.from(await loadAll());
    final existingIdx = all.indexWhere(
      (e) => e.term.toLowerCase() == normalizedTerm.toLowerCase(),
    );
    if (existingIdx >= 0) {
      final prev = all[existingIdx];
      final merged = prev.copyWith(
        phonetic: phonetic.trim().isNotEmpty ? phonetic.trim() : prev.phonetic,
        partOfSpeech: partOfSpeech.trim().isNotEmpty
            ? partOfSpeech.trim()
            : prev.partOfSpeech,
        meaning: meaning.trim().isNotEmpty ? meaning.trim() : prev.meaning,
        collocations: collocations.trim().isNotEmpty
            ? collocations.trim()
            : prev.collocations,
        exampleSentence: exampleSentence.trim().isNotEmpty
            ? exampleSentence.trim()
            : prev.exampleSentence,
        sourceNotePath: sourceNotePath ?? prev.sourceNotePath,
        sourcePageIndex: sourcePageIndex ?? prev.sourcePageIndex,
        updatedAt: now,
      );
      all[existingIdx] = merged;
      await _saveAll(all);
      return merged;
    }

    final created = VocabEntry(
      id: 'v_${now.microsecondsSinceEpoch}',
      term: normalizedTerm,
      phonetic: phonetic.trim(),
      partOfSpeech: partOfSpeech.trim(),
      meaning: meaning.trim(),
      collocations: collocations.trim(),
      exampleSentence: exampleSentence.trim(),
      sourceNotePath: sourceNotePath,
      sourcePageIndex: sourcePageIndex,
      createdAt: now,
      updatedAt: now,
    );
    all.insert(0, created);
    await _saveAll(all);
    return created;
  }

  static Future<void> updateMastery(String id, VocabMastery mastery) async {
    final all = List<VocabEntry>.from(await loadAll());
    final idx = all.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    all[idx] = all[idx].copyWith(mastery: mastery, updatedAt: DateTime.now());
    await _saveAll(all);
  }

  static Future<void> delete(String id) async {
    final all = List<VocabEntry>.from(await loadAll());
    all.removeWhere((e) => e.id == id);
    await _saveAll(all);
  }

  /// Exports [entries] into Anki-compatible tab-separated values (`Front\tBack\tTags`).
  static String exportAnkiTsv(List<VocabEntry> entries) {
    String clean(String s) =>
        s.replaceAll('\t', ' ').replaceAll(RegExp(r'\r?\n+'), ' / ').trim();

    final buf = StringBuffer();
    for (final e in entries) {
      final frontParts = <String>[
        clean(e.term),
        if (e.phonetic.isNotEmpty) clean(e.phonetic),
        if (e.partOfSpeech.isNotEmpty) '(${clean(e.partOfSpeech)})',
      ];
      final backParts = <String>[
        clean(e.meaning),
        if (e.collocations.isNotEmpty) '搭配: ${clean(e.collocations)}',
        if (e.exampleSentence.isNotEmpty) '例句: ${clean(e.exampleSentence)}',
      ];
      final tags = <String>[
        'saber-vocab',
        e.mastery.name,
        if (e.partOfSpeech.isNotEmpty)
          e.partOfSpeech.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), ''),
      ].where((t) => t.isNotEmpty).join(' ');
      buf.writeln('${frontParts.join(' ')}\t${backParts.join(' | ')}\t$tags');
    }
    return buf.toString();
  }

  /// Extracts candidate English vocabulary / collocation items from AI reading
  /// or sentence-breakdown markdown (`- **term** (/phonetic/) (pos): meaning`).
  static List<({String term, String phonetic, String pos, String meaning})>
  parseVocabFromAiMarkdown(String markdown) {
    final results =
        <({String term, String phonetic, String pos, String meaning})>[];
    final seen = <String>{};
    final linePattern = RegExp(
      r'^\s*(?:[-*•]|\d+\.)\s*\*{0,2}([A-Za-z][A-Za-z\s\-’‘'
      "'"
      r']{1,48}?)\*{0,2}\s*(?:\(([^)]*)\)|\[([^\]]*)\]|(/[^/]+/))?\s*(?:[（(]([a-zA-Z./\s]{1,12})[）)])?\s*[:：—\-]\s*(.+)$',
    );

    for (final rawLine in markdown.split('\n')) {
      final m = linePattern.firstMatch(rawLine.trim());
      if (m == null) continue;
      final term = (m.group(1) ?? '').trim();
      final metaA = (m.group(2) ?? m.group(3) ?? m.group(4) ?? '').trim();
      final metaB = (m.group(5) ?? '').trim();
      final meaning = (m.group(6) ?? '')
          .replaceAll('**', '')
          .replaceAll('`', '')
          .trim();
      if (term.isEmpty || meaning.isEmpty) continue;
      final key = term.toLowerCase();
      if (!seen.add(key)) continue;

      var phonetic = '';
      var pos = '';
      for (final token in [metaA, metaB]) {
        if (token.isEmpty) continue;
        if (token.startsWith('/') || token.contains('ˈ') || token.contains('ə')) {
          phonetic = token;
        } else if (RegExp(r'^[a-zA-Z./\s]{1,12}$').hasMatch(token)) {
          pos = token;
        }
      }
      results.add((term: term, phonetic: phonetic, pos: pos, meaning: meaning));
    }
    return results;
  }
}
