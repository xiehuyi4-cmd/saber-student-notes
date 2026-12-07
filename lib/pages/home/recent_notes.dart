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
import 'package:saber/components/home/welcome.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/components/theming/tactile_press.dart';
import 'package:saber/data/constants.dart';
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
    final theme = Theme.of(context);
    final isDark = theme.brightness == .dark;
    final platform = theme.platform;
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
            toolbarHeight: 72,
            pinned: true,
            floating: false,
            scrolledUnderElevation: 0,
            backgroundColor: theme.scaffoldBackgroundColor,
            titleSpacing: 24,
            title: Row(
              children: [
                Text(
                  t.home.titles.home,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: .w600,
                    letterSpacing: -0.4,
                    color: colorScheme.onSurface,
                  ),
                ),
                if (visibleFiles.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const .symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHigh,
                      borderRadius: const .all(.circular(kSaberCardRadius)),
                    ),
                    child: Text(
                      '${visibleFiles.length} 份',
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
                    searching ? Icons.search_off_outlined : Icons.search_outlined,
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
          if (query.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const .fromLTRB(24, 8, 24, 8),
                child: _QuickWorkspaceStrip(
                  onNewNote: () => context.push(RoutePaths.edit),
                  onImport: () => NewNoteButton.importNotes(context),
                  onOpenStudyHub: () => context.go(HomeRoutes.studyPath()),
                  trailing: !failed && hasAnyPinned
                      ? SegmentedButton<bool>(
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
                        )
                      : null,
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
    required this.onNewNote,
    required this.onImport,
    required this.onOpenStudyHub,
    this.trailing,
  });

  final VoidCallback onNewNote;
  final VoidCallback onImport;
  final VoidCallback onOpenStudyHub;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;
    final obsidianBg = isDark ? SaberTheme.darkInk : SaberTheme.lightInk;
    final obsidianFg = isDark ? SaberTheme.darkCanvas : SaberTheme.lightSurface;

    return Row(
      children: [
        Expanded(
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: .center,
            children: [
              _ActionPillButton(
                icon: Icons.add_rounded,
                label: '新建笔记',
                backgroundColor: obsidianBg,
                foregroundColor: obsidianFg,
                iconColor: obsidianFg,
                isPrimary: true,
                onTap: onNewNote,
              ),
              _ActionPillButton(
                icon: Icons.file_upload_outlined,
                label: '导入 PDF / 笔记',
                backgroundColor: colorScheme.surface,
                foregroundColor: colorScheme.onSurface,
                iconColor: colorScheme.primary,
                onTap: onImport,
              ),
              ValueListenableBuilder<int>(
                valueListenable: StudyReviewStore.pendingCount,
                builder: (context, pending, _) => _ActionPillButton(
                  icon: Icons.auto_stories_outlined,
                  label: '错题本',
                  badgeText: pending > 0 ? '$pending 待复盘' : null,
                  backgroundColor: colorScheme.surface,
                  foregroundColor: colorScheme.onSurface,
                  iconColor: colorScheme.primary,
                  onTap: onOpenStudyHub,
                ),
              ),
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 16),
          trailing!,
        ],
      ],
    );
  }
}

class _ActionPillButton extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.iconColor,
    required this.onTap,
    this.badgeText,
    this.isPrimary = false,
  });

  final IconData icon;
  final String label;
  final String? badgeText;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color iconColor;
  final bool isPrimary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;

    return TactilePress(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: const .all(.circular(kSaberCardRadius)),
          border: isDark && !isPrimary
              ? Border.all(
                  color: colorScheme.onSurface.withValues(alpha: 0.08),
                  width: 0.75,
                )
              : null,
          boxShadow: isDark ? null : kSaberSoftShadow,
        ),
        child: Material(
          type: .transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: const .all(.circular(kSaberCardRadius)),
            child: Padding(
              padding: const .symmetric(horizontal: 16, vertical: 11),
              child: Row(
                mainAxisSize: .min,
                children: [
                  Icon(icon, size: 18, color: iconColor),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: isPrimary ? .w600 : .w500,
                      letterSpacing: -0.1,
                      color: foregroundColor,
                    ),
                  ),
                  if (badgeText != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const .symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer,
                        borderRadius: const .all(.circular(kSaberCardRadius)),
                      ),
                      child: Text(
                        badgeText!,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: .w500,
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
