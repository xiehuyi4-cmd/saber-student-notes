import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/student_scratchpad_store.dart';

enum ReviewGrade {
  blank('完全不会', '稍后', StudyMastery.needsReview),
  approach('思路错误', '1 天', StudyMastery.practiceAgain),
  arithmetic('计算错误', '3 天', StudyMastery.practiceAgain),
  understood('基本掌握', '7 天', StudyMastery.practiceAgain),
  fluent('熟练掌握', '15～30 天', StudyMastery.mastered);

  const ReviewGrade(this.label, this.interval, this.mastery);
  final String label;
  final String interval;
  final StudyMastery mastery;

  DateTime nextDue(DateTime at, {bool repeated = false}) {
    if (this == blank) {
      final later = at.add(const Duration(minutes: 30));
      final end = DateTime(at.year, at.month, at.day, 23, 59, 59);
      return later.isAfter(end) && at.isBefore(end) ? end : later;
    }
    final days = switch (this) {
      blank => 0,
      approach => 1,
      arithmetic => 3,
      understood => 7,
      fluent => repeated ? 30 : 15,
    };
    return DateTime(at.year, at.month, at.day + days);
  }
}

class ReviewAttempt {
  const new(this.at, this.grade, this.cause, {this.sheet});

  final DateTime at;
  final ReviewGrade grade;
  final String cause;
  final String? sheet;

  Map<String, dynamic> toJson() => {
    'at': at.toIso8601String(),
    'grade': grade.name,
    'cause': cause,
    if (sheet != null) 'sheet': sheet,
  };

  static ReviewAttempt? decode(dynamic raw) {
    if (raw is! Map || raw['at'] is! String) return null;
    final at = DateTime.tryParse(raw['at']);
    if (at == null) return null;
    for (final grade in ReviewGrade.values) {
      if (grade.name == raw['grade']) {
        final sheet = raw['sheet'];
        return ReviewAttempt(at.toLocal(), grade, raw['cause'] is String ? raw['cause'] : '',
          sheet: sheet is String && RegExp(r'^ink-[0-9]+\.json$').hasMatch(sheet)
              ? sheet : null,
        );
      }
    }
    return null;
  }
}

