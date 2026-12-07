import 'dart:async';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/home_layout_button.dart';
import 'package:saber/components/home/masonry_files.dart';
import 'package:saber/components/home/move_note_button.dart';
import 'package:saber/components/home/new_note_button.dart';
import 'package:saber/components/home/note_selection_bar.dart';
import 'package:saber/components/home/welcome.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/components/theming/tactile_press.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/student_ai/study_review_store.dart';
import 'package:saber/data/student_folder_style.dart';
import 'package:saber/i18n/strings.g.dart';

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
  final searchController = TextEditingController();

  final ValueNotifier<List<String>> selectedFiles = ValueNotifier([]);

  final log = Logger('RecentPage');

  /// Mitigates a bug where files got imported starting with `null/` instead of `/`.
  ///
  /// This caused them to be written to `Documents/Sabernull/...` instead of `Documents/Saber/...`.
  ///
  /// See https://github.com/saber-notes/saber/issues/996
  /// and https://github.com/saber-notes/saber/pull/977.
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

  Future findRecentlyAccessedNotes({bool fromFileListener = false}) async {
    if (!mounted) return;

    if (fromFileListener) {
      // don't refresh if we're not on the home page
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

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == .dark;
    final platform = theme.platform;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isWide = screenWidth >= 640;
    final contentWidth = screenWidth >= 600 ? screenWidth - 80 : screenWidth;
    final crossAxisCount = (contentWidth / 225).floor().clamp(2, 4);
    useListenable(stows.homeLayout);
    useListenable(stows.pinnedNotes);
    useListenable(stows.folderColorsJson);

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
            toolbarHeight: 76,
            pinned: true,
            floating: false,
            scrolledUnderElevation: 0,
            backgroundColor: theme.scaffoldBackgroundColor,
            titleSpacing: 24,
            title: Row(
              children: [
                Flexible(
                  child: Column(
                  mainAxisSize: .min,
                  crossAxisAlignment: .start,
                  children: [
                    Text(
                      dateCaption,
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
                            fontSize: 23,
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
                  const SizedBox(width: 24),
                  Expanded(
                    child: Align(
                      alignment: .centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 380),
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
                                hintText: '搜索笔记或文件夹…',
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
              ],
            ),
            actions: [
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
              const SizedBox(width: 16),
            ],
          ),
          if (!isWide && searching)
            SliverToBoxAdapter(
              child: Padding(
                padding: const .fromLTRB(16, 10, 16, 6),
                child: TextField(
                  controller: searchController,
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search, size: 18),
                    hintText: '全库搜索笔记名称或文件夹（含所有子目录）…',
                    border: const OutlineInputBorder(
                      borderRadius: .all(.circular(20)),
                    ),
                    suffixIcon: searchController.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () => setState(searchController.clear),
                          ),
                  ),
                ),
              ),
            ),
          if (query.isEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const .fromLTRB(24, 8, 24, 8),
                child: Align(
                  alignment: .centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: _QuickWorkspaceStrip(
                      onNewNote: () => GoRouter.maybeOf(context)?.push(
                        RoutePaths.edit,
                      ),
                      onImport: () => NewNoteButton.importNotes(context),
                      onOpenStudyHub: () => GoRouter.maybeOf(context)?.go(
                        HomeRoutes.studyPath(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (topFolders.isNotEmpty)
              SliverToBoxAdapter(
                child: _SubjectFolderShelf(
                  key: const ValueKey('home-subject-shelf'),
                  folders: topFolders,
                  folderCounts: topFolderCounts,
                  onOpenAll: () => GoRouter.maybeOf(context)?.go(
                    HomeRoutes.browseFilePath('/'),
                  ),
                  onOpenFolder: (folder) => GoRouter.maybeOf(context)?.go(
                    HomeRoutes.browseFilePath('/$folder'),
                  ),
                ),
              ),
          ] else
            const SliverToBoxAdapter(child: SizedBox(height: 6)),
          if (!failed || query.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                key: const ValueKey('home-recent-section'),
                padding: const .fromLTRB(24, 12, 24, 4),
                child: Row(
                  crossAxisAlignment: .center,
                  children: [
                    Text(
                      query.isEmpty ? '最近学习' : '搜索结果',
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
                                ButtonSegment(value: false, label: Text('全部')),
                                ButtonSegment(value: true, label: Text('已置顶')),
                              ],
                              selected: {effectivePinnedOnly},
                              onSelectionChanged: (s) =>
                                  setState(() => pinnedOnly = s.first),
                            ),
                          if (hasOverflowRecent)
                            _SectionLinkButton(
                              label: '查看全部 ›',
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
            const SliverSafeArea(sliver: SliverToBoxAdapter(child: Welcome())),
          ] else if (displayFiles.isEmpty && query.isNotEmpty) ...[
            const SliverSafeArea(
              sliver: SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: Text('未找到匹配的笔记')),
                ),
              ),
            ),
          ] else ...[
            SliverSafeArea(
              top: false,
              minimum: const .only(
                // Allow space for the FloatingActionButton
                bottom: 70,
              ),
              sliver: MasonryFiles(
                crossAxisCount: crossAxisCount,
                files: displayFiles,
                selectedFiles: selectedFiles,
                onQuickMove: (file) {
                  if (widget.onQuickMove != null) {
                    widget.onQuickMove!(context, file);
                  } else {
                    unawaited(
                      MoveNoteButton.openMoveDialog(
                        context,
                        filesToMove: [file],
                        unselectNotes: () => selectedFiles.value = [],
                      ),
                    );
                  }
                },
              ),
            ),
          ],
          ],
        ),
        ),
        floatingActionButton: hasSelection || (failed && query.isEmpty)
            ? null
            : NewNoteButton(cupertino: platform.isCupertino),
        bottomNavigationBar: hasSelection
            ? NoteSelectionBar(
                selectedFiles: selectedFiles.value,
                allVisibleFiles: displayFiles,
                onCancel: () => selectedFiles.value = [],
                onTogglePin: _togglePinSelected,
                onToggleSelectAll: () {
                  final visibleSet = displayFiles.toSet();
                  final allSelected =
                      visibleSet.isNotEmpty &&
                      visibleSet.every(selectedFiles.value.contains);
                  selectedFiles.value = allSelected
                      ? []
                      : List<String>.from(displayFiles);
                },
              )
            : null,
      ),
    );
  }
}

