import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Mastery state for mistake review flashcards.
enum StudyMastery(final String label) {
  needsReview('待重做'),
  practiceAgain('再练一次'),
  mastered('已掌握');

  static StudyMastery fromName(String? raw) => StudyMastery.values.firstWhere(
    (e) => e.name == raw || e.label == raw,
    orElse: () => StudyMastery.needsReview,
  );
}

class StudyReviewItem {
  const new({
    required this.id,
    required this.createdAt,
    required this.category,
    required this.subject,
    required this.tags,
    required this.mastery,
    required this.notePath,
    this.sourceReference,
    this.sourceRegion,
    this.userNote = '',
    this.aiResult = '',
    this.imagePath,
  });

  final String id;
  final DateTime createdAt;
  final String category;
  final String subject;
  final List<String> tags;
  final StudyMastery mastery;
  final String notePath;
  final String? sourceReference;
  final String? sourceRegion;
  final String userNote;
  final String aiResult;
  final String? imagePath;

  StudyReviewItem copyWith({
    StudyMastery? mastery,
    String? userNote,
    List<String>? tags,
    String? subject,
  }) => StudyReviewItem(
    id: id,
    createdAt: createdAt,
    category: category,
    subject: subject ?? this.subject,
    tags: tags ?? this.tags,
    mastery: mastery ?? this.mastery,
    notePath: notePath,
    sourceReference: sourceReference,
    sourceRegion: sourceRegion,
    userNote: userNote ?? this.userNote,
    aiResult: aiResult,
    imagePath: imagePath,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'createdAt': createdAt.toIso8601String(),
    'category': category,
    'subject': subject,
    'tags': tags,
    'mastery': mastery.name,
    'notePath': notePath,
    'sourceReference': sourceReference,
    if (sourceRegion != null) 'sourceRegion': sourceRegion,
    'userNote': userNote,
    'aiResult': aiResult,
    'imagePath': imagePath,
  };

  factory fromJson(Map<String, dynamic> json) => StudyReviewItem(
    id: (json['id'] as String?) ?? '',
    createdAt: DateTime.tryParse((json['createdAt'] as String?) ?? '') ?? DateTime.now(),
    category: (json['category'] as String?) ?? '错题本',
    subject: (json['subject'] as String?) ?? '',
    tags: (json['tags'] as List<dynamic>? ?? const []).whereType<String>().toList(),
    mastery: StudyMastery.fromName(json['mastery'] as String?),
    notePath: (json['notePath'] as String?) ?? '',
    sourceReference: json['sourceReference'] as String?,
    sourceRegion: json['sourceRegion'] as String?,
    userNote: (json['userNote'] as String?) ?? '',
    aiResult: (json['aiResult'] as String?) ?? '',
    imagePath: json['imagePath'] as String?,
  );
}

/// Lightweight local store for spoiler-free mistake review cards and mastery state.
class StudyReviewStore {
  /// Only internal, unambiguous single-page references are navigable.
  /// Old basename-only cards may refer to several courses with identical titles.
  static ({String path, int index})? sourcePage(String? reference) {
    if (reference == null || !reference.startsWith('/')) return null;
    final match = RegExp(r'^(/.+) · 第 ([1-9][0-9]{0,7}) 页$').firstMatch(reference);
    if (match == null) return null;
    final path = match[1]!;
    if (path.contains('\\') || path.contains('\x00') ||
        path.substring(1).split('/').any((part) => part.isEmpty || part == '.' || part == '..')) {
      return null;
    }
    return (path: path, index: int.parse(match[2]!) - 1);
  }

  /// Increments whenever review items are added, modified, or deleted.
  static final revision = ValueNotifier<int>(0);

  /// Live count of unmastered mistakes (`needsReview` + `practiceAgain`) for badges.
  static final pendingCount = ValueNotifier<int>(0);

  /// Formats a raw internal Saber path (`/数学/高数卷A`) into a clean display label.
  static String cleanDisplayPath(String rawPath) {
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty) return '';
    final parts = trimmed.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return trimmed;
    return parts.join(' / ');
  }

  static void _syncBadge(List<StudyReviewItem> items) {
    final pending = items.where((e) => e.mastery != StudyMastery.mastered).length;
    if (pendingCount.value != pending) {
      pendingCount.value = pending;
    }
  }

  static Future<Directory> reviewDirectory() async {
    Directory root;
    try {
      root = await getApplicationSupportDirectory();
    } catch (_) {
      root = await getApplicationDocumentsDirectory();
    }
    final dir = Directory('${root.path}/student_review');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  static Future<File> _indexFile() async {
    final dir = await reviewDirectory();
    return File('${dir.path}/index.json');
  }

  static Future<List<StudyReviewItem>> loadAll() async {
    try {
      final file = await _indexFile();
      if (!file.existsSync()) return const [];
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return const [];
      final items = decoded
          .whereType<Map<String, dynamic>>()
          .map(StudyReviewItem.fromJson)
          .where((e) => e.id.isNotEmpty)
          .toList();
      items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      _syncBadge(items);
      return items;
    } catch (_) {
      return const [];
    }
  }

  static Future<void> _saveAll(List<StudyReviewItem> items) async {
    final file = await _indexFile();
    await file.writeAsString(jsonEncode(items.map((e) => e.toJson()).toList()));
    _syncBadge(items);
    revision.value++;
  }

  static Future<StudyReviewItem> add({
    required String category,
    required String subject,
    required List<String> tags,
    required StudyMastery mastery,
    required String notePath,
    String? sourceReference,
    String? sourceRegion,
    String userNote = '',
    String aiResult = '',
    Uint8List? imageBytes,
  }) async {
    final now = DateTime.now();
    final id = '${now.microsecondsSinceEpoch}';
    String? imagePath;
    if (imageBytes != null && imageBytes.isNotEmpty) {
      final dir = await reviewDirectory();
      final imgFile = File('${dir.path}/$id.png');
      await imgFile.writeAsBytes(imageBytes, flush: true);
      imagePath = imgFile.path;
    }
    final item = StudyReviewItem(
      id: id,
      createdAt: now,
      category: category,
      subject: subject,
      tags: tags,
      mastery: mastery,
      notePath: notePath,
      sourceReference: sourceReference,
      sourceRegion: sourceRegion,
      userNote: userNote.trim(),
      aiResult: aiResult.trim(),
      imagePath: imagePath,
    );
    final all = (await loadAll()).toList()..insert(0, item);
    await _saveAll(all);
    return item;
  }

  static Future<void> updateMastery(String id, StudyMastery mastery) async {
    final all = (await loadAll()).toList();
    final idx = all.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    all[idx] = all[idx].copyWith(mastery: mastery);
    await _saveAll(all);
  }

  static Future<void> updateUserNote(String id, String userNote) async {
    final all = (await loadAll()).toList();
    final idx = all.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    all[idx] = all[idx].copyWith(userNote: userNote.trim());
    await _saveAll(all);
  }

  static Future<void> deleteItem(String id) async {
    final all = (await loadAll()).toList();
    final idx = all.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    final removed = all.removeAt(idx);
    await _saveAll(all);
    if (removed.imagePath != null) {
      try {
        final f = File(removed.imagePath!);
        if (f.existsSync()) await f.delete();
      } catch (_) {
        // Ignore cleanup failures.
      }
    }
  }
}
