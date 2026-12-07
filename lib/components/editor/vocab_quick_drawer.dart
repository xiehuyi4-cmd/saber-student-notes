import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/student_ai/vocab_store.dart';

/// Non-blocking right-side quick vocabulary drawer for intensive English PDF
/// reading inside the Editor.
class VocabQuickDrawer extends StatefulWidget {
  const new({
    super.key,
    required this.notePath,
    required this.currentPageIndex,
  });

  final String notePath;
  final int currentPageIndex;

  @override
  State<VocabQuickDrawer> createState() => _VocabQuickDrawerState();
}

class _VocabQuickDrawerState extends State<VocabQuickDrawer> {
  final _termController = TextEditingController();
  final _meaningController = TextEditingController();
  final _exampleController = TextEditingController();

  List<VocabEntry> _entries = const [];
  var _thisNoteOnly = true;
  var _saving = false;

  @override
  void initState() {
    super.initState();
    VocabStore.revision.addListener(_onChanged);
    unawaited(_load());
  }

  @override
  void dispose() {
    VocabStore.revision.removeListener(_onChanged);
    _termController.dispose();
    _meaningController.dispose();
    _exampleController.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) unawaited(_load());
  }

  Future<void> _load() async {
    final all = await VocabStore.loadAll();
    if (!mounted) return;
    setState(() => _entries = all);
  }

  Future<void> _quickSave() async {
    final term = _termController.text.trim();
    final meaning = _meaningController.text.trim();
    if (term.isEmpty || meaning.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      await VocabStore.addQuick(
        term: term,
        meaning: meaning,
        exampleSentence: _exampleController.text.trim(),
        sourceNotePath: widget.notePath,
        sourcePageIndex: widget.currentPageIndex,
      );
      if (!mounted) return;
      _termController.clear();
      _meaningController.clear();
      _exampleController.clear();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final visible = _thisNoteOnly
        ? _entries.where((e) => e.sourceNotePath == widget.notePath).toList()
        : _entries;

    return SafeArea(
      child: SizedBox(
        width: 380,
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            Padding(
              padding: const .fromLTRB(20, 16, 12, 10),
              child: Row(
                children: [
                  Icon(
                    Icons.translate_rounded,
                    size: 20,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '精读生词速记',
                      style: TextStyle(fontSize: 17, fontWeight: .w600),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const .symmetric(horizontal: 16),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: const .all(.circular(kSaberCardRadius)),
                ),
                child: Padding(
                  padding: const .all(12),
                  child: Column(
                    crossAxisAlignment: .stretch,
                    children: [
                      TextField(
                        controller: _termController,
                        textInputAction: .next,
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: '单词或语块（如 nuance / in light of）',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _meaningController,
                        textInputAction: .next,
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: '中文释义 / 熟词僻义',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _exampleController,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: '原句语境（可选，自动关联当前第几页）',
                        ),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: _saving ? null : _quickSave,
                        icon: const Icon(Icons.bookmark_add_outlined, size: 17),
                        label: Text(
                          '记入生词本（第 ${widget.currentPageIndex + 1} 页）',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const .fromLTRB(16, 12, 16, 6),
              child: Row(
                children: [
                  ChoiceChip(
                    label: Text(
                      '本文生词 (${_entries.where((e) => e.sourceNotePath == widget.notePath).length})',
                    ),
                    selected: _thisNoteOnly,
                    onSelected: (_) => setState(() => _thisNoteOnly = true),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text('全部 (${_entries.length})'),
                    selected: !_thisNoteOnly,
                    onSelected: (_) => setState(() => _thisNoteOnly = false),
                  ),
                ],
              ),
            ),
            Expanded(
              child: visible.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const .all(24),
                        child: Text(
                          _thisNoteOnly
                              ? '本文档还没有记录生词，在上方输入即可秒记。'
                              : '生词本还是空的。',
                          textAlign: .center,
                          style: TextStyle(
                            fontSize: 13,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const .fromLTRB(16, 4, 16, 20),
                      itemCount: visible.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final item = visible[index];
                        final accent = item.mastery.accentColor(colorScheme);
                        return DecoratedBox(
                          decoration: BoxDecoration(
                            color: colorScheme.surface,
                            borderRadius: const .all(
                              .circular(kSaberCardRadius),
                            ),
                            border: Border.all(
                              color: colorScheme.outlineVariant.withValues(
                                alpha: 0.75,
                              ),
                              width: 0.75,
                            ),
                          ),
                          child: Padding(
                            padding: const .all(12),
                            child: Column(
                              crossAxisAlignment: .start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        item.term,
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: .w700,
                                        ),
                                      ),
                                    ),
                                    if (item.sourcePageIndex != null)
                                      Text(
                                        'P${item.sourcePageIndex! + 1}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    const SizedBox(width: 6),
                                    InkWell(
                                      onTap: () {
                                        final next = switch (item.mastery) {
                                          .unfamiliar => VocabMastery.vague,
                                          .vague => VocabMastery.mastered,
                                          .mastered => VocabMastery.unfamiliar,
                                        };
                                        VocabStore.updateMastery(item.id, next);
                                      },
                                      borderRadius: const .all(.circular(6)),
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: accent.withValues(alpha: 0.14),
                                          borderRadius: const .all(
                                            .circular(6),
                                          ),
                                        ),
                                        child: Padding(
                                          padding: const .symmetric(
                                            horizontal: 7,
                                            vertical: 2,
                                          ),
                                          child: Text(
                                            item.mastery.label,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: .w600,
                                              color: accent,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  item.meaning,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                                if (item.exampleSentence.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    item.exampleSentence,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontStyle: .italic,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