class _SubjectFolderShelf extends StatelessWidget {
  const new({
    super.key,
    required this.folders,
    required this.folderCounts,
    required this.onOpenAll,
    required this.onOpenFolder,
  });

  final List<String> folders;
  final Map<String, int> folderCounts;
  final VoidCallback onOpenAll;
  final void Function(String folder) onOpenFolder;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;

    return Padding(
      padding: const .only(top: 10, bottom: 2),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Padding(
            padding: const .symmetric(horizontal: 24),
            child: Row(
              children: [
                Text(
                  '学科文件夹',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: .w600,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                _SectionLinkButton(label: '管理全部 ›', onTap: onOpenAll),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: .horizontal,
            padding: const .symmetric(horizontal: 24, vertical: 2),
            child: Row(
              children: [
                for (var i = 0; i < folders.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  _SubjectFolderPill(
                    name: folders[i],
                    dotColor: StudentFolderStyle.dotColorFor(
                      '/${folders[i]}',
                      colorScheme.primary,
                    ),
                    count: folderCounts[folders[i]] ?? 0,
                    isDark: isDark,
                    onTap: () => onOpenFolder(folders[i]),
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

class _SubjectFolderPill extends StatelessWidget {
  const new({
    required this.name,
    required this.dotColor,
    required this.count,
    required this.isDark,
    required this.onTap,
  });

  final String name;
  final Color dotColor;
  final int count;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final tintedSurface = Color.alphaBlend(
      dotColor.withValues(alpha: isDark ? 0.12 : 0.065),
      colorScheme.surface,
    );

    return TactilePress(
      pressedScale: 0.975,
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        children: [
          Padding(
            padding: const .only(left: 10),
            child: SizedBox(
              width: 26,
              height: 5,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: dotColor.withValues(alpha: isDark ? 0.55 : 0.38),
                  borderRadius: const .vertical(top: .circular(4)),
                ),
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: tintedSurface,
              borderRadius: const .all(.circular(kSaberCardRadius)),
              border: Border.all(
                color: dotColor.withValues(alpha: isDark ? 0.24 : 0.18),
                width: 0.75,
              ),
              boxShadow: isDark ? null : kSaberSoftShadow,
            ),
            child: Material(
              type: .transparency,
              child: InkWell(
                onTap: onTap,
                borderRadius: const .all(.circular(kSaberCardRadius)),
                child: Padding(
                  padding: const .symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    mainAxisSize: .min,
                    children: [
                      Icon(Icons.folder_rounded, size: 17, color: dotColor),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 160),
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: .w600,
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: dotColor.withValues(
                            alpha: isDark ? 0.24 : 0.12,
                          ),
                          borderRadius: const .all(.circular(7)),
                        ),
                        child: Padding(
                          padding: const .symmetric(horizontal: 6, vertical: 2),
                          child: Text(
                            '$count',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: .w600,
                              color: dotColor,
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
        ],
      ),
    );
  }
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

class _QuickWorkspaceStrip extends StatelessWidget {
  const new({
    required this.onNewNote,
    required this.onImport,
    required this.onOpenStudyHub,
  });

  final VoidCallback onNewNote;
  final VoidCallback onImport;
  final VoidCallback onOpenStudyHub;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.brightnessOf(context) == Brightness.dark;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 300;
        final primary = _WorkspaceAction(
          key: const ValueKey('home-create-note'),
          icon: Icons.edit_note_rounded,
          title: '新建笔记',
          subtitle: '写下此刻的想法',
          background: dark ? const Color(0xFF384A67) : const Color(0xFFDCE8F4),
          foreground: dark ? const Color(0xFFE3ECFA) : const Color(0xFF294667),
          onTap: onNewNote,
          large: true,
        );
        final importAction = _WorkspaceAction(
          key: const ValueKey('home-import-note'),
          icon: Icons.upload_file_outlined,
          title: '导入文件',
          subtitle: 'PDF / 笔记',
          background: dark ? const Color(0xFF514A42) : const Color(0xFFF2E9DA),
          foreground: dark ? const Color(0xFFF5E7D1) : const Color(0xFF755B3C),
          onTap: onImport,
        );
        final study = ValueListenableBuilder<int>(
          valueListenable: StudyReviewStore.pendingCount,
          builder: (context, pending, _) => _WorkspaceAction(
            key: const ValueKey('home-open-study'),
            icon: Icons.auto_stories_outlined,
            title: '错题与生词',
            subtitle: pending > 0 ? '$pending 道待复盘' : '回顾学习内容',
            background: dark ? const Color(0xFF374F4A) : const Color(0xFFDFEDE5),
            foreground: dark ? const Color(0xFFDAEFE4) : const Color(0xFF365F51),
            onTap: onOpenStudyHub,
          ),
        );
        if (compact) {
          return Column(
            crossAxisAlignment: .stretch,
            children: [
              SizedBox(height: 116, child: primary),
              const SizedBox(height: 10),
              SizedBox(height: 70, child: importAction),
              const SizedBox(height: 10),
              SizedBox(height: 70, child: study),
            ],
          );
        }
        return SizedBox(
          height: 158,
          child: Row(
            crossAxisAlignment: .stretch,
            children: [
              Expanded(flex: 5, child: primary),
              const SizedBox(width: 10),
              Expanded(
                flex: 6,
                child: Column(children: [
                  Expanded(child: importAction),
                  const SizedBox(height: 10),
                  Expanded(child: study),
                ]),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _WorkspaceAction extends StatelessWidget {
  const new({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.background,
    required this.foreground,
    required this.onTap,
    this.large = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final iconBox = Container(
      width: large ? 42 : 36,
      height: large ? 42 : 36,
      decoration: BoxDecoration(
        color: foreground.withValues(alpha: 0.10),
        borderRadius: const .all(.circular(12)),
      ),
      child: Icon(icon, color: foreground, size: large ? 25 : 21),
    );
    final labels = Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      children: [
        Text(title, maxLines: 1, overflow: .ellipsis, style: TextStyle(
          fontSize: large ? 16 : 14, fontWeight: .w600, color: foreground,
        )),
        const SizedBox(height: 3),
        Text(subtitle, maxLines: 1, overflow: .ellipsis, style: TextStyle(
          fontSize: 11, height: 1.2, color: foreground.withValues(alpha: 0.78),
        )),
      ],
    );
    return Material(
      color: background,
      borderRadius: const .all(.circular(18)),
      child: InkWell(
        onTap: onTap,
        borderRadius: const .all(.circular(18)),
        child: Padding(
          padding: const .all(14),
          child: large
              ? Column(crossAxisAlignment: .start, mainAxisAlignment: .spaceBetween,
                  children: [iconBox, labels])
              : Row(children: [iconBox, const SizedBox(width: 10), Expanded(child: labels)]),
        ),
      ),
    );
  }
}
