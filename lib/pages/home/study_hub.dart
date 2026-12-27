import 'dart:async';
import 'dart:io';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/review_practice.dart';
import 'package:saber/components/student_ai/study_clipper.dart';
import 'package:saber/components/student_ai/study_result_view.dart';
import 'package:saber/components/student_ai/vocab_notebook_view.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/note_progress_store.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/student_ai/study_ai_config.dart';
import 'package:saber/data/student_ai/study_exam_pdf.dart';
import 'package:saber/data/student_ai/study_review_store.dart';
import 'package:saber/pages/editor/editor.dart';

enum _StudyAddAction { fromImage, fromNote, fromDateRange }

enum _StudyHubTab { mistakes, vocab }

/// First-class minimalist tablet Study & Mistake Review Workspace (`/home/study`).
/// Uses a Master-Detail 2-column layout on tablets (`>= 840dp`) and collapses
/// cleanly into a single-column card stream on narrow screens.
class StudyHubPage extends StatefulWidget {
  const new({super.key, this.initialNotePath});

  /// One-shot hint set by Home's review strip when mistakes are clear (`0`)
  /// while English vocabulary cards are due (`> 0`).
  static var preferVocabOnNextOpen = false;
  static var dueOnNextOpen = false;

  /// Optional note path passed when jumping directly from a note card.
  final String? initialNotePath;

  @override
  State<StudyHubPage> createState() => _StudyHubPageState();
}

class _StudyHubPageState extends State<StudyHubPage> {
  final searchController = TextEditingController();
  final revealedIds = <String>{};

  List<StudyReviewItem> items = const [];
  var aiConfig = const StudyAiConfig();
  var loading = true;
  var busy = false;
  String? error;

  StudyMastery? masteryFilter;
  var dueOnly = false;
  var _searchOpen = false;
  String? causeFilter;
  String? subjectFilter;
  String? selectedId;
  var _activeTab = _StudyHubTab.mistakes;

  String? editingNoteId;
  final noteEditController = TextEditingController();

