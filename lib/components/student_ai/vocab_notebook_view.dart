import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/tactile_press.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/student_ai/vocab_store.dart';

/// English-major vocabulary & collocation flashcard workspace embedded in
/// StudyHub. Supports offline CRUD, spoiler-masked flashcard self-testing,
/// mastery filters, and 1-tap Anki TSV export.
class VocabNotebookView extends StatefulWidget {
  const new({super.key});

  @override
  State<VocabNotebookView> createState() => _VocabNotebookViewState();
}

class _VocabNotebookViewState extends State<VocabNotebookView> {
  final _searchController = TextEditingController();
  final _revealedIds = <String>{};

  List<VocabEntry> _entries = const [];
  var _loading = true;
  var _flashcardMode = false;
  VocabMastery? _masteryFilter;

  @override
  void initState() {
    super.initState();
    VocabStore.revision.addListener(_onStoreChanged);
    unawaited(_load());
  }

  @override
  void dispose() {
    VocabStore.revision.removeListener(_onStoreChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onStoreChanged() {
    if (mounted) unawaited(_load(silent: true));
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    final loaded = await VocabStore.loadAll();
    if (!mounted) return;
    setState(() {
      _entries = loaded;
      _loading = false;
    });
  }

  List<VocabEntry> get _filtered {
    final q = _searchController.text.trim().toLowerCase();
    return _entries.where((e) {
      if (_masteryFilter != null && e.mastery != _masteryFilter) return false;
      if (q.isEmpty) return true;
      final blob = [
        e.term,
        e.phonetic,
        e.partOfSpeech,
        e.meaning,
        e.collocations,
        e.exampleSentence,
        e.sourceNotePath ?? '',
      ].join(' ').toLowerCase();
      return blob.contains(q);
    }).toList();
  }

  Future<void> _openEditor([VocabEntry? existing]) async {
    final saved = await showDialog<VocabEntry>(
      context: context,
      builder: (_) => VocabEditorDialog(existing: existing),
    );
    if (saved == null) return;
    await VocabStore.upsert(saved);
  }

  Future<void> _exportAnki() async {
    final list = _filtered;
    if (list.isEmpty) return;
    final tsv = VocabStore.exportAnkiTsv(list);
    try {
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
      await FileManager.exportFile(
        'Saber-English-Vocab-$stamp.tsv',
        Uint8List.fromList(utf8.encode(tsv)),
        context: context,
      );
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: tsv));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已复制 Anki 词表（TSV）到剪贴板')),
      );
    }
  }

  Future<void> _confirmDelete(VocabEntry entry) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除生词卡片'),
        content: Text('确定删除「${entry.term}」吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await VocabStore.delete(entry.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;
    final filtered = _filtered;
    final unfamiliarCount = _entries
        .where((e) => e.mastery == .unfamiliar)
        .length;
    final vagueCount = _entries.where((e) => e.mastery == .vague).length;
    final masteredCount = _entries.where((e) => e.mastery == .mastered).length;

    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Padding(
          padding: const .fromLTRB(24, 12, 24, 10),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: .center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: SizedBox(
                  height: 40,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colorScheme.surface,
                      borderRadius: const .all(.circular(kSaberCardRadius)),
                      border: Border.all(
                        color: colorScheme.outlineVariant.withValues(
                          alpha: 0.75,
                        ),
                        width: 0.75,
                      ),
                      boxShadow: isDark ? null : kSaberSoftShadow,
                    ),
                    child: Center(
                      child: TextField(
                        controller: _searchController,
                        textAlignVertical: .center,
                        maxLines: 1,
                        onChanged: (_) => setState(() {}),
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.2,
                          color: colorScheme.onSurface,
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          contentPadding: const .symmetric(
                            horizontal: 10,
                            vertical: 0,
                          ),
                          prefixIcon: Icon(
                            Icons.search_outlined,
                            size: 18,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          prefixIconConstraints: const BoxConstraints(
                            minWidth: 38,
                            minHeight: 40,
                          ),
                          hintText: '搜索生词、语块、搭配或例句…',
                          border: .none,
                          enabledBorder: .none,
                          focusedBorder: .none,
                          filled: false,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              FilledButton.icon(
                key: const ValueKey('vocab_add_button'),
                onPressed: _openEditor,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('记生词 / 语块'),
              ),
              FilterChip(
                key: const ValueKey('vocab_flashcard_toggle'),
                avatar: Icon(
                  _flashcardMode
                      ? Icons.visibility_off_outlined
                      : Icons.style_outlined,
                  size: 16,
                ),
                label: Text(_flashcardMode ? '背词遮罩中' : '翻牌背词'),
                selected: _flashcardMode,
                onSelected: (v) => setState(() {
                  _flashcardMode = v;
                  _revealedIds.clear();
                }),
              ),
              if (filtered.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: _exportAnki,
                  icon: const Icon(Icons.file_download_outlined, size: 17),
                  label: const Text('导出 Anki'),
                ),
            ],
          ),
        ),
        Padding(
          padding: const .fromLTRB(24, 0, 24, 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: Text('全部 (${_entries.length})'),
                selected: _masteryFilter == null,
                onSelected: (_) => setState(() => _masteryFilter = null),
              ),
              ChoiceChip(
                label: Text('生疏 ($unfamiliarCount)'),
                selected: _masteryFilter == .unfamiliar,
                onSelected: (_) =>
                    setState(() => _masteryFilter = .unfamiliar),
              ),
              ChoiceChip(
                label: Text('模糊 ($vagueCount)'),
                selected: _masteryFilter == .vague,
                onSelected: (_) => setState(() => _masteryFilter = .vague),
              ),
              ChoiceChip(
                label: Text('已掌握 ($masteredCount)'),
                selected: _masteryFilter == .mastered,
                onSelected: (_) => setState(() => _masteryFilter = .mastered),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : filtered.isEmpty
              ? _VocabEmptyState(
                  hasSearch:
                      _searchController.text.trim().isNotEmpty ||
                      _masteryFilter != null,
                  onAdd: _openEditor,
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final cols = (constraints.maxWidth / 340).floor().clamp(
                      1,
                      3,
                    );
                    return GridView.builder(
                      padding: const .fromLTRB(24, 4, 24, 32),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        crossAxisSpacing: 14,
                        mainAxisSpacing: 14,
                        mainAxisExtent: 212,
                      ),
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final entry = filtered[index];
                        final hidden =
                            _flashcardMode && !_revealedIds.contains(entry.id);
                        return _VocabIndexCard(
                          entry: entry,
                          masked: hidden,
                          onRevealToggle: () => setState(() {
                            if (!_revealedIds.add(entry.id)) {
                              _revealedIds.remove(entry.id);
                            }
                          }),
                          onMasteryChanged: (next) =>
                              VocabStore.updateMastery(entry.id, next),
                          onEdit: () => _openEditor(entry),
                          onDelete: () => _confirmDelete(entry),
                          onOpenSource: entry.sourceNotePath == null
                              ? null
                              : () => GoRouter.maybeOf(context)?.push(
                                  RoutePaths.editFilePath(
                                    entry.sourceNotePath!,
                                  ),
                                ),
                        );
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _VocabIndexCard extends StatelessWidget {
  const new({
    required this.entry,
    required this.masked,
    required this.onRevealToggle,
    required this.onMasteryChanged,
    required this.onEdit,
    required this.onDelete,
    this.onOpenSource,
  });

  final VocabEntry entry;
  final bool masked;
  final VoidCallback onRevealToggle;
  final ValueChanged<VocabMastery> onMasteryChanged;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback? onOpenSource;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;
    final accent = entry.mastery.accentColor(colorScheme);

    return TactilePress(
      pressedScale: 0.988,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: const .all(.circular(kSaberCardRadius)),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(
              alpha: isDark ? 0.55 : 0.85,
            ),
            width: 0.75,
          ),
          boxShadow: isDark ? null : kSaberBookShadow,
        ),
        child: Material(
          type: .transparency,
          child: InkWell(
            onTap: masked ? onRevealToggle : onEdit,
            borderRadius: const .all(.circular(kSaberCardRadius)),
            child: Padding(
              padding: const .fromLTRB(16, 14, 14, 12),
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Row(
                    crossAxisAlignment: .start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: .start,
                          children: [
                            Text(
                              entry.term,
                              maxLines: 1,
                              overflow: .ellipsis,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: .w700,
                                letterSpacing: -0.2,
                                color: colorScheme.onSurface,
                              ),
                            ),
                            if (entry.phonetic.isNotEmpty ||
                                entry.partOfSpeech.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  if (entry.partOfSpeech.isNotEmpty)
                                    Padding(
                                      padding: const .only(right: 6),
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: colorScheme.primaryContainer,
                                          borderRadius: const .all(
                                            .circular(6),
                                          ),
                                        ),
                                        child: Padding(
                                          padding: const .symmetric(
                                            horizontal: 6,
                                            vertical: 1,
                                          ),
                                          child: Text(
                                            entry.partOfSpeech,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: .w600,
                                              color: colorScheme.primary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (entry.phonetic.isNotEmpty)
                                    Flexible(
                                      child: Text(
                                        entry.phonetic,
                                        maxLines: 1,
                                        overflow: .ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontStyle: .italic,
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      PopupMenuButton<String>(
                        padding: .zero,
                        icon: Icon(
                          Icons.more_horiz_rounded,
                          size: 18,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        onSelected: (v) {
                          if (v == 'edit') onEdit();
                          if (v == 'source') onOpenSource?.call();
                          if (v == 'delete') onDelete();
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(value: 'edit', child: Text('编辑')),
                          if (onOpenSource != null)
                            const PopupMenuItem(
                              value: 'source',
                              child: Text('回到出处笔记'),
                            ),
                          const PopupMenuItem(
                            value: 'delete',
                            child: Text('删除'),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: masked
                        ? Center(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: colorScheme.surfaceContainerLow,
                                borderRadius: const .all(.circular(10)),
                              ),
                              child: Padding(
                                padding: const .symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                child: Row(
                                  mainAxisSize: .min,
                                  children: [
                                    Icon(
                                      Icons.touch_app_outlined,
                                      size: 16,
                                      color: colorScheme.primary,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '轻点翻开释义与语境例句',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: .w500,
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        : Column(
                            crossAxisAlignment: .start,
                            children: [
                              Text(
                                entry.meaning,
                                maxLines: 2,
                                overflow: .ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.4,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                              if (entry.collocations.isNotEmpty) ...[
                                const SizedBox(height: 5),
                                Text(
                                  '搭配：${entry.collocations}',
                                  maxLines: 1,
                                  overflow: .ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colorScheme.primary,
                                  ),
                                ),
                              ],
                              if (entry.exampleSentence.isNotEmpty) ...[
                                const SizedBox(height: 5),
                                Text(
                                  entry.exampleSentence,
                                  maxLines: 2,
                                  overflow: .ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.35,
                                    fontStyle: .italic,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      for (final level in VocabMastery.values) ...[
                        Padding(
                          padding: const .only(right: 6),
                          child: InkWell(
                            onTap: () => onMasteryChanged(level),
                            borderRadius: const .all(.circular(8)),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: entry.mastery == level
                                    ? accent.withValues(alpha: 0.14)
                                    : colorScheme.surfaceContainerLow,
                                borderRadius: const .all(.circular(8)),
                                border: entry.mastery == level
                                    ? Border.all(
                                        color: accent.withValues(alpha: 0.45),
                                        width: 0.75,
                                      )
                                    : null,
                              ),
                              child: Padding(
                                padding: const .symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                child: Text(
                                  level.label,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: entry.mastery == level
                                        ? .w600
                                        : .w400,
                                    color: entry.mastery == level
                                        ? accent
                                        : colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VocabEmptyState extends StatelessWidget {
  const new({required this.hasSearch, required this.onAdd});

  final bool hasSearch;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Center(
      child: Padding(
        padding: const .all(32),
        child: Column(
          mainAxisSize: .min,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer.withValues(alpha: 0.6),
                borderRadius: const .all(.circular(16)),
              ),
              child: Padding(
                padding: const .all(14),
                child: Icon(
                  Icons.translate_rounded,
                  size: 32,
                  color: colorScheme.primary,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              hasSearch ? '未找到匹配的生词或语块' : '还没有收录英语生词与语块',
              style: TextStyle(
                fontSize: 16,
                fontWeight: .w600,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hasSearch
                  ? '试试更换关键词或切换掌握度筛选'
                  : '精读原版 PDF 时可随时在编辑器侧栏速记，或用 AI 长难句拆解一键收录，支持翻牌背词与导出 Anki',
              textAlign: .center,
              style: TextStyle(
                fontSize: 13,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            if (!hasSearch) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('记下第一个生词'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class VocabEditorDialog extends StatefulWidget {
  const new({
    super.key,
    this.existing,
    this.sourceNotePath,
    this.sourcePageIndex,
  });

  final VocabEntry? existing;
  final String? sourceNotePath;
  final int? sourcePageIndex;

  @override
  State<VocabEditorDialog> createState() => _VocabEditorDialogState();
}

class _VocabEditorDialogState extends State<VocabEditorDialog> {
  static const _posOptions = ['n.', 'v.', 'adj.', 'adv.', 'phr.', 'idiom'];

  late final _term = TextEditingController(text: widget.existing?.term ?? '');
  late final _phonetic = TextEditingController(
    text: widget.existing?.phonetic ?? '',
  );
  late final _meaning = TextEditingController(
    text: widget.existing?.meaning ?? '',
  );
  late final _collocations = TextEditingController(
    text: widget.existing?.collocations ?? '',
  );
  late final _example = TextEditingController(
    text: widget.existing?.exampleSentence ?? '',
  );
  late var _pos = widget.existing?.partOfSpeech ?? '';

  @override
  void dispose() {
    _term.dispose();
    _phonetic.dispose();
    _meaning.dispose();
    _collocations.dispose();
    _example.dispose();
    super.dispose();
  }

  void _submit() {
    final term = _term.text.trim();
    final meaning = _meaning.text.trim();
    if (term.isEmpty || meaning.isEmpty) return;
    final now = DateTime.now();
    final entry = widget.existing != null
        ? widget.existing!.copyWith(
            term: term,
            phonetic: _phonetic.text.trim(),
            partOfSpeech: _pos,
            meaning: meaning,
            collocations: _collocations.text.trim(),
            exampleSentence: _example.text.trim(),
            updatedAt: now,
          )
        : VocabEntry(
            id: 'v_${now.microsecondsSinceEpoch}',
            term: term,
            phonetic: _phonetic.text.trim(),
            partOfSpeech: _pos,
            meaning: meaning,
            collocations: _collocations.text.trim(),
            exampleSentence: _example.text.trim(),
            sourceNotePath: widget.sourceNotePath,
            sourcePageIndex: widget.sourcePageIndex,
            createdAt: now,
            updatedAt: now,
          );
    Navigator.pop(context, entry);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? '记生词 / 语块' : '编辑生词卡片'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .start,
            children: [
              TextField(
                controller: _term,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '单词 / 语块 *',
                  hintText: '例如 ubiquitous / take sth. for granted',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _phonetic,
                decoration: const InputDecoration(
                  labelText: '音标（可选）',
                  hintText: '例如 /juːˈbɪkwɪtəs/',
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final pos in _posOptions)
                    ChoiceChip(
                      label: Text(pos),
                      selected: _pos == pos,
                      onSelected: (selected) =>
                          setState(() => _pos = selected ? pos : ''),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _meaning,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: '核心释义 / 熟词僻义 *',
                  hintText: '例如 无处不在的；随处可见的',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _collocations,
                decoration: const InputDecoration(
                  labelText: '固定搭配 / 近义词（可选）',
                  hintText: '例如 ubiquitous presence / omnipresent',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _example,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '原句语境（可选）',
                  hintText: '摘录外刊或原著里的原句，方便结合语境复习',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}
