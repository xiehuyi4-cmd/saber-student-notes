import 'dart:async';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/grid_folders.dart';
import 'package:saber/components/home/home_layout_button.dart';
import 'package:saber/components/home/masonry_files.dart';
import 'package:saber/components/home/move_note_button.dart';
import 'package:saber/components/home/new_folder_dialog.dart';
import 'package:saber/components/home/new_note_button.dart';
import 'package:saber/components/home/no_files.dart';
import 'package:saber/components/home/note_selection_bar.dart';
import 'package:saber/components/home/path_components.dart';
import 'package:saber/components/home/sort_button.dart';
import 'package:saber/components/home/trash_dialog.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/student_folder_style.dart';
import 'package:saber/i18n/strings.g.dart';

class BrowsePage extends StatefulHookWidget {
  const new({super.key, String? path, this.onQuickMove})
    : initialPath = path;

  final String? initialPath;
  final void Function(BuildContext context, String filePath)? onQuickMove;

  @visibleForTesting
  static DirectoryChildren? overrideChildren;

  @override
  State<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends State<BrowsePage> {
  DirectoryChildren? children;
  Map<String, int> folderNoteCounts = const {};
  var _loadGeneration = 0;

  String? path;
  var searching = false;
  final searchController = TextEditingController();

  final ValueNotifier<List<String>> selectedFiles = ValueNotifier([]);

  @override
  void initState() {
    final norm = StudentFolderStyle.normalizeFolderPath(widget.initialPath);
    path = norm.isEmpty ? null : norm;

    findChildrenOfPath();
    fileWriteSubscription = FileManager.fileWriteStream.stream.listen(
      fileWriteListener,
    );
    selectedFiles.addListener(_setState);

    super.initState();
  }

  @override
  void didUpdateWidget(covariant BrowsePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldNorm = StudentFolderStyle.normalizeFolderPath(
      oldWidget.initialPath,
    );
    final newNorm = StudentFolderStyle.normalizeFolderPath(widget.initialPath);
    if (oldNorm != newNorm) {
      searchController.clear();
      path = newNorm.isEmpty ? null : newNorm;
      selectedFiles.value = [];
      findChildrenOfPath();
    }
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
      for (final filePath in selected) {
        if (!current.contains(filePath)) current.insert(0, filePath);
      }
    }
    stows.pinnedNotes.value = current;
    selectedFiles.value = [];
  }

  StreamSubscription? fileWriteSubscription;
  void fileWriteListener(FileOperation event) {
    if (!event.filePath.startsWith(path ?? '/')) return;
    findChildrenOfPath(fromFileListener: true);
  }

  void _setState() => setState(() {});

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

  Future findChildrenOfPath({bool fromFileListener = false}) async {
    if (!mounted) return;

    if (fromFileListener) {
      // don't refresh if we're not on the home page
      final location = _currentRouterLocation();
      if (location != null && !location.startsWith(RoutePaths.prefixOfHome)) {
        return;
      }
    }

    final generation = ++_loadGeneration;
    final currentNorm = StudentFolderStyle.normalizeFolderPath(path);
    final loadedChildren =
        BrowsePage.overrideChildren ??
        await FileManager.getChildrenOfDirectory(
          StudentFolderStyle.toDirectoryApiPath(currentNorm),
          sortMetric: stows.browseSortMetric.value,
        );

    var counts = const <String, int>{};
    final dirs = loadedChildren?.directories ?? const <String>[];
    if (BrowsePage.overrideChildren == null && dirs.isNotEmpty) {
      final allFiles = await FileManager.getAllFiles();
      final computed = <String, int>{for (final d in dirs) d: 0};
      final prefix = currentNorm.isEmpty ? '/' : '$currentNorm/';
      for (final raw in allFiles) {
        final norm = StudentFolderStyle.normalizeFolderPath(raw);
        if (!norm.startsWith(prefix)) continue;
        final rest = norm.substring(prefix.length);
        final slashIdx = rest.indexOf('/');
        if (slashIdx <= 0) continue;
        final childDir = rest.substring(0, slashIdx);
        if (computed.containsKey(childDir)) {
          computed[childDir] = computed[childDir]! + 1;
        }
      }
      counts = computed;
    }

    if (!mounted || generation != _loadGeneration) return;
    setState(() {
      children = loadedChildren;
      folderNoteCounts = counts;
    });
  }

  void onDirectoryTap(String folder) {
    searchController.clear();
    selectedFiles.value = [];
    if (folder == '..') {
      final parent = StudentFolderStyle.parentFolderOf(path ?? '');
      path = parent.isEmpty ? null : parent;
    } else {
      final next = StudentFolderStyle.normalizeFolderPath(
        '${path ?? ''}/$folder',
      );
      path = next.isEmpty ? null : next;
    }
    GoRouter.maybeOf(context)?.go(HomeRoutes.browseFilePath(path ?? '/'));
    findChildrenOfPath();
  }

