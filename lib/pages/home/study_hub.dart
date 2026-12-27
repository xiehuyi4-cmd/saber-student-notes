import 'dart:async';
import 'dart:io';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/review_practice.dart';
import 'package:saber/components/student_ai/study_clipper.dart';
import 'package:saber/components/student_ai/study_result_view.dart';
import 'package:saber/components/student_ai/vocab_notebook_view.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/components/theming/tactile_press.dart';
import 'package:saber/data/constants.dart';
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
    StudyMastery.needsReview => const Color(0xFFD97706),
    StudyMastery.practiceAgain => cs.primary,
    StudyMastery.mastered => const Color(0xFF15803D),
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
      backgroundColor: theme.scaffoldBackgroundColor,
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
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == .dark;
    final primaryBg = isDark ? SaberTheme.darkInk : SaberTheme.lightInk;
    final primaryFg = isDark ? SaberTheme.darkCanvas : SaberTheme.lightSurface;

    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: isWide ? 72 : 64,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: isWide ? 24 : 14),
            child: Builder(
              builder: (context) {
                final bar = Row(
                  mainAxisSize: isWide ? .max : .min,
                  children: [
                Text(
                  _activeTab == .vocab ? '生词本' : '错题本',
                  style: TextStyle(
                    fontSize: isWide ? 24 : 19,
                    fontWeight: .w600,
                    letterSpacing: -0.4,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(width: 12),
                SegmentedButton<_StudyHubTab>(
                  key: const ValueKey('study_hub_tab_switcher'),
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    visualDensity: .compact,
                    tapTargetSize: .shrinkWrap,
                    padding: EdgeInsets.symmetric(
                      horizontal: isWide ? 12 : 8,
                      vertical: 6,
                    ),
                  ),
                  segments: const [
                    ButtonSegment<_StudyHubTab>(
                      value: _StudyHubTab.mistakes,
                      label: Text('错题本'),
                    ),
                    ButtonSegment<_StudyHubTab>(
                      value: _StudyHubTab.vocab,
                      label: Text('英语生词本'),
                    ),
                  ],
                  selected: {_activeTab},
                  onSelectionChanged: (selection) {
                    if (selection.isEmpty) return;
                    setState(() => _activeTab = selection.first);
                  },
                ),
                if (_activeTab == .mistakes && items.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const .symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHigh,
                      borderRadius: const .all(.circular(kSaberCardRadius)),
                    ),
                    child: Text(
                      isWide ? '${items.length} 道' : '${items.length}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: .w500,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
                if (isWide) ...[
                  const SizedBox(width: 24),
                  Expanded(
                    child: Align(
                      alignment: .centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 360),
                        child: Container(
                          height: 40,
                          decoration: BoxDecoration(
                            color: colorScheme.surface,
                            borderRadius: const .all(
                              .circular(kSaberCardRadius),
                            ),
                            boxShadow: isDark ? null : kSaberSoftShadow,
                          ),
                          child: Center(
                            child: TextField(
                              controller: searchController,
                              textAlignVertical: .center,
                              maxLines: 1,
                              onChanged: (_) => setState(() {}),
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.2,
                                color: colorScheme.onSurface,
                              ),
                              decoration: InputDecoration(
                                isDense: true,
                                contentPadding: const .symmetric(
                                  horizontal: 12,
                                  vertical: 0,
                                ),
                                prefixIcon: Icon(
                                  Icons.search_outlined,
                                  size: 18,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                                prefixIconConstraints: const BoxConstraints(
                                  minWidth: 40,
                                  minHeight: 40,
                                ),
                                suffixIconConstraints: const BoxConstraints(
                                  minWidth: 36,
                                  minHeight: 40,
                                ),
                                hintText: '搜索学科、标签、自注或笔记…',
                                hintStyle: TextStyle(
                                  fontSize: 14,
                                  height: 1.2,
                                  color: colorScheme.onSurfaceVariant
                                      .withValues(alpha: 0.75),
                                ),
                                border: .none,
                                enabledBorder: .none,
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: const .all(
                                    .circular(kSaberCardRadius),
                                  ),
                                  borderSide: BorderSide(
                                    color: colorScheme.primary.withValues(
                                      alpha: 0.7,
                                    ),
                                    width: 1.25,
                                  ),
                                ),
                                filled: false,
                                suffixIcon: searchController.text.isEmpty
                                    ? null
                                    : IconButton(
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          size: 16,
                                        ),
                                        onPressed: () =>
                                            setState(searchController.clear),
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                if (!isWide) const SizedBox(width: 8),
                TactilePress(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colorScheme.surface,
                      borderRadius: const .all(.circular(kSaberCardRadius)),
                      boxShadow: isDark ? null : kSaberSoftShadow,
                    ),
                    child: Material(
                      type: .transparency,
                      child: InkWell(
                        key: const ValueKey('study-hub-ai-settings'),
                        borderRadius: const .all(.circular(kSaberCardRadius)),
                        onTap: busy ? null : _openAiSettings,
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: isWide ? 14 : 10,
                            vertical: isWide ? 10 : 8,
                          ),
                          child: Row(
                            mainAxisSize: .min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  shape: .circle,
                                  color: aiConfig.isConfigured
                                      ? colorScheme.primary
                                      : colorScheme.outline,
                                ),
                              ),
                              const SizedBox(width: 6),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: isWide ? 160 : 72,
                                ),
                                child: Text(
                                  aiConfig.isConfigured
                                      ? aiConfig.model
                                      : '配置 AI',
                                  maxLines: 1,
                                  overflow: .ellipsis,
                                  style: TextStyle(
                                    fontSize: isWide ? 13 : 12,
                                    fontWeight: .w500,
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (filtered.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Tooltip(
                    message: '导出当前筛选为 A4 试卷 PDF',
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colorScheme.surface,
                        borderRadius: const .all(.circular(kSaberCardRadius)),
                        boxShadow: isDark ? null : kSaberSoftShadow,
                      ),
                      child: IconButton(
                        visualDensity: isWide ? null : .compact,
                        onPressed: busy ? null : () => _exportPdf(filtered),
                        icon: Icon(
                          Icons.picture_as_pdf_outlined,
                          size: 18,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 6),
                PopupMenuButton<_StudyAddAction>(
                  tooltip: '录入新错题',
                  onSelected: _handleAddAction,
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: .fromImage,
                      child: ListTile(
                        dense: true,
                        contentPadding: .zero,
                        leading: Icon(
                          Icons.add_photo_alternate_outlined,
                          size: 20,
                        ),
                        title: Text('拍照 / 相册录错题'),
                        subtitle: Text('支持多图导入与框选'),
                      ),
                    ),
                    PopupMenuItem(
                      value: .fromNote,
                      child: ListTile(
                        dense: true,
                        contentPadding: .zero,
                        leading: Icon(
                          Icons.note_add_outlined,
                          size: 20,
                        ),
                        title: Text('从已有笔记摘录'),
                        subtitle: Text('支持单页框选与多页勾选'),
                      ),
                    ),
                    PopupMenuItem(
                      value: .fromDateRange,
                      child: ListTile(
                        dense: true,
                        contentPadding: .zero,
                        leading: Icon(
                          Icons.date_range_outlined,
                          size: 20,
                        ),
                        title: Text('按日期范围批量整理'),
                        subtitle: Text('汇总近期笔记统一复盘'),
                      ),
                    ),
                  ],
                  child: TactilePress(
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: isWide ? 16 : 11,
                        vertical: isWide ? 10 : 8,
                      ),
                      decoration: BoxDecoration(
                        color: primaryBg,
                        borderRadius: const .all(.circular(kSaberCardRadius)),
                        boxShadow: isDark ? null : kSaberSoftShadow,
                      ),
                      child: Row(
                        mainAxisSize: .min,
                        children: [
                          Icon(
                            Icons.add_rounded,
                            size: 16,
                            color: primaryFg,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '录错题',
                            style: TextStyle(
                              fontSize: isWide ? 13.5 : 12.5,
                              fontWeight: .w600,
                              color: primaryFg,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                  ],
                );
                return isWide
                    ? bar
                    : SingleChildScrollView(
                        scrollDirection: .horizontal,
                        child: bar,
                      );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyStudio(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;
    return Center(
      child: SingleChildScrollView(
        padding: const .all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Container(
            padding: const .all(32),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: const .all(.circular(kSaberCardRadius)),
              boxShadow: isDark ? null : kSaberSoftShadow,
            ),
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer,
                        borderRadius: const .all(.circular(kSaberCardRadius)),
                      ),
                      child: Icon(
                        Icons.auto_stories_outlined,
                        color: colorScheme.primary,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: .start,
                        children: [
                          Text(
                            '开始整理你的错题本',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: .w600,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '刷题时在编辑页右上角点 ✨ 即可原地框选入库，完全支持离线二刷与导卷。',
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.55,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                _EmptyActionTile(
                  icon: Icons.note_add_outlined,
                  title: '从已有笔记摘录',
                  subtitle: '选择任意讲义或练习卷，支持单页框选或多页勾选归档',
                  onTap: () => _handleAddAction(.fromNote),
                ),
                const SizedBox(height: 12),
                _EmptyActionTile(
                  icon: Icons.add_photo_alternate_outlined,
                  title: '拍照 / 相册录错题',
                  subtitle: '直接导入纸质试卷或截图（支持一次多选）',
                  onTap: () => _handleAddAction(.fromImage),
                ),
                const SizedBox(height: 12),
                _EmptyActionTile(
                  icon: Icons.date_range_outlined,
                  title: '按日期范围批量整理',
                  subtitle: '按修改时间汇集近期笔记，考前集中复盘',
                  onTap: () => _handleAddAction(.fromDateRange),
                ),
              ],
            ),
          ),
        ),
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
          width: 368,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colorScheme.surface,
              border: Border(
                right: BorderSide(color: colorScheme.outlineVariant),
              ),
            ),
            child: Column(
              children: [
                Padding(
                  padding: const .fromLTRB(14, 14, 14, 10),
                  child: _buildMasteryStrip(context),
                ),
                _reviewFilters(filtered),
                if (subjects.isNotEmpty)
                  SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: .horizontal,
                      padding: const .symmetric(horizontal: 14),
                      children: [
                        _SubjectPill(
                          label: '全部学科',
                          selected: subjectFilter == null,
                          onTap: () => setState(() => subjectFilter = null),
                        ),
                        for (final s in subjects) ...[
                          const SizedBox(width: 6),
                          _SubjectPill(
                            label: s,
                            selected: subjectFilter == s,
                            onTap: () => setState(
                              () => subjectFilter = subjectFilter == s ? null : s,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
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
        Padding(
          padding: const .fromLTRB(16, 12, 16, 8),
          child: Column(
            children: [
              SizedBox(
                height: 38,
                child: TextField(
                  controller: searchController,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 13.5),
                  decoration: const InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search, size: 18),
                    hintText: '搜索学科、标签或自注…',
                    contentPadding: .symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: .all(.circular(19)),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _buildMasteryStrip(context),
            ],
          ),
        ),
        _reviewFilters(filtered),
        if (subjects.isNotEmpty)
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: .horizontal,
              padding: const .symmetric(horizontal: 16),
              children: [
                _SubjectPill(
                  label: '全部学科',
                  selected: subjectFilter == null,
                  onTap: () => setState(() => subjectFilter = null),
                ),
                for (final s in subjects) ...[
                  const SizedBox(width: 6),
                  _SubjectPill(
                    label: s,
                    selected: subjectFilter == s,
                    onTap: () => setState(
                      () => subjectFilter = subjectFilter == s ? null : s,
                    ),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 6),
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

  Widget _buildMasteryStrip(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Row(
      children: [
        for (var i = 0; i < StudyMastery.values.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Builder(
              builder: (context) {
                final m = StudyMastery.values[i];
                final count = items.where((e) => e.mastery == m).length;
                final active = masteryFilter == m;
                final accent = _masteryAccent(m, colorScheme);
                return InkWell(
                  borderRadius: const .all(.circular(12)),
                  onTap: () => setState(
                    () => masteryFilter = active ? null : m,
                  ),
                  child: Container(
                    padding: const .symmetric(horizontal: 10, vertical: 9),
                    decoration: BoxDecoration(
                      color: active
                          ? accent.withValues(alpha: 0.12)
                          : colorScheme.surfaceContainerLow,
                      borderRadius: const .all(.circular(12)),
                      border: Border.all(
                        color: active ? accent : colorScheme.outlineVariant,
                        width: active ? 1.3 : 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                shape: .circle,
                                color: accent,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                m.label,
                                maxLines: 1,
                                overflow: .ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: active ? .w600 : .w500,
                                  color: active
                                      ? accent
                                      : colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '$count',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: .w700,
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  Widget _reviewFilters(List<StudyReviewItem> filtered) {
    final causes = items.map((i) => i.cause).where((c) => c.isNotEmpty).toSet();
    final due = StudyReviewStore.pendingCount.value;
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: .horizontal,
        padding: const .symmetric(horizontal: 14),
        children: [
          FilterChip(
            key: const ValueKey('review-due'),
            label: Text('到期 $due'),
            selected: dueOnly,
            onSelected: (v) => setState(() => dueOnly = v),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            key: const ValueKey('review-exam'),
            onPressed: busy || filtered.isEmpty ? null : () => _exam(filtered),
            icon: const Icon(Icons.description_outlined, size: 17),
            label: const Text('考前组卷'),
          ),
          if (causes.isNotEmpty || causeFilter != null)
            PopupMenuButton<String>(
              tooltip: '按错因筛选',
              onSelected: (v) => setState(() => causeFilter = v.isEmpty ? null : v),
              itemBuilder: (_) => [
                const PopupMenuItem(value: '', child: Text('全部错因')),
                for (final c in causes) PopupMenuItem(value: c, child: Text(c)),
              ],
              child: Center(child: Text('${causeFilter ?? '错因'} ▾')),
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
              ? colorScheme.primaryContainer.withValues(alpha: 0.72)
              : colorScheme.surface,
          borderRadius: const .all(.circular(14)),
          border: Border.all(
            color: isSelected ? colorScheme.primary : colorScheme.outlineVariant,
            width: isSelected ? 1.4 : 1,
          ),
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
                          child: Column(
                            crossAxisAlignment: .start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const .symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: 0.13),
                                      borderRadius: const .all(.circular(7)),
                                    ),
                                    child: Text(
                                      item.mastery.label,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: .w600,
                                        color: accent,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(child: Text(
                                    item.subject.isNotEmpty
                                        ? '${item.subject} · ${item.category}'
                                        : item.category,
                                    maxLines: 2, overflow: .ellipsis,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: .w700,
                                      color: colorScheme.onSurface,
                                    ),
                                  )),
                                ],
                              ),
                              if (cleanNote.isNotEmpty ||
                                  cleanSource.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  [
                                    if (cleanNote.isNotEmpty) '归档：$cleanNote',
                                    if (cleanSource.isNotEmpty)
                                      '来源：$cleanSource',
                                  ].join('   ·   '),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (item.notePath.isNotEmpty && !compact)
                          FilledButton.icon(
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
                        const SizedBox(width: 6),
                        IconButton(
                          tooltip: '移除错题卡片',
                          onPressed: () => _deleteItem(item),
                          icon: Icon(
                            Icons.delete_outline,
                            size: 20,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    if (source != null)
                      TextButton.icon(
                        onPressed: () => _openSourcePage(source, item.sourceRegion),
                        icon: const Icon(Icons.menu_book_outlined, size: 18),
                        label: Text('回到原题 · 第 ${source.index + 1} 页${hasImage ? '   双击摘录也可返回' : ''}'),
                      ),
                    if (item.tags.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final tag in item.tags)
                            Container(
                              padding: const .symmetric(
                                horizontal: 9,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: colorScheme.surfaceContainerLow,
                                borderRadius: const .all(.circular(8)),
                                border: Border.all(
                                  color: colorScheme.outlineVariant,
                                ),
                              ),
                              child: Text(
                                '# $tag',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: .center, children: [
                      FilledButton.icon(
                        key: const ValueKey('review-practice'),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF14675C), foregroundColor: Colors.white,
                        ),
                        onPressed: () async {
                          await _practice(item);
                          if (context.mounted) refresh();
                        },
                        icon: const Icon(Icons.draw_outlined, size: 17),
                        label: const Text('在原题旁重做'),
                      ),
                      if (item.attempts.isNotEmpty)
                        TextButton(onPressed: () => _history(item), child: Text('记录 ${item.attempts.length}')),
                      if (related.isNotEmpty)
                        TextButton(onPressed: () => _similar(related), child: Text('同类题 ${related.length}')),
                    ]),
                    if (item.dueAt != null)
                      Padding(
                        padding: const .symmetric(vertical: 6),
                        child: Text([
                          if (item.cause.isNotEmpty) '错因 · ${item.cause}',
                          if (item.due(DateTime.now())) '已到期' else '下次复习 ${_when(item.dueAt!)}',
                        ].join('    '), style: Theme.of(context).textTheme.bodySmall),
                      ),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                    scrollDirection: .horizontal,
                    child:
                    SegmentedButton<StudyMastery>(
                      showSelectedIcon: false,
                      segments: [
                        for (final m in StudyMastery.values)
                          ButtonSegment(value: m, label: Text(m.label)),
                      ],
                      selected: {item.mastery},
                      onSelectionChanged: (s) async {
                        await _updateMastery(item, s.first);
                        if (context.mounted) refresh();
                      },
                    ),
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

class _EmptyActionTile extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return InkWell(
      borderRadius: const .all(.circular(14)),
      onTap: onTap,
      child: Container(
        padding: const .symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLow,
          borderRadius: const .all(.circular(14)),
          border: Border.all(color: colorScheme.outlineVariant),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: colorScheme.surface,
                borderRadius: const .all(.circular(10)),
                border: Border.all(color: colorScheme.outlineVariant),
              ),
              child: Icon(icon, size: 19, color: colorScheme.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: .w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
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
  }
}

class _SubjectPill extends StatelessWidget {
  const new({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return InkWell(
      borderRadius: const .all(.circular(16)),
      onTap: onTap,
      child: Container(
        alignment: .center,
        padding: const .symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? colorScheme.primaryContainer
              : colorScheme.surfaceContainerLow,
          borderRadius: const .all(.circular(16)),
          border: Border.all(
            color: selected ? colorScheme.primary : colorScheme.outlineVariant,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? .w600 : .w500,
            color: selected
                ? colorScheme.onPrimaryContainer
                : colorScheme.onSurfaceVariant,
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