List<Rect> _decodeMasks(dynamic raw) {
  final masks = <Rect>[];
  if (raw is! List) return masks;
  for (final row in raw) {
    if (row is! List || row.length != 4 ||
        !row.every((v) => v is num && v >= 0 && v <= 1)) continue;
    final p = row.cast<num>();
    final box = Rect.fromLTRB(p[0].toDouble(), p[1].toDouble(), p[2].toDouble(), p[3].toDouble());
    if (!box.isEmpty) masks.add(box);
  }
  return masks;
}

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
    this.dueAt,
    this.attempts = const [],
    this.masks = const [],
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
  final DateTime? dueAt;
  final List<ReviewAttempt> attempts;
  final List<Rect> masks;

  bool due(DateTime now) => dueAt == null
      ? mastery != StudyMastery.mastered
      : !now.isBefore(dueAt!);

  String get cause {
    for (final attempt in attempts.reversed) {
      if (attempt.cause.isNotEmpty) return attempt.cause;
    }
    return '';
  }

  StudyReviewItem withAttempt(ReviewAttempt attempt, {List<Rect>? masks}) {
    final repeated = attempts.isNotEmpty && attempts.last.grade == ReviewGrade.fluent;
    return copyWith(
      mastery: attempt.grade.mastery,
      dueAt: attempt.grade.nextDue(attempt.at, repeated: repeated),
      attempts: [...attempts, attempt],
      masks: masks,
    );
  }

  List<StudyReviewItem> related(Iterable<StudyReviewItem> items) {
    final keywords = tags.toSet();
    return items.where((other) {
      if (id == other.id || subject != other.subject) return false;
      return (cause.isNotEmpty && cause == other.cause) ||
          other.tags.any((tag) => tag.isNotEmpty && keywords.contains(tag));
    }).toList();
  }

  StudyReviewItem copyWith({
    StudyMastery? mastery,
    String? userNote,
    List<String>? tags,
    String? subject,
    DateTime? dueAt,
    List<ReviewAttempt>? attempts,
    List<Rect>? masks,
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
    dueAt: dueAt ?? (mastery == null ? this.dueAt : null),
    attempts: attempts ?? this.attempts,
    masks: masks ?? this.masks,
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
    if (dueAt != null) 'due': dueAt!.toIso8601String(),
    if (attempts.isNotEmpty) 'attempts': [for (final a in attempts) a.toJson()],
    if (masks.isNotEmpty)
      'masks': [for (final r in masks) [r.left, r.top, r.right, r.bottom]],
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
    dueAt: DateTime.tryParse('${json['due']}')?.toLocal(),
    attempts: [
      if (json['attempts'] is List)
        for (final raw in json['attempts']) ?ReviewAttempt.decode(raw),
    ],
    masks: _decodeMasks(json['masks']),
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

  /// A scheduled card is counted only when due, even after a fluent attempt.
  static final pendingCount = ValueNotifier<int>(0);
  static List<StudyReviewItem> _latest = const [];

  static void refreshDue() => _syncBadge(_latest);

  /// Order by urgency, then alternate causes within each bucket.
  static List<StudyReviewItem> practiceExam(
    Iterable<StudyReviewItem> items, DateTime now, {int limit = 10},
  ) {
    final result = <StudyReviewItem>[];
    final remaining = {for (final item in items) item.id: item}.values.toList();
    final counts = <String, int>{};
    int rank(StudyReviewItem item) {
      final bucket = item.due(now) ? 0 : item.mastery == StudyMastery.mastered ? 2 : 1;
      return bucket * 10000 + (counts[item.cause] ?? 0) * 5 + item.mastery.index;
    }
    while (remaining.isNotEmpty && result.length < limit) {
      remaining.sort((a, b) {
        final order = rank(a).compareTo(rank(b));
        if (order != 0) return order;
        final time = (a.dueAt ?? a.createdAt).compareTo(b.dueAt ?? b.createdAt);
        return time == 0 ? a.id.compareTo(b.id) : time;
      });
      final next = remaining.removeAt(0);
      counts[next.cause] = (counts[next.cause] ?? 0) + 1;
      result.add(next);
    }
    return result;
  }

  /// Formats a raw internal Saber path (`/数学/高数卷A`) into a clean display label.
  static String cleanDisplayPath(String rawPath) {
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty) return '';
    final parts = trimmed.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return trimmed;
    return parts.join(' / ');
  }

  static void _syncBadge(List<StudyReviewItem> items) {
    _latest = items;
    final now = DateTime.now();
    final pending = items.where((e) => e.due(now)).length;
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

  static Future<void> _writes = Future<void>.value();
  static Future<T> _write<T>(Future<T> Function() action) {
    final task = _writes.then((_) => action());
    _writes = task.then<void>((_) {}, onError: (Object _) {});
    return task;
  }

  static Future<List<StudyReviewItem>> loadAll({bool forWrite = false}) async {
    try {
      final file = await _indexFile();
      if (!file.existsSync()) {
        _syncBadge(const []);
        return const [];
      }
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) throw const FormatException('错题索引格式错误');
      final items = decoded
          .whereType<Map<String, dynamic>>()
          .map(StudyReviewItem.fromJson)
          .where((e) => e.id.isNotEmpty)
          .toList();
      items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      _syncBadge(items);
      return items;
    } catch (_) {
      if (forWrite) rethrow;
      return const [];
    }
  }

  static Future<void> _saveAll(List<StudyReviewItem> items) async {
    final file = await _indexFile();
    final temporary = File('${file.path}.${DateTime.now().microsecondsSinceEpoch}.pending');
    await temporary.writeAsString(jsonEncode(items.map((e) => e.toJson()).toList()), flush: true);
    await temporary.rename(file.path);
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
    await _write(() async {
      final all = (await loadAll(forWrite: true)).toList()..insert(0, item);
      await _saveAll(all);
    });
    return item;
  }

  static Future<void> recordAttempt(
    String id, ReviewGrade grade, {
    String cause = '',
    ScratchpadData? draft,
    List<Rect>? masks,
    DateTime? at,
  }) => _write(() async {
    final all = await loadAll(forWrite: true);
    final idx = all.indexWhere((e) => e.id == id);
    if (idx < 0) throw StateError('找不到这道题');
    final now = (at ?? DateTime.now()).toLocal();
    String? sheet;
    if (draft != null && draft.pages.any((p) => p.isNotEmpty)) {
      final folder = await reviewDirectory();
      sheet = 'ink-${DateTime.now().microsecondsSinceEpoch}.json';
      await File('${folder.path}/$sheet').writeAsString(jsonEncode(draft.toJson()), flush: true);
    }
    all[idx] = all[idx].withAttempt(
      ReviewAttempt(now, grade, cause.trim(), sheet: sheet),
      masks: masks,
    );
    await _saveAll(all);
  });

  static Future<ScratchpadData?> readSheet(ReviewAttempt attempt) async {
    final name = attempt.sheet;
    if (name == null || !RegExp(r'^ink-[0-9]+\.json$').hasMatch(name)) return null;
    final file = File('${(await reviewDirectory()).path}/$name');
    if (!file.existsSync()) return null;
    return ScratchpadData.fromJson(jsonDecode(await file.readAsString()));
  }

  static Future<void> updateMastery(String id, StudyMastery mastery) => _write(() async {
    final all = (await loadAll(forWrite: true)).toList();
    final idx = all.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    all[idx] = all[idx].copyWith(mastery: mastery);
    await _saveAll(all);
  });

  static Future<void> updateUserNote(String id, String userNote) => _write(() async {
    final all = (await loadAll(forWrite: true)).toList();
    final idx = all.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    all[idx] = all[idx].copyWith(userNote: userNote.trim());
    await _saveAll(all);
  });

  static Future<void> deleteItem(String id) => _write(() async {
    final all = (await loadAll(forWrite: true)).toList();
    final idx = all.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    final removed = all.removeAt(idx);
    await _saveAll(all);
    final folder = await reviewDirectory();
    for (final path in [
      ?removed.imagePath,
      for (final a in removed.attempts)
        if (a.sheet != null) '${folder.path}/${a.sheet}',
    ]) {
      try {
        final f = File(path);
        if (f.parent.absolute.path != folder.absolute.path ||
            !RegExp(r'^(?:ink-[0-9]+\.json|[0-9]+\.png)$').hasMatch(f.uri.pathSegments.last)) continue;
        if (f.existsSync()) await f.delete();
      } catch (_) {
        // Ignore cleanup failures.
      }
    }
  });
}
