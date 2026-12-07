import 'dart:async';

import 'package:collapsible/collapsible.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/delete_note_button.dart';
import 'package:saber/components/home/export_note_button.dart';
import 'package:saber/components/home/home_layout_button.dart';
import 'package:saber/components/home/masonry_files.dart';
import 'package:saber/components/home/move_note_button.dart';
import 'package:saber/components/home/new_note_button.dart';
import 'package:saber/components/home/rename_note_button.dart';
import 'package:saber/components/home/syncing_button.dart';
import 'package:saber/components/home/welcome.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/student_ai/study_review_store.dart';
import 'package:saber/i18n/strings.g.dart';

class const RecentPage({super.key}) extends StatefulHookWidget {
  @override
  State<RecentPage> createState() => _RecentPageState();
}

class _RecentPageState extends State<RecentPage> {
  final List<String> filePaths = [];
  List<String> allLibraryFiles = [];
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

  StreamSubscription? fileWriteSubscription;
  void fileWriteListener(FileOperation event) {
    findRecentlyAccessedNotes(fromFileListener: true);
    if (searching || searchController.text.isNotEmpty) {
      _refreshAllLibraryFiles();
    }
  }

  void _setState() => setState(() {});

  Future findRecentlyAccessedNotes({bool fromFileListener = false}) async {
    if (!mounted) return;

    if (fromFileListener) {
      // don't refresh if we're not on the home page
      final location = GoRouterState.of(context).uri.toString();
      if (!location.startsWith(RoutePaths.prefixOfHome)) return;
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
    final platform = Theme.of(context).platform;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isWide = screenWidth >= 640;
    final contentWidth = screenWidth >= 600 ? screenWidth - 80 : screenWidth;
    final crossAxisCount = (contentWidth / 290).floor().clamp(2, 4);
    useListenable(stows.homeLayout);
    useListenable(stows.pinnedNotes);

    final query = searchController.text.trim().toLowerCase();
    final pinnedSet = stows.pinnedNotes.value.toSet();
    final sourcePool = query.isEmpty
        ? filePaths
        : (allLibraryFiles.isNotEmpty ? allLibraryFiles : filePaths);
    final orderedFiles = [
      for (final p in stows.pinnedNotes.value)
        if (sourcePool.contains(p)) p,
      if (!pinnedOnly)
        for (final p in sourcePool)
          if (!pinnedSet.contains(p)) p,
    ];
    final hasAnyPinned = filePaths.any(pinnedSet.contains);
    final visibleFiles = query.isEmpty
        ? orderedFiles
        : orderedFiles.where((p) => p.toLowerCase().contains(query)).toList();

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            toolbarHeight: 64,
            pinned: true,
            floating: false,
            scrolledUnderElevation: 0,
            backgroundColor: colorScheme.surface,
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Divider(
                height: 1,
                color: colorScheme.outlineVariant.withValues(alpha: 0.75),
              ),
            ),
            titleSpacing: 20,
            title: Row(
              children: [
                Text(
                  t.home.titles.home,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: .w700,
                    letterSpacing: -0.3,
                    color: colorScheme.onSurface,
                  ),
                ),
                if (visibleFiles.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const .symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHigh,
                      borderRadius: const .all(.circular(10)),
                    ),
                    child: Text(
                      '${visibleFiles.length}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: .w600,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
                if (isWide) ...[
                  const SizedBox(width: 20),
                  Expanded(
                    child: Align(
                      alignment: .centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 400),
                        child: SizedBox(
                          height: 40,
                          child: TextField(
                            controller: searchController,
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
                            style: const TextStyle(fontSize: 13.5),
                            decoration: InputDecoration(
                              isDense: true,
                              contentPadding: const .symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              prefixIcon: Icon(
                                Icons.search,
                                size: 18,
                                color: colorScheme.onSurfaceVariant,
                              ),
                              hintText: '全库搜索笔记或文件夹…',
                              hintStyle: TextStyle(
                                fontSize: 13.5,
                                color: colorScheme.onSurfaceVariant,
                              ),
                              border: const OutlineInputBorder(
                                borderRadius: .all(.circular(20)),
                                borderSide: .none,
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: const .all(.circular(20)),
                                borderSide: BorderSide(
                                  color: colorScheme.outlineVariant.withValues(
                                    alpha: 0.7,
                                  ),
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: const .all(.circular(20)),
                                borderSide: BorderSide(
                                  color: colorScheme.primary,
                                  width: 1.4,
                                ),
                              ),
                              filled: true,
                              fillColor: colorScheme.surfaceContainerLow,
                              suffixIcon: searchController.text.isEmpty
                                  ? null
                                  : IconButton(
                                      icon: const Icon(Icons.clear, size: 16),
                                      onPressed: () =>
                                          setState(searchController.clear),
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
                  icon: Icon(searching ? Icons.search_off : Icons.search),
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
              const SyncingButton(),
              const SizedBox(width: 8),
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
          if (query.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const .fromLTRB(24, 18, 24, 4),
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    _QuickWorkspaceStrip(
                      isWide: screenWidth >= 780,
                      onNewNote: () => context.push(RoutePaths.edit),
                      onImport: () => NewNoteButton.importNotes(context),
                      onOpenStudyHub: () => context.go(HomeRoutes.studyPath()),
                    ),
                    if (!failed) ...[
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Text(
                            '最近打开',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: .w600,
                              color: colorScheme.onSurfaceVariant,
                              letterSpacing: 0.2,
                            ),
                          ),
                          const Spacer(),
                          if (hasAnyPinned)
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
                              selected: {pinnedOnly},
                              onSelectionChanged: (s) =>
                                  setState(() => pinnedOnly = s.first),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            )
          else
            const SliverToBoxAdapter(child: SizedBox(height: 6)),
          if (failed) ...[
            const SliverSafeArea(sliver: SliverToBoxAdapter(child: Welcome())),
          ] else if (visibleFiles.isEmpty && query.isNotEmpty) ...[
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
              minimum: const .only(
                // Allow space for the FloatingActionButton
                bottom: 70,
              ),
              sliver: MasonryFiles(
                crossAxisCount: crossAxisCount,
                files: visibleFiles,
                selectedFiles: selectedFiles,
              ),
            ),
          ],
        ],
      ),
      floatingActionButton: NewNoteButton(cupertino: platform.isCupertino),
      persistentFooterButtons: selectedFiles.value.isEmpty
          ? null
          : [
              IconButton(
                tooltip: selectedFiles.value.every(stows.pinnedNotes.value.contains)
                    ? '取消置顶'
                    : '置顶笔记',
                icon: Icon(
                  selectedFiles.value.every(stows.pinnedNotes.value.contains)
                      ? Icons.push_pin
                      : Icons.push_pin_outlined,
                ),
                onPressed: _togglePinSelected,
              ),
              Collapsible(
                axis: .vertical,
                collapsed: selectedFiles.value.length != 1,
                child: RenameNoteButton(
                  existingPath: selectedFiles.value.isEmpty
                      ? ''
                      : selectedFiles.value.first,
                  unselectNotes: () => selectedFiles.value = [],
                ),
              ),
              MoveNoteButton(
                filesToMove: selectedFiles.value,
                unselectNotes: () => selectedFiles.value = [],
              ),
              DeleteNoteButton(
                filesToDelete: selectedFiles.value,
                unselectNotes: () => selectedFiles.value = [],
              ),
              ExportNoteButton(selectedFiles: selectedFiles.value),
            ],
    );
  }
}


class _QuickWorkspaceStrip extends StatelessWidget {
  const new({
    required this.isWide,
    required this.onNewNote,
    required this.onImport,
    required this.onOpenStudyHub,
  });

  final bool isWide;
  final VoidCallback onNewNote;
  final VoidCallback onImport;
  final VoidCallback onOpenStudyHub;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final cards = <Widget>[
      _WorkspaceActionCard(
        icon: Icons.edit_note_rounded,
        iconBg: colorScheme.primaryContainer,
        iconColor: colorScheme.onPrimaryContainer,
        title: '新建笔记',
        subtitle: '空白页或宽行距演算纸',
        onTap: onNewNote,
      ),
      _WorkspaceActionCard(
        icon: Icons.file_upload_outlined,
        iconBg: const Color(0xFF0F766E).withValues(alpha: 0.11),
        iconColor: Theme.brightnessOf(context) == .dark
            ? const Color(0xFF5EEAD4)
            : const Color(0xFF0F766E),
        title: '批量导入资料',
        subtitle: '一次多选 PDF 或笔记文件',
        onTap: onImport,
      ),
      ValueListenableBuilder<int>(
        valueListenable: StudyReviewStore.pendingCount,
        builder: (context, pending, _) => _WorkspaceActionCard(
          icon: Icons.auto_stories_outlined,
          iconBg: const Color(0xFFD97706).withValues(alpha: 0.11),
          iconColor: Theme.brightnessOf(context) == .dark
              ? const Color(0xFFFBBF24)
              : const Color(0xFFB45309),
          title: '错题本二刷',
          subtitle: pending > 0 ? '$pending 道错题待复习 · 点击进入' : '查看错题集与试卷导出',
          onTap: onOpenStudyHub,
        ),
      ),
    ];

    if (isWide) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: Row(
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(child: cards[i]),
            ],
          ],
        ),
      );
    }

    return SizedBox(
      height: 68,
      child: ListView.separated(
        scrollDirection: .horizontal,
        itemCount: cards.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (_, i) => SizedBox(width: 224, child: cards[i]),
      ),
    );
  }
}

class _WorkspaceActionCard extends StatelessWidget {
  const new({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;
    return Material(
      color: colorScheme.surface,
      borderRadius: const .all(.circular(14)),
      child: InkWell(
        onTap: onTap,
        borderRadius: const .all(.circular(14)),
        child: Container(
          padding: const .symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: const .all(.circular(14)),
            border: Border.all(color: colorScheme.outlineVariant),
            boxShadow: isDark
                ? null
                : [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.03),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: const .all(.circular(11)),
                ),
                child: Icon(icon, size: 20, color: iconColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: .min,
                  crossAxisAlignment: .start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: .w600,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