  void onPathComponentTap(String? newPath) {
    searchController.clear();
    selectedFiles.value = [];
    final norm = StudentFolderStyle.normalizeFolderPath(newPath);
    path = norm.isEmpty ? null : norm;
    GoRouter.maybeOf(context)?.go(HomeRoutes.browseFilePath(path ?? '/'));
    findChildrenOfPath();
  }

  Future<void> createFolder(String folderName) async {
    final folderPath = '${path ?? ''}/$folderName';
    await FileManager.createFolder(folderPath);
    findChildrenOfPath();
  }

  void _openNewFolderDialog() {
    showDialog<void>(
      context: context,
      builder: (context) => NewFolderDialog(
        createFolder: createFolder,
        doesFolderExist: (String folderName) {
          return children?.directories.contains(folderName) ?? false;
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == .dark;
    final platform = theme.platform;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isWide = screenWidth >= 640;
    final gutter = isWide ? 40.0 : 16.0;
    final paper = isDark ? const Color(0xff181a1c) : const Color(0xfff7f8f8);
    final contentWidth = screenWidth - gutter * 2 - (isWide ? 80 : 0);
    final crossAxisCount = (contentWidth / 205).round().clamp(
      screenWidth < 345 ? 1 : 2,
      6,
    );
    final isAtRoot = path?.isEmpty ?? true;
    useListenable(stows.homeLayout);
    useListenable(stows.pinnedNotes);
    useOnListenableChange(stows.browseSortMetric, findChildrenOfPath);

    final query = searchController.text.trim().toLowerCase();
    final filteredFolders = [
      for (final d in children?.directories ?? const <String>[])
        if (query.isEmpty || d.toLowerCase().contains(query)) d,
    ];
    final rawFiles = [
      for (final filePath in children?.files ?? const <String>[])
        '${path ?? ''}/$filePath',
    ];
    final pinnedSet = stows.pinnedNotes.value.toSet();
    final orderedFiles = [
      for (final f in rawFiles)
        if (pinnedSet.contains(f)) f,
      for (final f in rawFiles)
        if (!pinnedSet.contains(f)) f,
    ];
    final visibleFiles = query.isEmpty
        ? orderedFiles
        : orderedFiles.where((f) => f.toLowerCase().contains(query)).toList();
    final showFolderGrid = filteredFolders.isNotEmpty || !isAtRoot;

    final hasSelection = selectedFiles.value.isNotEmpty;

    return PopScope(
      canPop: !hasSelection,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && selectedFiles.value.isNotEmpty) {
          selectedFiles.value = [];
        }
      },
      child: Scaffold(
        backgroundColor: paper,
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
                toolbarHeight: isWide ? 88 : 64,
                pinned: true,
                scrolledUnderElevation: 0,
                backgroundColor: paper,
                titleSpacing: gutter,
                title: Row(
                  children: [
                    Flexible(
                      fit: isWide ? .loose : .tight,
                      child: Text(
                        t.home.titles.browse,
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: TextStyle(
                          fontSize: isWide ? 28 : 22,
                          fontWeight: .w600,
                          letterSpacing: -0.4,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                    if (isWide) ...[
                      const SizedBox(width: 24),
                      Expanded(
                        child: Align(
                          alignment: .centerLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 360),
                            child: Container(
                              height: 42,
                              decoration: BoxDecoration(
                                color: colorScheme.onSurface.withValues(
                                  alpha: isDark ? .07 : .045,
                                ),
                                borderRadius: const .all(.circular(10)),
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
                                    hintText: '搜索笔记或文件夹',
                                    hintStyle: TextStyle(
                                      fontSize: 14,
                                      height: 1.2,
                                      color: colorScheme.onSurfaceVariant
                                          .withValues(alpha: 0.75),
                                    ),
                                    border: .none,
                                    enabledBorder: .none,
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: const .all(.circular(10)),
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
                  if (!isWide)
                    IconButton(
                      visualDensity: .compact,
                      tooltip: searching ? '关闭搜索' : '搜索当前目录',
                      icon: Icon(searching ? Icons.search_off : Icons.search),
                      onPressed: () => setState(() {
                        searching = !searching;
                        if (!searching) searchController.clear();
                      }),
                    ),
                  IconButton(
                    visualDensity: isWide ? .standard : .compact,
                    tooltip: '回收站',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => const TrashDialog(),
                    ),
                  ),
                  const BrowseSortButton(),
                  const HomeLayoutButton(),
                  SizedBox(width: isWide ? 30 : 6),
                ],
              ),
              if (!isWide && searching)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const .fromLTRB(16, 10, 16, 4),
                    child: TextField(
                      controller: searchController,
                      autofocus: true,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        isDense: true,
                        prefixIcon: const Icon(Icons.search, size: 18),
                        hintText: '搜索笔记或文件夹',
                        border: const OutlineInputBorder(
                          borderRadius: .all(.circular(10)),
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
              SliverToBoxAdapter(
                child: PathComponents(
                  path,
                  onPathComponentTap: onPathComponentTap,
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  key: const ValueKey('browse-folders-header'),
                  padding: EdgeInsets.fromLTRB(gutter, 6, gutter, 6),
                  child: Row(
                    crossAxisAlignment: .center,
                    children: [
                      Expanded(
                        child: Text(
                          '文件夹 (${filteredFolders.length})',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: .w600,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      _BrowseNewFolderButton(
                        key: const ValueKey('browse-new-folder-btn'),
                        onTap: _openNewFolderDialog,
                      ),
                    ],
                  ),
                ),
              ),
              if (showFolderGrid)
                GridFolders(
                  isAtRoot: isAtRoot,
                  showNewFolderCard: false,
                  currentDirPath: path ?? '',
                  folderCounts: folderNoteCounts,
                  crossAxisCount: crossAxisCount,
                  onTap: onDirectoryTap,
                  createFolder: createFolder,
                  doesFolderExist: (String folderName) {
                    return children?.directories.contains(folderName) ?? false;
                  },
                  renameFolder: (String oldName, String newName) async {
                    final oldPath = '${path ?? ''}/$oldName';
                    await FileManager.renameDirectory(oldPath, newName);
                    findChildrenOfPath();
                  },
                  isFolderEmpty: (String folderName) async {
                    final folderPath = '${path ?? ''}/$folderName';
                    final dirChildren =
                        await FileManager.getChildrenOfDirectory(folderPath);
                    return dirChildren?.isEmpty ?? true;
                  },
                  deleteFolder: (String folderName) async {
                    final folderPath = '${path ?? ''}/$folderName';
                    await FileManager.deleteDirectory(folderPath);
                    findChildrenOfPath();
                  },
                  folders: filteredFolders,
                ),
              if (children != null && visibleFiles.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    key: const ValueKey('browse-notes-header'),
                    padding: EdgeInsets.fromLTRB(gutter, 24, gutter, 10),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      crossAxisAlignment: .center,
                      children: [
                        Text(
                          isAtRoot
                              ? '未归类文档 (${visibleFiles.length})'
                              : '文档 (${visibleFiles.length})',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: .w600,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (children == null) ...[
                // loading
              ] else if (children!.isEmpty) ...[
                const SliverSafeArea(
                  sliver: SliverToBoxAdapter(child: NoFiles()),
                ),
              ] else if (visibleFiles.isEmpty &&
                  filteredFolders.isEmpty &&
                  query.isNotEmpty) ...[
                const SliverSafeArea(
                  sliver: SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: Text('未找到匹配的笔记')),
                    ),
                  ),
                ),
              ] else if (visibleFiles.isEmpty) ...[
                const SliverSafeArea(
                  top: false,
                  minimum: .only(bottom: 70),
                  sliver: SliverToBoxAdapter(child: SizedBox.shrink()),
                ),
              ] else ...[
                SliverSafeArea(
                  top: false,
                  minimum: const .only(
                    top: 4,
                    // Allow space for the FloatingActionButton
                    bottom: 70,
                  ),
                  sliver: MasonryFiles(
                    crossAxisCount: crossAxisCount,
                    files: visibleFiles,
                    selectedFiles: selectedFiles,
                    showUnfiledAtRoot: isAtRoot,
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
        floatingActionButton: hasSelection
            ? null
            : NewNoteButton(cupertino: platform.isCupertino, path: path),
        bottomNavigationBar: hasSelection
            ? NoteSelectionBar(
                selectedFiles: selectedFiles.value,
                allVisibleFiles: visibleFiles,
                onCancel: () => selectedFiles.value = [],
                onTogglePin: _togglePinSelected,
                onToggleSelectAll: () {
                  final visibleSet = visibleFiles.toSet();
                  final allSelected =
                      visibleSet.isNotEmpty &&
                      visibleSet.every(selectedFiles.value.contains);
                  selectedFiles.value = allSelected
                      ? []
                      : List<String>.from(visibleFiles);
                },
              )
            : null,
      ),
    );
  }
}

class _BrowseNewFolderButton extends StatelessWidget {
  const new({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return TextButton.icon(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: dark
            ? const Color(0xff92cdbc)
            : const Color(0xff246958),
        padding: const EdgeInsets.symmetric(horizontal: 4),
      ),
      icon: const Icon(Icons.create_new_folder_outlined, size: 19),
      label: const Text(
        '新建文件夹',
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      ),
    );
  }
}
