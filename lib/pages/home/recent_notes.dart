import 'dart:async';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/invert_widget.dart';
import 'package:saber/components/home/home_layout_button.dart';
import 'package:saber/components/home/masonry_files.dart';
import 'package:saber/components/home/move_note_button.dart';
import 'package:saber/components/home/new_note_button.dart';
import 'package:saber/components/home/note_selection_bar.dart';
import 'package:saber/components/home/preview_card.dart';
import 'package:saber/components/home/welcome.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/components/theming/tactile_press.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/is_this_a_test.dart';
import 'package:saber/data/note_progress_store.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/student_ai/study_review_store.dart';
import 'package:saber/data/student_ai/vocab_store.dart';
import 'package:saber/data/student_folder_style.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:saber/pages/home/study_hub.dart';

class RecentPage extends StatefulHookWidget {
  const new({super.key, this.onQuickMove});

  final void Function(BuildContext context, String filePath)? onQuickMove;

  @override
  State<RecentPage> createState() => _RecentPageState();
}

class _RecentPageState extends State<RecentPage> {
  static const _maxHomeRecentFiles = 8;

  final List<String> filePaths = [];
  List<String> allLibraryFiles = [];
  List<String> topFolders = [];
  Map<String, int> topFolderCounts = const {};
  var failed = false;
  var searching = false;
  var pinnedOnly = false;
  var showAllSubjects = false;
  final searchController = TextEditingController();

  final ValueNotifier<List<String>> selectedFiles = ValueNotifier([]);

  final log = Logger('RecentPage');

  void moveIncorrectlyImportedFiles() async {
    for (final filePath in stows.recentFiles.value) {
      if (filePath.startsWith('/')) continue;

      final String newFilePath;
      if (filePath.startsWith('null/')) {
        newFilePath = await FileManager.suffixFilePathToMakeItUnique(
          filePath.substring('null'.length),
        );
      } else {
        newFilePath = await FileManager.suffixFilePathToMakeItUnique(
          '/$filePath',
        );
      }

      log.warning(
        'Found incorrectly imported file at `$filePath`; moving to `$newFilePath`',
      );
      await FileManager.moveFile(filePath, newFilePath);
    }
  }

  @override
  void initState() {
    findRecentlyAccessedNotes();
    _refreshSubjectFolders();
    unawaited(StudyReviewStore.loadAll());
    unawaited(VocabStore.loadAll());
    fileWriteSubscription = FileManager.fileWriteStream.stream.listen(
      fileWriteListener,
    );
    selectedFiles.addListener(_setState);

    super.initState();
    moveIncorrectlyImportedFiles();
  }

  @override
  void dispose() {
    searchController.dispose();
    selectedFiles.removeListener(_setState);
    selectedFiles.dispose();
    fileWriteSubscription?.cancel();
    super.dispose();
  }

  void _togglePinSelected() {
    final current = List<String>.from(stows.pinnedNotes.value);
    final selected = selectedFiles.value;
    if (selected.isEmpty) return;
    final allPinned = selected.every(current.contains);
    if (allPinned) {
      current.removeWhere(selected.contains);
    } else {
      for (final path in selected) {
        if (!current.contains(path)) current.insert(0, path);
      }
    }
    stows.pinnedNotes.value = current;
    selectedFiles.value = [];
  }

  Future<void> _refreshAllLibraryFiles() async {
    final all = await FileManager.getAllFiles();
    if (!mounted) return;
    setState(() {
      allLibraryFiles = all;
    });
  }

  String? _currentRouterLocation() {
    final router = GoRouter.maybeOf(context);
    if (router == null) return null;
    try {
      return GoRouterState.of(context).uri.toString();
    } catch (_) {
      try {
        return router.routerDelegate.currentConfiguration.uri.toString();
      } catch (_) {
        return null;
      }
    }
  }

  Future<void> _refreshSubjectFolders({bool fromFileListener = false}) async {
    if (!mounted) return;
    if (fromFileListener) {
      final location = _currentRouterLocation();
      if (location != null && !location.startsWith(RoutePaths.prefixOfHome)) {
        return;
      }
    }

    final root = await FileManager.getChildrenOfDirectory('/');
    final dirs = root?.directories ?? const <String>[];
    final all = await FileManager.getAllFiles();
    final counts = <String, int>{for (final d in dirs) d: 0};
    for (final rawFile in all) {
      final norm = StudentFolderStyle.normalizeFolderPath(rawFile);
      if (norm.isEmpty) continue;
      final parts = norm.substring(1).split('/');
      if (parts.length >= 2) {
        final top = parts.first;
        if (counts.containsKey(top)) {
          counts[top] = counts[top]! + 1;
        }
      }
    }

    if (!mounted) return;
    setState(() {
      topFolders = dirs;
      topFolderCounts = counts;
      allLibraryFiles = all;
    });
  }

  StreamSubscription? fileWriteSubscription;
  void fileWriteListener(FileOperation event) {
    findRecentlyAccessedNotes(fromFileListener: true);
    _refreshSubjectFolders(fromFileListener: true);
  }

  void _setState() => setState(() {});

  Future<void> findRecentlyAccessedNotes({bool fromFileListener = false}) async {
    if (!mounted) return;

    if (fromFileListener) {
      final location = _currentRouterLocation();
      if (location != null && !location.startsWith(RoutePaths.prefixOfHome)) {
        return;
      }
    }

    final children = await FileManager.getRecentlyAccessed();
    filePaths.clear();
    if (children.isEmpty) {
      failed = true;
    } else {
      failed = false;
      filePaths.addAll(children);
    }

    if (mounted) setState(() {});
  }