  @override
  void initState() {
    super.initState();
    dueOnly = StudyHubPage.dueOnNextOpen;
    StudyHubPage.dueOnNextOpen = false;
    StudyReviewStore.pendingCount.addListener(_refreshDue);
    if (StudyHubPage.preferVocabOnNextOpen) {
      _activeTab = _StudyHubTab.vocab;
      StudyHubPage.preferVocabOnNextOpen = false;
    }
    StudyReviewStore.revision.addListener(_onStoreChanged);
    _loadData();
    if (widget.initialNotePath != null &&
        widget.initialNotePath!.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_clipFromSpecificNote(widget.initialNotePath!));
      });
    }
  }

  @override
  void dispose() {
    StudyReviewStore.pendingCount.removeListener(_refreshDue);
    StudyReviewStore.revision.removeListener(_onStoreChanged);
    searchController.dispose();
    noteEditController.dispose();
    super.dispose();
  }

  void _onStoreChanged() {
    if (mounted) unawaited(_loadData(silent: true));
  }

  void _refreshDue() {
    if (mounted) setState(() {});
  }

  Future<void> _practice(StudyReviewItem item, {ReviewAttempt? previous}) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => ReviewPractice(item: item, history: previous)),
    );
    if (!mounted || saved != true) return;
    await _loadData(silent: true);
    if (!mounted) return;
    final updated = items.where((i) => i.id == item.id).firstOrNull;
    final due = updated?.dueAt;
    if (due == null) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('重做已保存 · 下次复习 ${_when(due)}'),
    ));
  }

  String _when(DateTime at) {
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${at.month}月${at.day}日${at.hour == 0 && at.minute == 0 ? '' : ' ${pad(at.hour)}:${pad(at.minute)}'}';
  }

  Future<void> _exam(List<StudyReviewItem> filtered) async {
    final candidates = filtered.where((i) =>
        i.imagePath != null && File(i.imagePath!).existsSync()).toList();
    final limit = await showDialog<int>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('考前练习卷'),
      scrollable: true,
      content: Text(candidates.isEmpty ? '当前筛选中没有可读取的题图。请先摘录原题。'
        : '当前筛选有 ${candidates.length} 道可用题图。优先到期题，兼顾不同错因。自动保留答题空白，隐藏解析及你标出的答案。\n\n仅在本机生成 A4 PDF。'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
        for (final n in {5, 10, 20, candidates.length})
          if (n > 0 && n <= candidates.length && n <= 20)
            FilledButton.tonal(onPressed: () => Navigator.pop(ctx, n), child: Text('$n 题')),
      ],
    ));
    if (!mounted || limit == null) return;
    setState(() => busy = true);
    try {
      final now = DateTime.now();
      final bytes = await StudyExamPdf.generatePdf(
        items: StudyReviewStore.practiceExam(candidates, now, limit: limit),
        title: '${subjectFilter ?? ''}考前练习卷',
        includeSolutions: false, answerSpaceHeight: 185,
      );
      if (!mounted) return;
      await FileManager.exportFile('考前练习卷-${now.year}-${now.month}-${now.day}.pdf', bytes, context: context);
    } catch (e) {
      if (mounted) setState(() => error = '生成考前练习卷失败：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _history(StudyReviewItem item) async {
    final picked = await showModalBottomSheet<ReviewAttempt>(
      context: context, showDragHandle: true, useSafeArea: true,
      builder: (ctx) => ListView(shrinkWrap: true, children: [
        const ListTile(title: Text('重做记录'), subtitle: Text('带笔迹的记录可打开副本，原记录保持不变。')),
        for (final a in item.attempts.reversed)
          ListTile(
            leading: Icon(a.sheet == null ? Icons.history : Icons.draw_outlined),
            title: Text([a.grade.label, if (a.cause.isNotEmpty) a.cause].join(' · ')),
            subtitle: Text('${a.at.year}年${_when(a.at)}'),
            onTap: a.sheet == null ? null : () => Navigator.pop(ctx, a),
          ),
      ]),
    );
    if (picked != null && mounted) await _practice(item, previous: picked);
  }

  Future<void> _similar(List<StudyReviewItem> related) async {
    final picked = await showModalBottomSheet<StudyReviewItem>(
      context: context, showDragHandle: true, useSafeArea: true,
      builder: (ctx) => ListView.builder(
        shrinkWrap: true, itemCount: related.length,
        itemBuilder: (_, i) {
          final item = related[i];
          return ListTile(
            leading: const Icon(Icons.link),
            title: Text(item.sourceReference ?? item.notePath, maxLines: 2, overflow: .ellipsis),
            subtitle: Text([if (item.cause.isNotEmpty) item.cause, ...item.tags].join(' · ')),
            trailing: const Icon(Icons.draw_outlined),
            onTap: () => Navigator.pop(ctx, item),
          );
        },
      ),
    );
    if (picked != null && mounted) await _practice(picked);
  }

  Future<void> _loadData({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() => loading = true);
    }
    try {
      final loadedItems = await StudyReviewStore.loadAll();
      final loadedConfig = await StudyAiConfigStore.load();
      if (!mounted) return;
      setState(() {
        items = loadedItems;
        aiConfig = loadedConfig;
        loading = false;
        if (selectedId != null &&
            !loadedItems.any((e) => e.id == selectedId)) {
          selectedId = loadedItems.isNotEmpty ? loadedItems.first.id : null;
        } else if (selectedId == null && loadedItems.isNotEmpty) {
          selectedId = loadedItems.first.id;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loading = false;
        error = '读取错题记录失败：$e';
      });
    }
  }

  Future<void> _clipFromSpecificNote(String path) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await StudyClipper.clipFromNote(context, path);
    } catch (e) {
      if (mounted) setState(() => error = '打开笔记失败：$e');
    } finally {
      if (mounted) {
        setState(() => busy = false);
        unawaited(_loadData(silent: true));
      }
    }
  }

  Future<void> _pickNoteAndClip() async {
    final files = await FileManager.getAllFiles();
    final notes =
        files.where((path) => !Editor.isReservedPath(path)).toSet().toList()
          ..sort();
    if (!mounted) return;
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (sheetCtx) => _NoteQuickPickSheet(notes: notes),
    );
    if (picked == null || !mounted) return;
    await _clipFromSpecificNote(picked);
  }

  Future<void> _handleAddAction(_StudyAddAction action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      switch (action) {
        case .fromImage:
          await StudyClipper.clipFromImages(context);
        case .fromNote:
          setState(() => busy = false);
          await _pickNoteAndClip();
          return;
        case .fromDateRange:
          final msg = await StudyClipper.clipFromDateRange(context);
          if (msg != null && mounted) {
            setState(() => error = msg);
          }
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) {
        setState(() => busy = false);
        unawaited(_loadData(silent: true));
      }
    }
  }

  Future<void> _openAiSettings() async {
    final updated = await StudyClipper.openAiSettings(context);
    if (updated != null && mounted) {
      setState(() => aiConfig = updated);
    }
  }

  Future<void> _openInEditor(StudyReviewItem item) async {
    final exists =
        FileManager.doesFileExist(item.notePath + Editor.extension) ||
        FileManager.doesFileExist(item.notePath + Editor.extensionOldJson);
    if (!exists) {
      if (mounted) {
        setState(
          () => error =
              '未找到归档笔记 ${StudyReviewStore.cleanDisplayPath(item.notePath)}，可能已被移动或删除。',
        );
      }
      return;
    }
    GoRouter.of(context).push(RoutePaths.editFilePath(item.notePath));
  }

  void _openSourcePage(({String path, int index}) source, String? region) {
    final exists = FileManager.doesFileExist(source.path + Editor.extension) ||
        FileManager.doesFileExist(source.path + Editor.extensionOldJson);
    final count = NoteProgressStore.of(source.path)?.totalPages;
    if (!exists || (count != null && source.index >= count)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('找不到原笔记或页码已变化，仍可查看保存的题目截图。'),
      ));
      return;
    }
    final target = region == null ? '' : '&region=${Uri.encodeQueryComponent(region)}';
    GoRouter.of(context).push('${RoutePaths.editFilePath(source.path)}&page=${source.index}$target');
  }

  Future<void> _exportPdf(List<StudyReviewItem> filtered) async {
    if (filtered.isEmpty || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await StudyClipper.exportFilteredReviewPdf(
        context,
        items: filtered,
        subjectFilter: subjectFilter,
        masteryFilter: masteryFilter,
      );
    } catch (e) {
      if (mounted) setState(() => error = '导出错题 PDF 失败：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _updateMastery(StudyReviewItem item, StudyMastery next) async {
    await StudyReviewStore.updateMastery(item.id, next);
  }

  Future<void> _deleteItem(StudyReviewItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('移出错题卡片'),
        content: const Text('仅移除本条二刷复习记录，不会删除已归档的手写错题本文件。确定继续吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await StudyReviewStore.deleteItem(item.id);
  }

  Future<void> _saveEditedNote(StudyReviewItem item) async {
    await StudyReviewStore.updateUserNote(item.id, noteEditController.text);
    if (mounted) {
      setState(() => editingNoteId = null);
    }
  }

  void _openImageLightbox(String imagePath, List<Rect> masks) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black.withValues(alpha: 0.92),
        child: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 5.0,
                child: masks.isEmpty
                    ? Image.file(File(imagePath), fit: .contain)
                    : SingleChildScrollView(child: ReviewImage(path: imagePath, masks: masks)),
              ),
            ),
            Positioned(
              top: 16,
              right: 16,
              child: SafeArea(
                child: IconButton.filledTonal(
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _masteryAccent(StudyMastery mastery, ColorScheme cs) => switch (mastery) {
    StudyMastery.needsReview => cs.onSurfaceVariant,
    StudyMastery.practiceAgain => cs.primary,
    StudyMastery.mastered => cs.primary,
  };

  String _formatShortDate(DateTime dt) {
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$m-$d';
  }

  List<StudyReviewItem> _filteredItems() {
    final q = searchController.text.trim().toLowerCase();
    final now = DateTime.now();
    return items.where((item) {
      if (dueOnly && !item.due(now)) return false;
      if (causeFilter != null && item.cause != causeFilter) return false;
      if (masteryFilter != null && item.mastery != masteryFilter) return false;
      if (subjectFilter != null && item.subject != subjectFilter) return false;
      if (q.isNotEmpty) {
        final haystack = [
          item.subject,
          item.category,
          item.notePath,
          item.sourceReference ?? '',
          item.userNote,
          item.aiResult,
          item.cause,
          ...item.tags,
        ].join(' ').toLowerCase();
        if (!haystack.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isWide = screenWidth >= 840;
    final filtered = _filteredItems();
    final subjects =
        items
            .map((e) => e.subject)
            .where((s) => s.isNotEmpty)
            .toSet()
            .toList()
          ..sort();

    StudyReviewItem? selected;
    if (filtered.isNotEmpty) {
      selected = filtered.firstWhere(
        (e) => e.id == selectedId,
        orElse: () => filtered.first,
      );
    }

    return Scaffold(
      backgroundColor: theme.brightness == .dark ? const Color(0xFF181A1C) : const Color(0xFFF7F8F8),
      body: Column(
        children: [
          _buildTopBar(context, filtered, isWide),
          if (busy) const LinearProgressIndicator(minHeight: 2),
          if (error != null)
            Material(
              color: colorScheme.errorContainer.withValues(alpha: 0.45),
              child: Padding(
                padding: const .symmetric(horizontal: 20, vertical: 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 16,
                      color: colorScheme.error,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        error!,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colorScheme.error,
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: .compact,
                      icon: const Icon(Icons.close, size: 16),
                      onPressed: () => setState(() => error = null),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: _activeTab == .vocab
                ? const VocabNotebookView()
                : loading
                ? const Center(child: CircularProgressIndicator())
                : items.isEmpty
                ? _buildEmptyStudio(context)
                : isWide
                ? _buildMasterDetail(context, filtered, subjects, selected)
                : _buildCompactList(context, filtered, subjects),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    List<StudyReviewItem> filtered,
    bool isWide,
  ) {
    final cs = ColorScheme.of(context);
    final mistakes = _activeTab == .mistakes;
    final large = isWide && MediaQuery.textScalerOf(context).scale(16) <= 24;
    Widget tab(_StudyHubTab value, String title) {
      final selected = _activeTab == value;
      return Semantics(
        selected: selected, button: true,
        child: InkWell(
          onTap: () => setState(() => _activeTab = value),
          borderRadius: const .all(.circular(8)),
          child: Padding(
            padding: const .symmetric(vertical: 8),
            child: Text(title,
              style: TextStyle(
                color: selected ? cs.onSurface : cs.onSurfaceVariant,
                fontWeight: selected ? .w600 : .w400,
                fontSize: selected ? (large ? 28 : 20) : (large ? 18 : 16),
              ),
            ),
          ),
        ),
      );
    }

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: isWide ? 32 : 12),
        child: SizedBox(
          height: isWide ? 76 : 64,
          child: Row(children: [
            Expanded(
              child: _searchOpen && mistakes
                  ? TextField(
                      controller: searchController, autofocus: true, maxLines: 1,
                      onChanged: (_) => setState(() {}),
                      textInputAction: .search,
                      decoration: InputDecoration(
                        hintText: '搜索课程、标签或错因',
                        prefixIcon: const Icon(Icons.search, size: 20),
                        suffixIcon: IconButton(
                          tooltip: '退出搜索', icon: const Icon(Icons.close, size: 20),
                          onPressed: () => setState(() {
                            searchController.clear();
                            _searchOpen = false;
                          }),
                        ),
                      ),
                    )
                  : Align(
                      alignment: .centerLeft,
                      child: FittedBox(
                        fit: .scaleDown,
                        child: Row(
                          key: const ValueKey('study_hub_tab_switcher'),
                          mainAxisSize: .min,
                          children: [
                            tab(.mistakes, '错题本'),
                            SizedBox(width: isWide ? 24 : 14),
                            tab(.vocab, '生词本'),
                          ],
                        ),
                      ),
                    ),
            ),
            if (!_searchOpen || !mistakes) ...[
              if (mistakes && items.isNotEmpty)
                IconButton(
                  tooltip: '搜索错题', icon: const Icon(Icons.search, size: 22),
                  onPressed: () => setState(() => _searchOpen = true),
                ),
              PopupMenuButton<String>(
                tooltip: '更多操作',
                enabled: !busy,
                icon: const Icon(Icons.more_horiz),
                onSelected: (value) {
                  if (value == 'pdf') {
                    _exportPdf(filtered);
                  } else {
                    _openAiSettings();
                  }
                },
                itemBuilder: (_) => [
                  if (mistakes && filtered.isNotEmpty)
                    const PopupMenuItem(value: 'pdf', child: Text('导出当前筛选为 PDF')),
                  PopupMenuItem(
                    key: const ValueKey('study-hub-ai-settings'),
                    value: 'ai',
                    child: Text(aiConfig.isConfigured ? 'AI 设置 · ${aiConfig.model}' : '配置 AI'),
                  ),
                ],
              ),
              if (mistakes) ...[
                SizedBox(width: isWide ? 12 : 2),
                PopupMenuButton<_StudyAddAction>(
                  tooltip: '录入新错题', enabled: !busy,
                  onSelected: _handleAddAction,
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: .fromImage, child: Text('拍照 / 相册录错题')),
                    PopupMenuItem(value: .fromNote, child: Text('从已有笔记摘录')),
                    PopupMenuItem(value: .fromDateRange, child: Text('按日期范围批量整理')),
                  ],
                  child: Material(
                    color: const Color(0xFF246958),
                    borderRadius: const .all(.circular(12)),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: large ? 16 : 12, vertical: 11),
                      child: Row(mainAxisSize: .min, children: [
                        const Icon(Icons.add, color: Colors.white, size: 20),
                        if (large) ...[
                          const SizedBox(width: 8),
                          const Text('录错题', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: .w600)),
                        ],
                      ]),
                    ),
                  ),
                ),
              ],
            ],
          ]),
        ),
      ),
    );
  }

  Widget _buildEmptyStudio(BuildContext context) {
    final colors = ColorScheme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const .all(28),
        child: Column(mainAxisSize: .min, children: [
          Icon(Icons.auto_stories_outlined, size: 40, color: colors.primary),
          const SizedBox(height: 16),
          const Text('还没有错题', style: TextStyle(fontSize: 20, fontWeight: .w600)),
          const SizedBox(height: 8),
          Text('从笔记摘录，或点右上角加号导入题图。',
              textAlign: .center, style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant)),
          const SizedBox(height: 14),
          TextButton(onPressed: () => _handleAddAction(.fromNote), child: const Text('从已有笔记摘录')),
        ]),
      ),
    );
  }


  Widget _buildMasterDetail(
    BuildContext context,
    List<StudyReviewItem> filtered,
    List<String> subjects,
    StudyReviewItem? selected,
  ) {
    final colorScheme = ColorScheme.of(context);
    return Row(
      key: const ValueKey('study-hub-master-detail'),
      children: [
        SizedBox(
          width: 328,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colorScheme.surface,
              border: Border(
                right: BorderSide(color: colorScheme.outlineVariant),
              ),
            ),
            child: Column(
              children: [
                _reviewFilters(filtered, subjects),
                Divider(height: 1, color: colorScheme.outlineVariant),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Text(
                            '当前筛选条件下没有错题',
                            style: TextStyle(
                              fontSize: 13,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const .all(12),
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final item = filtered[index];
                            final isSelected = selected?.id == item.id;
                            return _buildMasterTile(context, item, isSelected);
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: selected == null
              ? Center(
                  child: Text(
                    '在左侧选择一道错题开始二刷复习',
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                )
              : _buildDetailDesk(context, selected),
        ),
      ],
    );
  }

  Widget _buildCompactList(
    BuildContext context,
    List<StudyReviewItem> filtered,
    List<String> subjects,
  ) {
    final colorScheme = ColorScheme.of(context);
    return Column(
      children: [
        _reviewFilters(filtered, subjects),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Text(
                    '当前筛选条件下没有错题',
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                )
              : ListView.separated(
                  padding: const .fromLTRB(16, 8, 16, 24),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final item = filtered[index];
                    return _buildMasterTile(
                      context,
                      item,
                      false,
                      onTapOverride: () {
                        showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          showDragHandle: true,
                          useSafeArea: true,
                          backgroundColor:
                              Theme.of(context).scaffoldBackgroundColor,
                          builder: (_) => FractionallySizedBox(
                            heightFactor: 0.9,
                            child: StatefulBuilder(
                              builder: (ctx, setSheetState) {
                                final fresh = items.firstWhere(
                                  (e) => e.id == item.id,
                                  orElse: () => item,
                                );
                                return _buildDetailDesk(
                                  ctx,
                                  fresh,
                                  onLocalRefresh: () => setSheetState(() {}),
                                );
                              },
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

  void _showFilters(List<String> subjects) {
    final causes = items.map((i) => i.cause).where((c) => c.isNotEmpty).toSet();
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, local) {
        void update(VoidCallback mutate) {
          if (!mounted) return;
          setState(mutate);
          local(() {});
        }
        return SingleChildScrollView(
          padding: const .fromLTRB(24, 0, 24, 28),
          child: Column(
            crossAxisAlignment: .start,
            mainAxisSize: .min,
            children: [
              Row(children: [
                const Expanded(child: Text('筛选', style: TextStyle(fontWeight: .w600, fontSize: 20))),
                TextButton(onPressed: () => update(() {
                  masteryFilter = null;
                  subjectFilter = null;
                  causeFilter = null;
                  dueOnly = false;
                }), child: const Text('全部重置')),
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('完成')),
              ]),
              const SizedBox(height: 16),
              const Text('掌握程度'),
              Wrap(spacing: 8, children: [
                for (final level in StudyMastery.values)
                  ChoiceChip(
                    label: Text('${level.label}  ${items.where((e) => e.mastery == level).length}'),
                    selected: masteryFilter == level,
                    onSelected: (v) => update(() => masteryFilter = v ? level : null),
                  ),
              ]),
              if (subjects.isNotEmpty) ...[
                const SizedBox(height: 16),
                const Text('课程'),
                Wrap(spacing: 8, children: [
                  for (final name in subjects)
                    ChoiceChip(
                      label: Text(name), selected: subjectFilter == name,
                      onSelected: (v) => update(() => subjectFilter = v ? name : null),
                    ),
                ]),
              ],
              if (causes.isNotEmpty) ...[
                const SizedBox(height: 16),
                const Text('错因'),
                Wrap(spacing: 8, children: [
                  for (final cause in causes)
                    ChoiceChip(
                      label: Text(cause), selected: causeFilter == cause,
                      onSelected: (v) => update(() => causeFilter = v ? cause : null),
                    ),
                ]),
              ],
            ],
          ),
        );
      }),
    );
  }

  Widget _reviewFilters(List<StudyReviewItem> filtered, List<String> subjects) {
    final cs = ColorScheme.of(context);
    final count = [masteryFilter, subjectFilter, causeFilter].where((v) => v != null).length;
    final due = StudyReviewStore.pendingCount.value;
    final muted = cs.onSurfaceVariant;
    return SizedBox(
      height: 58,
      child: ListView(
        scrollDirection: .horizontal,
        padding: const .symmetric(horizontal: 14),
        children: [
          TextButton(
            key: const ValueKey('review-due'),
            style: TextButton.styleFrom(foregroundColor: dueOnly ? cs.primary : muted),
            onPressed: () => setState(() => dueOnly = !dueOnly),
            child: Text('${dueOnly ? '✓ ' : ''}到期  $due'),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: count > 0 ? cs.primary : muted),
            icon: const Icon(Icons.tune, size: 18),
            label: Text(count > 0 ? '筛选  $count' : '筛选'),
            onPressed: () => _showFilters(subjects),
          ),
          TextButton.icon(
            key: const ValueKey('review-exam'),
            style: TextButton.styleFrom(foregroundColor: muted),
            onPressed: busy || filtered.isEmpty ? null : () => _exam(filtered),
            icon: const Icon(Icons.description_outlined, size: 18),
            label: const Text('考前组卷'),
          ),
        ],
      ),
    );
  }


  Widget _buildMasterTile(
    BuildContext context,
    StudyReviewItem item,
    bool isSelected, {
    VoidCallback? onTapOverride,
  }) {
    final colorScheme = ColorScheme.of(context);
    final accent = _masteryAccent(item.mastery, colorScheme);
    final hasImage =
        item.imagePath != null && File(item.imagePath!).existsSync();
    final titleText = item.subject.isNotEmpty
        ? '${item.subject} · ${item.category}'
        : item.category;
    final cleanNote = StudyReviewStore.cleanDisplayPath(item.notePath);

    return InkWell(
      borderRadius: const .all(.circular(14)),
      onTap:
          onTapOverride ??
          () => setState(() {
            selectedId = item.id;
            editingNoteId = null;
          }),
      child: Container(
        padding: const .all(11),
        decoration: BoxDecoration(
          color: isSelected
              ? colorScheme.primary.withValues(alpha: 0.075)
              : colorScheme.surface,
          borderRadius: const .all(.circular(10)),
        ),
        child: Row(
          crossAxisAlignment: .start,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                borderRadius: const .all(.circular(10)),
                border: Border.all(color: colorScheme.outlineVariant),
              ),
              clipBehavior: .antiAlias,
              child: hasImage && item.masks.isEmpty
                  ? Image.file(File(item.imagePath!), fit: .cover)
                  : Icon(
                      Icons.description_outlined,
                      size: 22,
                      color: colorScheme.onSurfaceVariant,
                    ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(shape: .circle, color: accent),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          titleText,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: .w600,
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ),
                      Text(
                        item.due(DateTime.now()) ? '已到期' :
                            item.dueAt == null ? _formatShortDate(item.createdAt) : '${_formatShortDate(item.dueAt!)} 复习',
                        style: TextStyle(
                          fontSize: 11,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  if (cleanNote.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      cleanNote,
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (item.tags.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final tag in item.tags.take(3))
                          Container(
                            padding: const .symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerHigh,
                              borderRadius: const .all(.circular(6)),
                            ),
                            child: Text(
                              tag,
                              style: TextStyle(
                                fontSize: 10.5,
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
          ],
        ),
      ),
    );
  }

  Widget _buildDetailDesk(
    BuildContext context,
    StudyReviewItem item, {
    VoidCallback? onLocalRefresh,
  }) {
    final colorScheme = ColorScheme.of(context);
    final accent = _masteryAccent(item.mastery, colorScheme);
    final hasImage =
        item.imagePath != null && File(item.imagePath!).existsSync();
    final revealed = revealedIds.contains(item.id);
    final related = item.related(items);
    final compact = MediaQuery.sizeOf(context).width < 600;
    final covers = revealed ? const <Rect>[] : item.masks;
    final isEditingNote = editingNoteId == item.id;
    final hasAnswer = item.userNote.isNotEmpty || item.aiResult.isNotEmpty;
    final cleanNote = StudyReviewStore.cleanDisplayPath(item.notePath);
    final cleanSource = item.sourceReference == null
        ? ''
        : StudyReviewStore.cleanDisplayPath(item.sourceReference!);
    final source = StudyReviewStore.sourcePage(item.sourceReference);

    void refresh() {
      if (mounted) setState(() {});
      onLocalRefresh?.call();
    }

    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 24, vertical: 18),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780),
          child: Column(
            crossAxisAlignment: .start,
            children: [
              // Top metadata & action bar
              Container(
                padding: const .all(18),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: const .all(.circular(16)),
                  border: Border.all(color: colorScheme.outlineVariant),
                ),
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Row(
                      crossAxisAlignment: .start,
                      children: [
                        Expanded(
                          child: Column(crossAxisAlignment: .start, children: [
                            Text(item.subject.isNotEmpty ? item.subject : item.category,
                                maxLines: 2, overflow: .ellipsis,
                                style: TextStyle(color: colorScheme.onSurface,
                                    fontSize: 19, fontWeight: .w600)),
                            if (cleanSource.isNotEmpty || cleanNote.isNotEmpty)
                              Text(cleanSource.isNotEmpty ? cleanSource : cleanNote,
                                  maxLines: 2, overflow: .ellipsis,
                                  style: TextStyle(fontSize: 13, color: colorScheme.onSurfaceVariant)),
                          ]),
                        ),
                        if (item.notePath.isNotEmpty && !compact)
                          TextButton.icon(
                            onPressed: () => _openInEditor(item),
                            icon: const Icon(Icons.edit_outlined, size: 17),
                            label: const Text('打开错题本手写'),
                          ),
                        if (item.notePath.isNotEmpty && compact)
                          IconButton(
                            tooltip: '打开错题本手写',
                            onPressed: () => _openInEditor(item),
                            icon: const Icon(Icons.edit_outlined),
                          ),
                        IconButton(
                          tooltip: '移除错题卡片',
                          onPressed: () => _deleteItem(item),
                          icon: Icon(Icons.delete_outline, size: 20, color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                    if (item.tags.isNotEmpty)
                      Text(item.tags.join('   ·   '), maxLines: 2, overflow: .ellipsis,
                          style: TextStyle(fontSize: 13, color: colorScheme.onSurfaceVariant)),
                    const SizedBox(height: 12),
                    Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: .center, children: [
                      FilledButton.icon(
                        key: const ValueKey('review-practice'),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF246958), foregroundColor: Colors.white,
                          shape: const RoundedRectangleBorder(borderRadius: .all(.circular(12))),
                        ),
                        onPressed: () async {
                          await _practice(item);
                          if (context.mounted) refresh();
                        },
                        icon: const Icon(Icons.draw_outlined, size: 17),
                        label: const Text('在原题旁重做'),
                      ),
                      if (source != null)
                        TextButton.icon(
                          onPressed: () => _openSourcePage(source, item.sourceRegion),
                          icon: const Icon(Icons.menu_book_outlined, size: 18),
                          label: Text('原题 · 第 ${source.index + 1} 页'),
                        ),
                      if (item.attempts.isNotEmpty)
                        TextButton(onPressed: () => _history(item), child: Text('记录 ${item.attempts.length}')),
                      if (related.isNotEmpty)
                        TextButton(onPressed: () => _similar(related), child: Text('同类题 ${related.length}')),
                      PopupMenuButton<StudyMastery>(
                        tooltip: '修改掌握程度',
                        initialValue: item.mastery,
                        itemBuilder: (_) => [
                          for (final m in StudyMastery.values)
                            PopupMenuItem(value: m, child: Text(m.label)),
                        ],
                        onSelected: (m) async {
                          if (m == item.mastery) return;
                          await _updateMastery(item, m);
                          if (context.mounted) refresh();
                        },
                        child: Padding(
                          padding: const .symmetric(vertical: 12, horizontal: 6),
                          child: Row(mainAxisSize: .min, children: [
                            Text(item.mastery.label, style: TextStyle(fontSize: 13, color: accent)),
                            Icon(Icons.expand_more, size: 17, color: accent),
                          ]),
                        ),
                      ),
                    ]),
                    if (item.dueAt != null)
                      Padding(
                        padding: const .symmetric(vertical: 6),
                        child: Text([
                          if (item.cause.isNotEmpty) '错因 · ${item.cause}',
                          if (item.due(DateTime.now())) '已到期' else '下次复习 ${_when(item.dueAt!)}',
                        ].join('    '), style: Theme.of(context).textTheme.bodySmall),
                      ),

                  ],
                ),
              ),
              if (hasImage) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: const .all(.circular(16)),
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  clipBehavior: .antiAlias,
                  child: Stack(
                    children: [
                      GestureDetector(
                        onTap: () => _openImageLightbox(item.imagePath!, covers),
                        onDoubleTap: source == null ? null : () => _openSourcePage(source, item.sourceRegion),
                        child: covers.isNotEmpty
                            ? ReviewImage(path: item.imagePath!, masks: covers)
                            : ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight: 160,
                            maxHeight: 380,
                          ),
                          child: Center(
                            child: Image.file(
                              File(item.imagePath!),
                              fit: .contain,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: Material(
                          color: Colors.black.withValues(alpha: 0.56),
                          borderRadius: const .all(.circular(18)),
                          child: InkWell(
                            borderRadius: const .all(.circular(18)),
                            onTap: () => _openImageLightbox(item.imagePath!, covers),
                            child: const Padding(
                              padding: .symmetric(horizontal: 10, vertical: 5),
                              child: Row(
                                mainAxisSize: .min,
                                children: [
                                  Icon(
                                    Icons.zoom_in,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    '放大查看',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              // Spoiler-masked analysis & editable self-note card
              Container(
                width: double.infinity,
                padding: const .all(18),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: const .all(.circular(16)),
                  border: Border.all(color: colorScheme.outlineVariant),
                ),
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          revealed
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 18,
                          color: colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: Text(
                          '解析与错因反思',
                          maxLines: 2,
                          overflow: .ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: .w600,
                            color: colorScheme.onSurface,
                          ),
                        )),
                        if (!isEditingNote)
                          TextButton.icon(
                            onPressed: () {
                              noteEditController.text = item.userNote;
                              revealedIds.add(item.id);
                              editingNoteId = item.id;
                              refresh();
                            },
                            icon: const Icon(Icons.edit_note, size: 17),
                            label: const Text('编辑自注'),
                          ),
                        if (hasAnswer || item.masks.isNotEmpty)
                          TextButton(
                            onPressed: () {
                              if (revealed) {
                                revealedIds.remove(item.id);
                              } else {
                                revealedIds.add(item.id);
                              }
                              refresh();
                            },
                            child: Text(revealed ? '收起防剧透' : '展开解析'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (isEditingNote) ...[
                      TextField(
                        controller: noteEditController,
                        maxLines: 4,
                        autofocus: true,
                        decoration: const InputDecoration(
                          hintText: '写下这道题的错因、关键思路或提醒…',
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: .end,
                        children: [
                          TextButton(
                            onPressed: () {
                              editingNoteId = null;
                              refresh();
                            },
                            child: const Text('取消'),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: () async {
                              await _saveEditedNote(item);
                              refresh();
                            },
                            child: const Text('保存自注'),
                          ),
                        ],
                      ),
                    ] else if (!hasAnswer) ...[
                      Text(
                        '暂无自注或解析，点击右上角「编辑自注」随时补充错因与思路。',
                        style: TextStyle(
                          fontSize: 13,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ] else if (!revealed) ...[
                      InkWell(
                        borderRadius: const .all(.circular(12)),
                        onTap: () {
                          revealedIds.add(item.id);
                          refresh();
                        },
                        child: Container(
                          width: double.infinity,
                          padding: const .symmetric(
                            horizontal: 16,
                            vertical: 22,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerLow,
                            borderRadius: const .all(.circular(12)),
                            border: Border.all(
                              color: colorScheme.outlineVariant,
                            ),
                          ),
                          child: Column(
                            children: [
                              Icon(
                                Icons.lock_open_outlined,
                                size: 22,
                                color: colorScheme.primary,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '解析已遮罩（防剧透模式）',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: .w600,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '先自己重做一遍，点击此处核对自注与解答',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ] else ...[
                      if (item.userNote.isNotEmpty) ...[
                        Container(
                          width: double.infinity,
                          padding: const .all(12),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerLow,
                            borderRadius: const .all(.circular(10)),
                          ),
                          child: Column(
                            crossAxisAlignment: .start,
                            children: [
                              Text(
                                '我的错因与自注',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: .w600,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 4),
                              SelectableText(
                                item.userNote,
                                style: const TextStyle(height: 1.5),
                              ),
                            ],
                          ),
                        ),
                        if (item.aiResult.isNotEmpty)
                          const SizedBox(height: 12),
                      ],
                      if (item.aiResult.isNotEmpty)
                        StudyResultView(text: item.aiResult),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


class _NoteQuickPickSheet extends StatefulWidget {
  const new({required this.notes});

  final List<String> notes;

  @override
  State<_NoteQuickPickSheet> createState() => _NoteQuickPickSheetState();
}

class _NoteQuickPickSheetState extends State<_NoteQuickPickSheet> {
  var query = '';

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final filtered = widget.notes
        .where((p) => query.isEmpty || p.toLowerCase().contains(query))
        .toList();
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SizedBox(
        height: (MediaQuery.sizeOf(context).height * 0.62).clamp(260.0, 520.0),
        child: Column(
          crossAxisAlignment: .start,
          children: [
            Text(
              '选择要摘录的笔记',
              style: TextStyle(
                fontSize: 17,
                fontWeight: .w700,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
              decoration: const InputDecoration(
                isDense: true,
                prefixIcon: Icon(Icons.search, size: 18),
                hintText: '搜索笔记名称…',
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Text(
                        '没有找到匹配的笔记',
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    )
                  : ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        final path = filtered[index];
                        final clean = StudyReviewStore.cleanDisplayPath(path);
                        return InkWell(
                          borderRadius: const .all(.circular(12)),
                          onTap: () => Navigator.pop(context, path),
                          child: Container(
                            padding: const .symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerLow,
                              borderRadius: const .all(.circular(12)),
                              border: Border.all(
                                color: colorScheme.outlineVariant,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.description_outlined,
                                  size: 19,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    clean,
                                    maxLines: 1,
                                    overflow: .ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: .w500,
                                      color: colorScheme.onSurface,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right,
                                  size: 18,
                                  color: colorScheme.onSurfaceVariant,
                                ),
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

/// Compact drawer/sheet opened right inside [Editor] so students can review
/// mistakes related to the currently open note or jump to the full study hub
/// without leaving their PDF/worksheet.
class EditorNoteMistakesSheet extends StatefulWidget {
  const new({
    super.key,
    required this.notePath,
    required this.noteName,
    required this.onClipCurrentPage,
  });

  final String notePath;
  final String noteName;
  final VoidCallback onClipCurrentPage;

  @override
  State<EditorNoteMistakesSheet> createState() =>
      _EditorNoteMistakesSheetState();
}

class _EditorNoteMistakesSheetState extends State<EditorNoteMistakesSheet> {
  var showAll = false;
  final revealedIds = <String>{};
  late Future<List<StudyReviewItem>> itemsFuture = StudyReviewStore.loadAll();

  @override
  void initState() {
    super.initState();
    StudyReviewStore.revision.addListener(_reload);
  }

  @override
  void dispose() {
    StudyReviewStore.revision.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      itemsFuture = StudyReviewStore.loadAll();
    });
  }

  bool _matchesNote(StudyReviewItem item) {
    final normNote = widget.notePath.toLowerCase();
    final normName = widget.noteName.toLowerCase();
    final ref = (item.sourceReference ?? '').toLowerCase();
    final saved = item.notePath.toLowerCase();
    return (normNote.isNotEmpty &&
            (saved == normNote || ref.contains(normNote))) ||
        (normName.isNotEmpty && ref.contains(normName));
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return SafeArea(
      child: Padding(
        padding: const .fromLTRB(18, 4, 18, 16),
        child: Column(
          crossAxisAlignment: .start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.auto_stories_outlined,
                  size: 20,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    children: [
                      Text(
                        '关联错题速览',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: .w700,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      Text(
                        StudyReviewStore.cleanDisplayPath(
                          widget.notePath.isNotEmpty
                              ? widget.notePath
                              : widget.noteName,
                        ),
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: () {
                    Navigator.pop(context);
                    widget.onClipCurrentPage();
                  },
                  icon: const Icon(Icons.auto_awesome, size: 16),
                  label: const Text('框选本页'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, label: Text('本笔记相关')),
                ButtonSegment(value: true, label: Text('全部错题')),
              ],
              selected: {showAll},
              onSelectionChanged: (s) => setState(() => showAll = s.first),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: FutureBuilder<List<StudyReviewItem>>(
                future: itemsFuture,
                builder: (context, snapshot) {
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final all = snapshot.data!;
                  final list = showAll
                      ? all
                      : all.where(_matchesNote).toList();
                  if (list.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisSize: .min,
                        children: [
                          Icon(
                            Icons.inbox_outlined,
                            size: 36,
                            color: colorScheme.onSurfaceVariant.withValues(
                              alpha: 0.45,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            showAll
                                ? '错题本目前还是空的'
                                : '这份笔记还没有摘录过错题',
                            style: TextStyle(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: () {
                              Navigator.pop(context);
                              widget.onClipCurrentPage();
                            },
                            icon: const Icon(Icons.crop, size: 17),
                            label: const Text('立刻框选本页入库'),
                          ),
                        ],
                      ),
                    );
                  }
                  return ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final item = list[index];
                      final revealed = revealedIds.contains(item.id);
                      final hasImage =
                          item.imagePath != null &&
                          File(item.imagePath!).existsSync();
                      return Container(
                        padding: const .all(12),
                        decoration: BoxDecoration(
                          color: colorScheme.surfaceContainerLow,
                          borderRadius: const .all(.circular(14)),
                          border: Border.all(
                            color: colorScheme.outlineVariant,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: .start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  item.subject.isNotEmpty
                                      ? '${item.subject} · ${item.mastery.label}'
                                      : item.mastery.label,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: .w600,
                                  ),
                                ),
                                const Spacer(),
                                PopupMenuButton<StudyMastery>(
                                  tooltip: '更新掌握状态',
                                  onSelected: (m) =>
                                      StudyReviewStore.updateMastery(
                                        item.id,
                                        m,
                                      ),
                                  itemBuilder: (_) => [
                                    for (final m in StudyMastery.values)
                                      PopupMenuItem(
                                        value: m,
                                        child: Text(m.label),
                                      ),
                                  ],
                                  child: Padding(
                                    padding: const .symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    child: Text(
                                      '切换状态 ▾',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colorScheme.primary,
                                        fontWeight: .w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (hasImage) ...[
                              const SizedBox(height: 8),
                              ClipRRect(
                                borderRadius: const .all(.circular(10)),
                                child: Container(
                                  color: Colors.white,
                                  constraints: const BoxConstraints(
                                    maxHeight: 160,
                                  ),
                                  width: double.infinity,
                                  child: Image.file(
                                    File(item.imagePath!),
                                    fit: .contain,
                                  ),
                                ),
                              ),
                            ],
                            if (item.userNote.isNotEmpty ||
                                item.aiResult.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              if (!revealed)
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      setState(() => revealedIds.add(item.id)),
                                  icon: const Icon(
                                    Icons.visibility_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('展开解析'),
                                )
                              else ...[
                                if (item.userNote.isNotEmpty)
                                  Text(
                                    item.userNote,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                if (item.aiResult.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  StudyResultView(text: item.aiResult),
                                ],
                              ],
                            ],
                          ],
                        ),
                      );
                    },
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