  Future<void> _promptCreateSubjectFolder() async {
    final controller = TextEditingController();
    var selectedColor = StudentFolderStyle.palette.first.color;
    String? errorText;

    final createdName = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final cs = ColorScheme.of(ctx);
          return AdaptiveAlertDialog(
            title: const Text('新建学科文件夹'),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: .min,
                crossAxisAlignment: .start,
                children: [
                  TextField(
                    controller: controller,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: '学科名称（如：大学物理、电子电工）',
                      errorText: errorText,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (val) {
                      final trimmed = val.trim();
                      if (trimmed.isEmpty || trimmed.contains('/')) {
                        setDialogState(() => errorText = '请输入有效的学科名称');
                        return;
                      }
                      Navigator.of(dialogCtx).pop(trimmed);
                    },
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '学科标签色',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: .w600,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      for (final preset in StudentFolderStyle.palette)
                        InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => setDialogState(
                            () => selectedColor = preset.color,
                          ),
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: preset.color,
                              shape: .circle,
                              border: Border.all(
                                color: selectedColor == preset.color
                                    ? cs.onSurface
                                    : Colors.transparent,
                                width: 2.2,
                              ),
                            ),
                            child: selectedColor == preset.color
                                ? const Icon(
                                    Icons.check,
                                    size: 15,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              CupertinoDialogAction(
                onPressed: () => Navigator.of(dialogCtx).pop(),
                child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
              ),
              CupertinoDialogAction(
                isDefaultAction: true,
                onPressed: () {
                  final trimmed = controller.text.trim();
                  if (trimmed.isEmpty || trimmed.contains('/')) {
                    setDialogState(() => errorText = '请输入有效的学科名称');
                    return;
                  }
                  Navigator.of(dialogCtx).pop(trimmed);
                },
                child: const Text('创建'),
              ),
            ],
          );
        },
      ),
    );
    controller.dispose();
    if (createdName == null || createdName.isEmpty || !mounted) return;
    await FileManager.createFolder('/$createdName');
    StudentFolderStyle.setColor('/$createdName', selectedColor);
    await _refreshSubjectFolders();
  }

  void _openNote(String filePath) {
    GoRouter.maybeOf(context)?.push(RoutePaths.editFilePath(filePath));
  }

  void _openQuickMove(String filePath) {
    if (widget.onQuickMove != null) {
      widget.onQuickMove!(context, filePath);
    } else {
      unawaited(
        MoveNoteButton.openMoveDialog(
          context,
          filesToMove: [filePath],
          unselectNotes: () => selectedFiles.value = [],
        ),
      );
    }
  }

  void _openStudyReview({required bool preferVocab}) {
    StudyHubPage.preferVocabOnNextOpen = preferVocab;
    GoRouter.maybeOf(context)?.go(HomeRoutes.studyPath());
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == .dark;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isWide = screenWidth >= 640;
    final showTopInlineActions = screenWidth >= 780;
    final contentWidth = screenWidth >= 600 ? screenWidth - 80 : screenWidth;
    final crossAxisCount = (contentWidth / 225).floor().clamp(2, 4);
    useListenable(stows.homeLayout);
    useListenable(stows.pinnedNotes);
    useListenable(stows.folderColorsJson);
    useListenable(stows.noteProgressJson);

    final query = searchController.text.trim().toLowerCase();
    final pinnedSet = stows.pinnedNotes.value.toSet();
    final sourcePool = query.isEmpty
        ? filePaths
        : (allLibraryFiles.isNotEmpty ? allLibraryFiles : filePaths);
    final hasAnyPinned = filePaths.any(pinnedSet.contains);
    final effectivePinnedOnly = query.isEmpty && pinnedOnly && hasAnyPinned;
    final orderedFiles = [
      for (final p in stows.pinnedNotes.value)
        if (sourcePool.contains(p)) p,
      if (!effectivePinnedOnly)
        for (final p in sourcePool)
          if (!pinnedSet.contains(p)) p,
    ];
    final visibleFiles = query.isEmpty
        ? orderedFiles
        : orderedFiles.where((p) => p.toLowerCase().contains(query)).toList();
    final hasOverflowRecent =
        query.isEmpty && visibleFiles.length > _maxHomeRecentFiles;
    final displayFiles = hasOverflowRecent
        ? visibleFiles.take(_maxHomeRecentFiles).toList(growable: false)
        : visibleFiles;

    final hasSelection = selectedFiles.value.isNotEmpty;
    final showHeroSection =
        !failed && query.isEmpty && !effectivePinnedOnly && displayFiles.isNotEmpty;
    final heroFile = showHeroSection ? displayFiles.first : null;
    final sideRecentFiles = showHeroSection
        ? displayFiles.skip(1).take(3).toList(growable: false)
        : const <String>[];
    final shelfFiles = showHeroSection
        ? displayFiles.skip(4).toList(growable: false)
        : displayFiles;

    final now = DateTime.now();
    const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final dateCaption =
        '${now.month}月${now.day}日 · ${weekdays[(now.weekday - 1).clamp(0, 6)]}';

    return PopScope(
      canPop: !hasSelection,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && selectedFiles.value.isNotEmpty) {
          selectedFiles.value = [];
        }
      },
      child: Scaffold(
        body: GestureDetector(
          behavior: .opaque,
          onTap: () {
            if (selectedFiles.value.isNotEmpty) {
              selectedFiles.value = [];
            }
          },
          child: CustomScrollView(
            slivers: [
              SliverAppBar(
                toolbarHeight: 74,
                pinned: true,
                floating: false,
                scrolledUnderElevation: 0,
                backgroundColor: theme.scaffoldBackgroundColor,
                titleSpacing: isWide ? 24 : 16,
                title: Row(
                  children: [
                    Flexible(
                      child: Column(
                        mainAxisSize: .min,
                        crossAxisAlignment: .start,
                        children: [
                          Text(
                            dateCaption,
                            maxLines: 1,
                            overflow: .ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: .w500,
                              letterSpacing: 0.2,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            mainAxisSize: .min,
                            children: [
                              Flexible(
                                child: Text(
                                  t.home.titles.home,
                                  maxLines: 1,
                                  overflow: .ellipsis,
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: .w600,
                                    letterSpacing: -0.4,
                                    height: 1.15,
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                              ),
                              if (visibleFiles.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: colorScheme.surfaceContainerHigh,
                                    borderRadius: const .all(.circular(8)),
                                  ),
                                  child: Padding(
                                    padding: const .symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    child: Text(
                                      '${visibleFiles.length} 份',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: .w500,
                                        color: colorScheme.onSurfaceVariant,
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
                    if (isWide) ...[
                      const SizedBox(width: 20),
                      Expanded(
                        child: Align(
                          alignment: .centerLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 320),
                            child: Container(
                              height: 38,
                              decoration: BoxDecoration(
                                color: colorScheme.surface,
                                borderRadius: const .all(
                                  .circular(kSaberCardRadius),
                                ),
                                border: Border.all(
                                  color: colorScheme.outlineVariant.withValues(
                                    alpha: isDark ? 0.55 : 0.65,
                                  ),
                                  width: 0.75,
                                ),
                                boxShadow: isDark ? null : kSaberSoftShadow,
                              ),
                              child: Center(
                                child: TextField(
                                  controller: searchController,
                                  textAlignVertical: .center,
                                  maxLines: 1,
                                  onTap: () {
                                    if (allLibraryFiles.isEmpty) {
                                      _refreshAllLibraryFiles();
                                    }
                                  },
                                  onChanged: (_) {
                                    if (allLibraryFiles.isEmpty) {
                                      _refreshAllLibraryFiles();
                                    }
                                    setState(() {});
                                  },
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
                                      size: 17,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                    prefixIconConstraints: const BoxConstraints(
                                      minWidth: 36,
                                      minHeight: 38,
                                    ),
                                    suffixIconConstraints: const BoxConstraints(
                                      minWidth: 34,
                                      minHeight: 38,
                                    ),
                                    hintText: '搜索笔记…',
                                    hintStyle: TextStyle(
                                      fontSize: 13.5,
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
                                              size: 15,
                                            ),
                                            onPressed: () => setState(
                                              searchController.clear,
                                            ),
                                          ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                actions: [
                  if (showTopInlineActions) ...[
                    _HeaderActionCapsule(
                      key: const ValueKey('home-create-note'),
                      icon: Icons.edit_note_rounded,
                      label: '新建笔记',
                      filled: true,
                      onTap: () => GoRouter.maybeOf(context)?.push(
                        RoutePaths.edit,
                      ),
                    ),
                    const SizedBox(width: 8),
                    _HeaderActionCapsule(
                      key: const ValueKey('home-import-note'),
                      icon: Icons.file_upload_outlined,
                      label: '导入 PDF',
                      filled: false,
                      onTap: () => NewNoteButton.importNotes(context),
                    ),
                    const SizedBox(width: 4),
                  ],
                  if (!isWide)
                    IconButton(
                      tooltip: searching ? '关闭搜索' : '全库搜索笔记',
                      icon: Icon(
                        searching
                            ? Icons.search_off_outlined
                            : Icons.search_outlined,
                      ),
                      onPressed: () {
                        final next = !searching;
                        setState(() {
                          searching = next;
                          if (!next) searchController.clear();
                        });
                        if (next) _refreshAllLibraryFiles();
                      },
                    ),
                  const HomeLayoutButton(),
                  SizedBox(width: isWide ? 16 : 8),
                ],
              ),
              if (!isWide && searching)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const .fromLTRB(16, 8, 16, 6),
                    child: TextField(
                      controller: searchController,
                      autofocus: true,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        isDense: true,
                        prefixIcon: const Icon(Icons.search, size: 18),
                        hintText: '全库搜索笔记名称或文件夹…',
                        border: const OutlineInputBorder(
                          borderRadius: .all(.circular(16)),
                        ),
                        suffixIcon: searchController.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () =>
                                    setState(searchController.clear),
                              ),
                      ),
                    ),
                  ),
                ),
              if (!showTopInlineActions && query.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      isWide ? 24 : 16,
                      4,
                      isWide ? 24 : 16,
                      6,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _HeaderActionCapsule(
                            key: const ValueKey('home-create-note'),
                            icon: Icons.edit_note_rounded,
                            label: '新建笔记',
                            filled: true,
                            expandWidth: true,
                            onTap: () => GoRouter.maybeOf(context)?.push(
                              RoutePaths.edit,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _HeaderActionCapsule(
                            key: const ValueKey('home-import-note'),
                            icon: Icons.file_upload_outlined,
                            label: '导入 PDF',
                            filled: false,
                            expandWidth: true,
                            onTap: () => NewNoteButton.importNotes(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (query.isEmpty) ...[
                if (showHeroSection && heroFile != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        isWide ? 24 : 16,
                        8,
                        isWide ? 24 : 16,
                        6,
                      ),
                      child: _HeroAndRecentDeck(
                        heroPath: heroFile,
                        sidePaths: sideRecentFiles,
                        wideSplit: contentWidth >= 700,
                        onOpenNote: _openNote,
                        onQuickMove: _openQuickMove,
                      ),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      isWide ? 24 : 16,
                      6,
                      isWide ? 24 : 16,
                      6,
                    ),
                    child: _TodayReviewStrip(
                      key: const ValueKey('home-open-study'),
                      onStartReview: _openStudyReview,
                    ),
                  ),
                ),
                if (topFolders.isNotEmpty || !failed)
                  SliverToBoxAdapter(
                    child: _SubjectCardGrid(
                      key: const ValueKey('home-subject-shelf'),
                      folders: topFolders,
                      folderCounts: topFolderCounts,
                      contentWidth: contentWidth,
                      horizontalPadding: isWide ? 24 : 16,
                      expanded: showAllSubjects,
                      onToggleExpand: () =>
                          setState(() => showAllSubjects = !showAllSubjects),
                      onOpenAll: () => GoRouter.maybeOf(context)?.go(
                        HomeRoutes.browseFilePath('/'),
                      ),
                      onOpenFolder: (folder) => GoRouter.maybeOf(context)?.go(
                        HomeRoutes.browseFilePath('/$folder'),
                      ),
                      onCreateSubject: _promptCreateSubjectFolder,
                    ),
                  ),
              ] else
                const SliverToBoxAdapter(child: SizedBox(height: 6)),
              if ((!failed &&
                      (shelfFiles.isNotEmpty ||
                          hasAnyPinned ||
                          effectivePinnedOnly)) ||
                  query.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    key: const ValueKey('home-recent-section'),
                    padding: EdgeInsets.fromLTRB(
                      isWide ? 24 : 16,
                      14,
                      isWide ? 24 : 16,
                      4,
                    ),
                    child: Row(
                      crossAxisAlignment: .center,
                      children: [
                        Text(
                          query.isNotEmpty
                              ? '搜索结果'
                              : (effectivePinnedOnly ? '已置顶笔记' : '更多最近笔记'),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: .w600,
                            letterSpacing: -0.2,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Wrap(
                            alignment: .end,
                            crossAxisAlignment: .center,
                            spacing: 10,
                            runSpacing: 6,
                            children: [
                              if (query.isEmpty && !failed && hasAnyPinned)
                                SegmentedButton<bool>(
                                  showSelectedIcon: false,
                                  style: const ButtonStyle(
                                    visualDensity: .compact,
                                    tapTargetSize: .shrinkWrap,
                                  ),
                                  segments: const [
                                    ButtonSegment(
                                      value: false,
                                      label: Text('全部'),
                                    ),
                                    ButtonSegment(
                                      value: true,
                                      label: Text('已置顶'),
                                    ),
                                  ],
                                  selected: {effectivePinnedOnly},
                                  onSelectionChanged: (s) =>
                                      setState(() => pinnedOnly = s.first),
                                ),
                              if (hasOverflowRecent || showHeroSection)
                                _SectionLinkButton(
                                  label: '全部笔记 ›',
                                  onTap: () => GoRouter.maybeOf(context)?.go(
                                    HomeRoutes.browseFilePath('/'),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (failed && query.isEmpty) ...[
                const SliverSafeArea(
                  sliver: SliverToBoxAdapter(child: Welcome()),
                ),
              ] else if (displayFiles.isEmpty && query.isNotEmpty) ...[
                const SliverSafeArea(
                  sliver: SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: Text('未找到匹配的笔记')),
                    ),
                  ),
                ),
              ] else if (shelfFiles.isNotEmpty) ...[
                SliverSafeArea(
                  top: false,
                  minimum: const .only(bottom: 36),
                  sliver: MasonryFiles(
                    crossAxisCount: crossAxisCount,
                    files: shelfFiles,
                    selectedFiles: selectedFiles,
                    onQuickMove: _openQuickMove,
                  ),
                ),
              ] else ...[
                const SliverToBoxAdapter(child: SizedBox(height: 28)),
              ],
            ],
          ),
        ),
        bottomNavigationBar: hasSelection
            ? NoteSelectionBar(
                selectedFiles: selectedFiles.value,
                allVisibleFiles: shelfFiles,
                onCancel: () => selectedFiles.value = [],
                onTogglePin: _togglePinSelected,
                onToggleSelectAll: () {
                  final visibleSet = shelfFiles.toSet();
                  final allSelected =
                      visibleSet.isNotEmpty &&
                      visibleSet.every(selectedFiles.value.contains);
                  selectedFiles.value = allSelected
                      ? []
                      : List<String>.from(shelfFiles);
                },
              )
            : null,
      ),
    );
  }
}

/// Restrained top-bar action capsule so New Note & Import PDF stay 1-tap
/// accessible without duplicating a bottom-right FAB or competing with the Hero CTA.
class _HeaderActionCapsule extends StatelessWidget {
  const new({
    super.key,
    required this.icon,
    required this.label,
    required this.filled,
    required this.onTap,
    this.expandWidth = false,
  });

  final IconData icon;
  final String label;
  final bool filled;
  final VoidCallback onTap;
  final bool expandWidth;

  @override
  Widget build(BuildContext context) {
    final cs = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;
    final bg = filled
        ? (isDark ? const Color(0xFF2D313A) : const Color(0xFF2B2926))
        : cs.surface;
    final fg = filled
        ? (isDark ? SaberTheme.darkInk : const Color(0xFFFBF9F4))
        : cs.onSurface;

    return TactilePress(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const .all(.circular(11)),
          border: filled
              ? null
              : Border.all(
                  color: cs.outlineVariant.withValues(
                    alpha: isDark ? 0.65 : 0.85,
                  ),
                  width: 0.8,
                ),
          boxShadow: (isDark || filled) ? null : kSaberSoftShadow,
        ),
        child: Material(
          type: .transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: const .all(.circular(11)),
            child: Padding(
              padding: const .symmetric(horizontal: 13, vertical: 8),
              child: Row(
                mainAxisSize: expandWidth ? .max : .min,
                mainAxisAlignment: .center,
                children: [
                  Icon(icon, size: 17, color: fg),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: filled ? .w600 : .w500,
                        color: fg,
                      ),
                    ),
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

/// Top focal section: "Continue Studying" Hero Card on the left paired with up
/// to 3 compact recent notes on the right (stacks cleanly in portrait/narrow split).
class _HeroAndRecentDeck extends StatelessWidget {
  const new({
    required this.heroPath,
    required this.sidePaths,
    required this.wideSplit,
    required this.onOpenNote,
    required this.onQuickMove,
  });

  final String heroPath;
  final List<String> sidePaths;
  final bool wideSplit;
  final ValueChanged<String> onOpenNote;
  final ValueChanged<String> onQuickMove;

  @override
  Widget build(BuildContext context) {
    final hero = _ContinueStudyHeroCard(
      key: const ValueKey('home-hero-card'),
      filePath: heroPath,
      onTap: () => onOpenNote(heroPath),
    );

    if (sidePaths.isEmpty) {
      return hero;
    }

    if (!wideSplit) {
      return Column(
        crossAxisAlignment: .stretch,
        children: [
          hero,
          const SizedBox(height: 10),
          for (var i = 0; i < sidePaths.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            _CompactRecentNoteTile(
              filePath: sidePaths[i],
              onTap: () => onOpenNote(sidePaths[i]),
              onQuickMove: () => onQuickMove(sidePaths[i]),
            ),
          ],
        ],
      );
    }

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: .stretch,
        children: [
          Expanded(flex: 12, child: hero),
          const SizedBox(width: 12),
          Expanded(
            flex: 9,
            child: Column(
              mainAxisAlignment: .spaceBetween,
              children: [
                for (var i = 0; i < sidePaths.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  Expanded(
                    child: _CompactRecentNoteTile(
                      filePath: sidePaths[i],
                      onTap: () => onOpenNote(sidePaths[i]),
                      onQuickMove: () => onQuickMove(sidePaths[i]),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ContinueStudyHeroCard extends StatelessWidget {
  const new({
    super.key,
    required this.filePath,
    required this.onTap,
  });

  final String filePath;
  final VoidCallback onTap;

  static String _titleOf(String path) {
    final idx = path.lastIndexOf('/');
    final raw = idx >= 0 ? path.substring(idx + 1) : path;
    return raw.isEmpty ? '未命名笔记' : raw;
  }

  static String? _subjectOf(String path) {
    final parent = StudentFolderStyle.parentFolderOf(path);
    if (parent.isEmpty) return null;
    final parts = parent.substring(1).split('/');
    return parts.first;
  }

  @override
  Widget build(BuildContext context) {
    final cs = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;
    // Light mode: warm charcoal-umber (#22201D); Dark mode: inverted warm parchment (#EAE3D5).
    final cardBg = isDark ? const Color(0xFFEAE3D5) : const Color(0xFF22201D);
    final titleColor = isDark
        ? const Color(0xFF1C1A17)
        : const Color(0xFFF7F4EC);
    final mutedColor = isDark
        ? const Color(0xFF5C564D)
        : const Color(0xFFB7B0A4);
    const accentAmber = Color(0xFFD4843E);

    final title = _titleOf(filePath);
    final subject = _subjectOf(filePath);
    final subjectDot = subject != null
        ? StudentFolderStyle.dotColorFor('/$subject', accentAmber)
        : accentAmber;
    final progress = NoteProgressStore.of(filePath);
    final modifiedAt = PreviewCard.readModifiedTime(filePath);
    final dateText = PreviewCard.formatSubtitle('/$title', modifiedAt);

    return TactilePress(
      pressedScale: 0.988,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: const .all(.circular(18)),
          boxShadow: isDark ? null : kSaberBookShadow,
        ),
        child: ClipRRect(
          borderRadius: const .all(.circular(18)),
          child: Stack(
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _SubtlePaperGrainPainter(
                        seed: 17,
                        dotColor: titleColor.withValues(alpha: 0.035),
                      ),
                    ),
                  ),
                ),
              ),
              Material(
                type: .transparency,
                child: InkWell(
                  onTap: onTap,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final showTiltedSheet = constraints.maxWidth >= 330;
                      return ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 198),
                        child: Stack(
                          children: [
                            if (showTiltedSheet)
                              Positioned(
                                right: 14,
                                bottom: -16,
                                width: (constraints.maxWidth * 0.35).clamp(
                                  118.0,
                                  168.0,
                                ),
                                height: 174,
                                child: IgnorePointer(
                                  child: _TiltedNotePreviewSheet(
                                    filePath: filePath,
                                    title: title,
                                    subject: subject,
                                    invertThumbnail: false,
                                  ),
                                ),
                              ),
                            Padding(
                              padding: EdgeInsets.fromLTRB(
                                22,
                                18,
                                showTiltedSheet
                                    ? (constraints.maxWidth * 0.39).clamp(
                                        136.0,
                                        188.0,
                                      )
                                    : 22,
                                18,
                              ),
                              child: Column(
                                crossAxisAlignment: .start,
                                mainAxisAlignment: .spaceBetween,
                                children: [
                                  Column(
                                    crossAxisAlignment: .start,
                                    children: [
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        crossAxisAlignment: .center,
                                        children: [
                                          Text(
                                            '继续上次学习',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: .w500,
                                              letterSpacing: 0.3,
                                              color: mutedColor,
                                            ),
                                          ),
                                          if (subject != null)
                                            DecoratedBox(
                                              decoration: BoxDecoration(
                                                color: titleColor.withValues(
                                                  alpha: 0.09,
                                                ),
                                                borderRadius: const .all(
                                                  .circular(6),
                                                ),
                                              ),
                                              child: Padding(
                                                padding: const .symmetric(
                                                  horizontal: 7,
                                                  vertical: 2,
                                                ),
                                                child: Row(
                                                  mainAxisSize: .min,
                                                  children: [
                                                    Container(
                                                      width: 6,
                                                      height: 6,
                                                      decoration: BoxDecoration(
                                                        color: subjectDot,
                                                        shape: .circle,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 5),
                                                    Text(
                                                      subject,
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight: .w600,
                                                        color: titleColor
                                                            .withValues(
                                                              alpha: 0.88,
                                                            ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        title,
                                        maxLines: 2,
                                        overflow: .ellipsis,
                                        style: TextStyle(
                                          fontSize: 22,
                                          fontWeight: .w700,
                                          height: 1.22,
                                          letterSpacing: -0.4,
                                          color: titleColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 14),
                                  Row(
                                    children: [
                                      SizedBox(
                                        width: 30,
                                        height: 30,
                                        child: CustomPaint(
                                          painter: _ProgressRingPainter(
                                            progress: progress?.fraction ?? 0.0,
                                            hasProgress: progress != null,
                                            trackColor: titleColor.withValues(
                                              alpha: 0.16,
                                            ),
                                            activeColor: accentAmber,
                                          ),
                                          child: progress == null
                                              ? const Icon(
                                                  Icons.menu_book_rounded,
                                                  size: 14,
                                                  color: accentAmber,
                                                )
                                              : null,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: .start,
                                          children: [
                                            Text(
                                              progress != null
                                                  ? '上次看到第 ${progress.displayPage} / ${progress.totalPages} 页'
                                                  : '上次编辑 · $dateText',
                                              maxLines: 1,
                                              overflow: .ellipsis,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: .w600,
                                                color: titleColor.withValues(
                                                  alpha: 0.92,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 1),
                                            Text(
                                              progress != null
                                                  ? '已完成 ${progress.percent}% · $dateText'
                                                  : (PreviewCard.isPinned(
                                                          filePath,
                                                        )
                                                        ? '已置顶 · 轻点继续批注'
                                                        : '轻点接着上次位置继续'),
                                              maxLines: 1,
                                              overflow: .ellipsis,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: mutedColor,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 14),
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? cs.primary
                                          : accentAmber,
                                      borderRadius: const .all(.circular(20)),
                                    ),
                                    child: Padding(
                                      padding: const .symmetric(
                                        horizontal: 15,
                                        vertical: 7.5,
                                      ),
                                      child: Row(
                                        mainAxisSize: .min,
                                        children: [
                                          Text(
                                            '继续学习',
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: .w700,
                                              color: isDark
                                                  ? cs.onPrimary
                                                  : const Color(0xFFFFFDF9),
                                            ),
                                          ),
                                          const SizedBox(width: 5),
                                          Icon(
                                            Icons.arrow_forward_rounded,
                                            size: 14,
                                            color: isDark
                                                ? cs.onPrimary
                                                : const Color(0xFFFFFDF9),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Stacked tilted note page thumbnail cropped at bottom-right of the Hero Card.
/// Uses the real `.sbn2.p` cover image when available, or a layered notebook
/// page preview with ruled lines & diagram strokes when no thumbnail exists yet.
class _TiltedNotePreviewSheet extends StatelessWidget {
  const new({
    required this.filePath,
    required this.title,
    required this.subject,
    required this.invertThumbnail,
  });

  final String filePath;
  final String title;
  final String? subject;
  final bool invertThumbnail;

  ImageProvider? _resolveCoverImage() {
    try {
      final imageFile = FileManager.getFile('$filePath${Editor.extension}.p');
      if (!imageFile.existsSync()) return null;
      if (isThisATest) {
        return MemoryImage(imageFile.readAsBytesSync());
      }
      return FileImage(imageFile);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cover = _resolveCoverImage();
    const sheetAmberBorder = Color(0xFFD4843E);

    return Stack(
      clipBehavior: .none,
      children: [
        // Back stacked sheet for realistic lecture-handout depth
        Positioned.fill(
          left: 8,
          top: 6,
          child: Transform.rotate(
            angle: -0.04,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFFEAE5DA).withValues(alpha: 0.55),
                borderRadius: const .all(.circular(11)),
              ),
            ),
          ),
        ),
        // Front tilted note page
        Transform.rotate(
          angle: -0.095,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFFFBF9F3),
              borderRadius: const .all(.circular(11)),
              border: Border.all(
                color: sheetAmberBorder.withValues(alpha: 0.65),
                width: 1.4,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.26),
                  blurRadius: 18,
                  offset: const Offset(-4, 6),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: const .all(.circular(9.6)),
              child: cover != null
                  ? InvertWidget(
                      invert: invertThumbnail,
                      child: Image(
                        image: cover,
                        fit: .cover,
                        alignment: .topCenter,
                        errorBuilder: (_, _, _) => _RealisticSheetSketch(
                          title: title,
                          subject: subject,
                        ),
                      ),
                    )
                  : _RealisticSheetSketch(title: title, subject: subject),
            ),
          ),
        ),
      ],
    );
  }
}

class _RealisticSheetSketch extends StatelessWidget {
  const new({required this.title, required this.subject});

  final String title;
  final String? subject;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _RealisticSheetSketchPainter(subject: subject ?? title),
      child: const SizedBox.expand(),
    );
  }
}

class _RealisticSheetSketchPainter extends CustomPainter {
  const new({required this.subject});

  final String subject;

  @override
  void paint(Canvas canvas, Size size) {
    // Amber header highlight rule
    final headerRule = Paint()
      ..color = const Color(0xFFD4843E).withValues(alpha: 0.45)
      ..strokeWidth = 2.0
      ..strokeCap = .round;
    canvas.drawLine(
      const Offset(14, 16),
      Offset(size.width * 0.62, 16),
      headerRule,
    );

    // Subtle paper dot/line ruling
    final rulePaint = Paint()
      ..color = const Color(0xFF1C1B19).withValues(alpha: 0.07)
      ..strokeWidth = 0.8;
    for (var y = 30.0; y < size.height - 12; y += 15.0) {
      canvas.drawLine(Offset(14, y), Offset(size.width - 14, y), rulePaint);
    }

    // Faux handwritten ink lines + subject mini schematic (never face-like)
    final inkPaint = Paint()
      ..color = const Color(0xFF2B2926).withValues(alpha: 0.52)
      ..style = .stroke
      ..strokeWidth = 1.35
      ..strokeCap = .round
      ..strokeJoin = .round;

    canvas.drawLine(
      const Offset(14, 30),
      Offset(size.width * 0.78, 30),
      inkPaint,
    );
    canvas.drawLine(
      const Offset(14, 45),
      Offset(size.width * 0.54, 45),
      inkPaint,
    );

    // Clean technical diagram box below text skeleton
    const diagramTop = 64.0;
    const left = 18.0;
    final right = size.width - 20.0;
    const midY = diagramTop + 26.0;
    if (right - left > 44) {
      final path = Path()
        ..moveTo(left, midY)
        ..lineTo(left + 14, midY)
        ..lineTo(left + 18, midY - 6)
        ..lineTo(left + 24, midY + 6)
        ..lineTo(left + 30, midY - 6)
        ..lineTo(left + 36, midY + 6)
        ..lineTo(left + 40, midY)
        ..lineTo(right, midY)
        ..lineTo(right, midY + 24)
        ..lineTo(left, midY + 24)
        ..close();
      canvas.drawPath(path, inkPaint);

      final accentPaint = Paint()
        ..color = const Color(0xFFD4843E).withValues(alpha: 0.65)
        ..style = .stroke
        ..strokeWidth = 1.3;
      canvas.drawCircle(Offset(right - 14, midY), 4.5, accentPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _RealisticSheetSketchPainter oldDelegate) =>
      oldDelegate.subject != subject;
}

class _ProgressRingPainter extends CustomPainter {
  const new({
    required this.progress,
    required this.hasProgress,
    required this.trackColor,
    required this.activeColor,
  });

  final double progress;
  final bool hasProgress;
  final Color trackColor;
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - 3.2) / 2;
    final trackPaint = Paint()
      ..color = trackColor
      ..style = .stroke
      ..strokeWidth = 2.6;
    canvas.drawCircle(center, radius, trackPaint);

    if (!hasProgress || progress <= 0) return;
    final activePaint = Paint()
      ..color = activeColor
      ..style = .stroke
      ..strokeWidth = 2.8
      ..strokeCap = .round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress.clamp(0.04, 1.0),
      false,
      activePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ProgressRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.hasProgress != hasProgress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.activeColor != activeColor;
}

/// Compact horizontal note card for the 2nd–4th recent items beside the Hero Card.
/// Pairs a 4:5 mini page thumbnail + subject accent stripe + page progress & date.
class _CompactRecentNoteTile extends StatelessWidget {
  const new({
    required this.filePath,
    required this.onTap,
    required this.onQuickMove,
  });

  final String filePath;
  final VoidCallback onTap;
  final VoidCallback onQuickMove;

  static IconData _fileTypeIconFor(String title) {
    final lower = title.toLowerCase();
    if (lower.contains('卷') ||
        lower.contains('题') ||
        lower.contains('作业') ||
        lower.contains('exam')) {
      return Icons.assignment_outlined;
    }
    if (lower.contains('版') ||
        lower.contains('教材') ||
        lower.contains('讲义') ||
        lower.contains('pdf')) {
      return Icons.picture_as_pdf_outlined;
    }
    return Icons.description_outlined;
  }

  ImageProvider? _resolveMiniThumb() {
    try {
      final f = FileManager.getFile('$filePath${Editor.extension}.p');
      if (!f.existsSync()) return null;
      return isThisATest ? MemoryImage(f.readAsBytesSync()) : FileImage(f);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;
    final idx = filePath.lastIndexOf('/');
    final title = idx >= 0 ? filePath.substring(idx + 1) : filePath;
    final parentFolder = StudentFolderStyle.parentFolderOf(filePath);
    final accentColor = parentFolder.isNotEmpty
        ? StudentFolderStyle.dotColorFor(parentFolder, cs.primary)
        : cs.primary;
    final modified = PreviewCard.readModifiedTime(filePath);
    final baseSubtitle = PreviewCard.formatSubtitle(filePath, modified);
    final progress = NoteProgressStore.of(filePath);
    final subtitle = progress != null
        ? 'P.${progress.displayPage}/${progress.totalPages} · $baseSubtitle'
        : baseSubtitle;
    final pinned = PreviewCard.isPinned(filePath);
    final miniThumb = _resolveMiniThumb();

    return TactilePress(
      pressedScale: 0.985,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: const .all(.circular(13)),
          border: Border.all(
            color: cs.outlineVariant.withValues(alpha: isDark ? 0.55 : 0.65),
            width: 0.75,
          ),
          boxShadow: isDark ? null : kSaberSoftShadow,
        ),
        child: Material(
          type: .transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: const .all(.circular(13)),
            child: Padding(
              padding: const .symmetric(horizontal: 11, vertical: 8),
              child: Row(
                children: [
                  // Miniature 4:5 page thumbnail with left subject accent bar
                  Container(
                    width: 34,
                    height: 42,
                    decoration: BoxDecoration(
                      color: Color.alphaBlend(
                        accentColor.withValues(alpha: isDark ? 0.22 : 0.11),
                        cs.surfaceContainerLow,
                      ),
                      borderRadius: const .all(.circular(8)),
                      border: Border(
                        left: BorderSide(color: accentColor, width: 3),
                      ),
                    ),
                    clipBehavior: .antiAlias,
                    child: miniThumb != null
                        ? Image(
                            image: miniThumb,
                            fit: .cover,
                            alignment: .topCenter,
                            errorBuilder: (_, _, _) => Icon(
                              _fileTypeIconFor(title),
                              size: 17,
                              color: accentColor,
                            ),
                          )
                        : Icon(
                            _fileTypeIconFor(title),
                            size: 17,
                            color: accentColor,
                          ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      mainAxisSize: .min,
                      crossAxisAlignment: .start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: .ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: .w600,
                                  color: cs.onSurface,
                                ),
                              ),
                            ),
                            if (pinned)
                              Padding(
                                padding: const .only(left: 4),
                                child: Icon(
                                  Icons.push_pin_rounded,
                                  size: 13,
                                  color: cs.primary,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: '更多操作',
                    padding: .zero,
                    constraints: const BoxConstraints(minWidth: 132),
                    icon: Icon(
                      Icons.more_horiz_rounded,
                      size: 17,
                      color: cs.onSurfaceVariant,
                    ),
                    onSelected: (action) {
                      if (action == 'pin') {
                        PreviewCard.togglePin(filePath);
                      } else if (action == 'move') {
                        onQuickMove();
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'pin',
                        child: Text(pinned ? '取消置顶' : '置顶笔记'),
                      ),
                      const PopupMenuItem(
                        value: 'move',
                        child: Text('移动到学科…'),
                      ),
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

/// Dual-source Today's Review Strip wired live to `StudyReviewStore.pendingCount`
/// and `VocabStore.dueCount`, eliminating duplicate Study buttons in the header.
class _TodayReviewStrip extends StatelessWidget {
  const new({super.key, required this.onStartReview});

  final void Function({required bool preferVocab}) onStartReview;

  static String _buildSummary(int mistakes, int vocab) {
    if (mistakes > 0 && vocab > 0) {
      return '今日待复习 · $mistakes 道错题，$vocab 个生词';
    }
    if (mistakes > 0) {
      return '今日待复习 · $mistakes 道错题待复盘';
    }
    if (vocab > 0) {
      return '今日待复习 · $vocab 个生词待巩固';
    }
    return '错题与生词本 · 今日待复习已清空';
  }

  @override
  Widget build(BuildContext context) {
    final cs = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;

    return ValueListenableBuilder<int>(
      valueListenable: StudyReviewStore.pendingCount,
      builder: (context, pendingMistakes, _) => ValueListenableBuilder<int>(
        valueListenable: VocabStore.dueCount,
        builder: (context, dueVocab, _) {
          final hasDue = pendingMistakes > 0 || dueVocab > 0;
          final preferVocab = pendingMistakes == 0 && dueVocab > 0;
          final summary = _buildSummary(pendingMistakes, dueVocab);
          const indicatorAmber = Color(0xFFD97706);

          return TactilePress(
            pressedScale: 0.992,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: cs.surface,
                borderRadius: const .all(.circular(14)),
                border: Border.all(
                  color: hasDue
                      ? indicatorAmber.withValues(alpha: isDark ? 0.35 : 0.28)
                      : cs.outlineVariant.withValues(
                          alpha: isDark ? 0.55 : 0.65,
                        ),
                  width: 0.85,
                ),
                boxShadow: isDark ? null : kSaberSoftShadow,
              ),
              child: Material(
                type: .transparency,
                child: InkWell(
                  onTap: () => onStartReview(preferVocab: preferVocab),
                  borderRadius: const .all(.circular(14)),
                  child: Padding(
                    padding: const .symmetric(horizontal: 14, vertical: 10),
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: hasDue
                                ? indicatorAmber
                                : const Color(0xFF15803D).withValues(
                                    alpha: 0.75,
                                  ),
                            shape: .circle,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            summary,
                            maxLines: 1,
                            overflow: .ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: hasDue ? .w600 : .w500,
                              color: hasDue
                                  ? cs.onSurface
                                  : cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: hasDue
                                ? (isDark
                                      ? cs.surfaceContainerHighest
                                      : const Color(0xFF2B2926))
                                : cs.surfaceContainerHigh,
                            borderRadius: const .all(.circular(18)),
                          ),
                          child: Padding(
                            padding: const .symmetric(
                              horizontal: 12,
                              vertical: 5.5,
                            ),
                            child: Text(
                              hasDue ? '开始复习' : '打开 ›',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: .w600,
                                color: hasDue
                                    ? (isDark
                                          ? cs.onSurface
                                          : const Color(0xFFFBF9F4))
                                    : cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Scalable Tinted-Paper Subject Cards: 3–4 columns in landscape, 2 columns in
/// portrait (avoiding 3-column text squeeze), with low-glare stationery colors,
/// subtle subject line-art watermark, and an inline `+ 新建学科` card.
class _SubjectCardGrid extends StatelessWidget {
  const new({
    super.key,
    required this.folders,
    required this.folderCounts,
    required this.contentWidth,
    required this.horizontalPadding,
    required this.expanded,
    required this.onToggleExpand,
    required this.onOpenAll,
    required this.onOpenFolder,
    required this.onCreateSubject,
  });

  final List<String> folders;
  final Map<String, int> folderCounts;
  final double contentWidth;
  final double horizontalPadding;
  final bool expanded;
  final VoidCallback onToggleExpand;
  final VoidCallback onOpenAll;
  final ValueChanged<String> onOpenFolder;
  final VoidCallback onCreateSubject;

  @override
  Widget build(BuildContext context) {
    final cs = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;
    final columns = contentWidth >= 940
        ? 4
        : (contentWidth >= 680 ? 3 : 2);
    final maxCollapsedFolders = columns == 4 ? 7 : (columns == 3 ? 5 : 3);
    final hasMore = folders.length > maxCollapsedFolders;
    final visibleFolders = (!expanded && hasMore)
        ? folders.take(maxCollapsedFolders).toList(growable: false)
        : folders;

    final totalTiles = visibleFolders.length + 1; // +1 for "+ 新建学科"
    const spacing = 10.0;
    final availWidth = math.max(
      240.0,
      contentWidth - horizontalPadding * 2,
    );
    final tileWidth =
        (availWidth - spacing * (columns - 1)) / columns;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        8,
        horizontalPadding,
        4,
      ),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Row(
            children: [
              Text(
                '我的学科',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: .w600,
                  color: cs.onSurface,
                ),
              ),
              if (folders.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  '${folders.length}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: .w500,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
              const Spacer(),
              if (hasMore)
                _SectionLinkButton(
                  label: expanded ? '收起' : '展开全部 (${folders.length})',
                  onTap: onToggleExpand,
                ),
              _SectionLinkButton(label: '管理全部 ›', onTap: onOpenAll),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: spacing,
            runSpacing: spacing,
            children: [
              for (var i = 0; i < totalTiles; i++)
                SizedBox(
                  width: tileWidth,
                  child: i < visibleFolders.length
                      ? _TintedPaperSubjectCard(
                          name: visibleFolders[i],
                          accent: StudentFolderStyle.dotColorFor(
                            '/${visibleFolders[i]}',
                            StudentFolderStyle
                                .palette[i % StudentFolderStyle.palette.length]
                                .color,
                          ),
                          count: folderCounts[visibleFolders[i]] ?? 0,
                          isDark: isDark,
                          onTap: () => onOpenFolder(visibleFolders[i]),
                        )
                      : _CreateSubjectCard(
                          isDark: isDark,
                          onTap: onCreateSubject,
                        ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TintedPaperSubjectCard extends StatelessWidget {
  const new({
    required this.name,
    required this.accent,
    required this.count,
    required this.isDark,
    required this.onTap,
  });

  final String name;
  final Color accent;
  final int count;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = ColorScheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final cardSurface = Color.alphaBlend(
      accent.withValues(alpha: isDark ? 0.19 : 0.11),
      cs.surface,
    );
    final borderTint = accent.withValues(alpha: isDark ? 0.34 : 0.24);
    final titleColor = isDark
        ? cs.onSurface
        : Color.lerp(const Color(0xFF1C1B19), accent, 0.28)!;

    return TactilePress(
      pressedScale: 0.98,
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        children: [
          Padding(
            padding: const .only(left: 12),
            child: SizedBox(
              width: 30,
              height: 5,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.55 : 0.40),
                  borderRadius: const .vertical(top: .circular(4)),
                ),
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: cardSurface,
              borderRadius: const .all(.circular(14)),
              border: Border.all(color: borderTint, width: 0.85),
              boxShadow: isDark ? null : kSaberSoftShadow,
            ),
            child: ClipRRect(
              borderRadius: const .all(.circular(14)),
              child: Stack(
                children: [
                  Positioned(
                    right: -4,
                    bottom: -6,
                    width: 84,
                    height: 68,
                    child: RepaintBoundary(
                      child: IgnorePointer(
                        child: disableAnimations
                            ? CustomPaint(
                                painter: _SubjectMotifPainter(
                                  subjectName: name,
                                  lineColor: accent.withValues(
                                    alpha: isDark ? 0.22 : 0.16,
                                  ),
                                  progress: 1.0,
                                ),
                              )
                            : TweenAnimationBuilder<double>(
                                tween: Tween(begin: 0.0, end: 1.0),
                                duration: const Duration(milliseconds: 520),
                                curve: Curves.easeOutCubic,
                                builder: (_, value, _) => CustomPaint(
                                  painter: _SubjectMotifPainter(
                                    subjectName: name,
                                    lineColor: accent.withValues(
                                      alpha: isDark ? 0.22 : 0.16,
                                    ),
                                    progress: value,
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ),
                  Material(
                    type: .transparency,
                    child: InkWell(
                      onTap: onTap,
                      child: Padding(
                        padding: const .fromLTRB(14, 12, 12, 12),
                        child: SizedBox(
                          height: 62,
                          child: Column(
                            crossAxisAlignment: .start,
                            mainAxisAlignment: .spaceBetween,
                            children: [
                              Text(
                                name,
                                maxLines: 1,
                                overflow: .ellipsis,
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: .w700,
                                  letterSpacing: -0.2,
                                  color: titleColor,
                                ),
                              ),
                              Row(
                                mainAxisSize: .min,
                                children: [
                                  Text(
                                    '$count 份笔记',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: .w600,
                                      color: accent.withValues(
                                        alpha: isDark ? 0.92 : 0.88,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 3),
                                  Icon(
                                    Icons.arrow_forward_rounded,
                                    size: 12,
                                    color: accent.withValues(
                                      alpha: isDark ? 0.92 : 0.88,
                                    ),
                                  ),
                                ],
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
          ),
        ],
      ),
    );
  }
}

class _CreateSubjectCard extends StatelessWidget {
  const new({required this.isDark, required this.onTap});

  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = ColorScheme.of(context);
    return TactilePress(
      pressedScale: 0.98,
      child: Padding(
        padding: const .only(top: 5),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: cs.surface.withValues(alpha: isDark ? 0.55 : 0.68),
            borderRadius: const .all(.circular(14)),
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: isDark ? 0.65 : 0.85),
              width: 0.9,
            ),
          ),
          child: Material(
            type: .transparency,
            child: InkWell(
              key: const ValueKey('home-create-subject'),
              onTap: onTap,
              borderRadius: const .all(.circular(14)),
              child: Padding(
                padding: const .fromLTRB(14, 12, 12, 12),
                child: SizedBox(
                  height: 62,
                  child: Column(
                    crossAxisAlignment: .start,
                    mainAxisAlignment: .spaceBetween,
                    children: [
                      Icon(
                        Icons.create_new_folder_outlined,
                        size: 20,
                        color: cs.onSurfaceVariant,
                      ),
                      Text(
                        '+ 新建学科',
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: .w600,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws subtle bottom-right subject line art (orbital, vector block, circuit,
/// coordinate curve, four-line ruling, or notebook pages) kept safely away from
/// the top-left subject title.
class _SubjectMotifPainter extends CustomPainter {
  const new({
    required this.subjectName,
    required this.lineColor,
    required this.progress,
  });

  final String subjectName;
  final Color lineColor;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.01) return;
    final paint = Paint()
      ..color = lineColor
      ..style = .stroke
      ..strokeWidth = 1.2
      ..strokeCap = .round
      ..strokeJoin = .round;

    final path = Path();
    final lower = subjectName.toLowerCase();

    if (lower.contains('物理') || lower.contains('光') || lower.contains('phys')) {
      // Atomic orbital ellipses
      canvas.save();
      canvas.translate(size.width * 0.56, size.height * 0.56);
      canvas.rotate(-0.42);
      path.addOval(const Rect.fromLTWH(-28, -11, 56, 22));
      canvas.restore();
      path.addOval(
        Rect.fromCircle(
          center: Offset(size.width * 0.56, size.height * 0.56),
          radius: 15,
        ),
      );
    } else if (lower.contains('力') ||
        lower.contains('机械') ||
        lower.contains('结构') ||
        lower.contains('mech')) {
      // Block with force vectors
      final bx = size.width * 0.42;
      final by = size.height * 0.46;
      path.moveTo(8, by + 18);
      path.lineTo(size.width - 6, by + 18);
      path.addRect(Rect.fromLTWH(bx, by, 20, 18));
      path.moveTo(bx + 10, by);
      path.lineTo(bx + 10, by - 16);
      path.moveTo(bx + 20, by + 9);
      path.lineTo(bx + 36, by + 9);
    } else if (lower.contains('电') ||
        lower.contains('模') ||
        lower.contains('芯') ||
        lower.contains('circuit')) {
      // Circuit resistor + ground branch
      final y = size.height * 0.42;
      path
        ..moveTo(10, y)
        ..lineTo(22, y)
        ..lineTo(26, y - 5)
        ..lineTo(32, y + 5)
        ..lineTo(38, y - 5)
        ..lineTo(44, y + 5)
        ..lineTo(48, y)
        ..lineTo(size.width - 10, y)
        ..lineTo(size.width - 10, y + 22)
        ..lineTo(10, y + 22);
    } else if (lower.contains('数') ||
        lower.contains('微积分') ||
        lower.contains('代数') ||
        lower.contains('math')) {
      // Coordinate axes + smooth wave
      path.moveTo(14, size.height - 10);
      path.lineTo(14, 12);
      path.moveTo(8, size.height - 18);
      path.lineTo(size.width - 8, size.height - 18);
      path.moveTo(14, size.height - 20);
      path.quadraticBezierTo(
        size.width * 0.45,
        14,
        size.width - 10,
        size.height * 0.45,
      );
    } else if (lower.contains('英') ||
        lower.contains('语') ||
        lower.contains('文') ||
        lower.contains('eng')) {
      // Four-line English calligraphy bars
      for (var i = 0; i < 4; i++) {
        final y = 20.0 + i * 10.0;
        path.moveTo(14, y);
        path.lineTo(size.width - 8, y);
      }
    } else {
      // Default stacked archival sheets
      path.addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(20, 18, size.width - 26, size.height - 22),
          const Radius.circular(6),
        ),
      );
      path.moveTo(28, 30);
      path.lineTo(size.width - 16, 30);
      path.moveTo(28, 40);
      path.lineTo(size.width - 22, 40);
    }

    if (progress >= 0.999) {
      canvas.drawPath(path, paint);
      return;
    }

    for (final metric in path.computeMetrics()) {
      final sub = metric.extractPath(0, metric.length * progress);
      canvas.drawPath(sub, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SubjectMotifPainter oldDelegate) =>
      oldDelegate.subjectName != subjectName ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.progress != progress;
}

class _SubtlePaperGrainPainter extends CustomPainter {
  const new({required this.seed, required this.dotColor});

  final int seed;
  final Color dotColor;

  @override
  void paint(Canvas canvas, Size size) {
    final rng = math.Random(seed);
    final paint = Paint()..color = dotColor;
    const count = 90;
    for (var i = 0; i < count; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height;
      final r = 0.5 + rng.nextDouble() * 0.7;
      canvas.drawCircle(Offset(x, y), r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SubtlePaperGrainPainter oldDelegate) =>
      oldDelegate.seed != seed || oldDelegate.dotColor != dotColor;
}

class _SectionLinkButton extends StatelessWidget {
  const new({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Material(
      type: .transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: const .all(.circular(8)),
        child: Padding(
          padding: const .symmetric(horizontal: 6, vertical: 4),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: .w500,
              color: colorScheme.primary,
            ),
          ),
        ),
      ),
    );
  }
}
