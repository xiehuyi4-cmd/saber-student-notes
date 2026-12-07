import 'dart:async';

import 'package:collapsible/collapsible.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:saber/components/home/delete_note_button.dart';
import 'package:saber/components/home/export_note_button.dart';
import 'package:saber/components/home/grid_folders.dart';
import 'package:saber/components/home/home_layout_button.dart';
import 'package:saber/components/home/masonry_files.dart';
import 'package:saber/components/home/move_note_button.dart';
import 'package:saber/components/home/new_note_button.dart';
import 'package:saber/components/home/no_files.dart';
import 'package:saber/components/home/path_components.dart';
import 'package:saber/components/home/rename_note_button.dart';
import 'package:saber/components/home/sort_button.dart';
import 'package:saber/components/home/trash_dialog.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/i18n/strings.g.dart';

class BrowsePage extends StatefulHookWidget {
  const new({super.key, String? path}) : initialPath = path;

  final String? initialPath;

  @visibleForTesting
  static DirectoryChildren? overrideChildren;

  @override
  State<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends State<BrowsePage> {
  DirectoryChildren? children;

  String? path;
  var searching = false;
  final searchController = TextEditingController();

  final ValueNotifier<List<String>> selectedFiles = ValueNotifier([]);

  @override
  void initState() {
    path = widget.initialPath;

    findChildrenOfPath();
    fileWriteSubscription = FileManager.fileWriteStream.stream.listen(
      fileWriteListener,
    );
    selectedFiles.addListener(_setState);

    super.initState();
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

  Future findChildrenOfPath({bool fromFileListener = false}) async {
    if (!mounted) return;

    if (fromFileListener) {
      // don't refresh if we're not on the home page
      final location = GoRouterState.of(context).uri.toString();
      if (!location.startsWith(RoutePaths.prefixOfHome)) return;
    }

    children =
        BrowsePage.overrideChildren ??
        await FileManager.getChildrenOfDirectory(
          path ?? '/',
          sortMetric: stows.browseSortMetric.value,
        );

    if (mounted) setState(() {});
  }

  void onDirectoryTap(String folder) {
    selectedFiles.value = [];
    if (folder == '..') {
      path = p.dirname(path ?? '/');
      if (path == '/') path = null;
    } else {
      path = p.join(path ?? '/', folder);
    }
    context.go(HomeRoutes.browseFilePath(path ?? '/'));
    findChildrenOfPath();
  }

  void onPathComponentTap(String? newPath) {
    selectedFiles.value = [];
    if (newPath == null || newPath.isEmpty || newPath == '/') {
      newPath = null;
    }
    path = newPath;
    context.go(HomeRoutes.browseFilePath(path ?? '/'));
    findChildrenOfPath();
  }

  Future<void> createFolder(String folderName) async {
    final folderPath = '${path ?? ''}/$folderName';
    await FileManager.createFolder(folderPath);
    findChildrenOfPath();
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
    useOnListenableChange(stows.browseSortMetric, findChildrenOfPath);

    final query = searchController.text.trim().toLowerCase();
    final filteredFolders = [
      for (final d in children?.directories ?? const <String>[])
        if (query.isEmpty || d.toLowerCase().contains(query)) d,
    ];
    final rawFiles = [
      for (final filePath in children?.files ?? const <String>[])
        "${path ?? ""}/$filePath",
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

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            toolbarHeight: 72,
            pinned: true,
            scrolledUnderElevation: 0,
            backgroundColor: theme.scaffoldBackgroundColor,
            titleSpacing: 24,
            title: Row(
              children: [
                Text(
                  t.home.titles.browse,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: .w600,
                    letterSpacing: -0.4,
                    color: colorScheme.onSurface,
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
                                hintText: '搜索当前文件夹中的笔记或子文件夹…',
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
                  tooltip: searching ? '关闭搜索' : '搜索当前目录',
                  icon: Icon(searching ? Icons.search_off : Icons.search),
                  onPressed: () => setState(() {
                    searching = !searching;
                    if (!searching) searchController.clear();
                  }),
                ),
              IconButton(
                tooltip: '回收站',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const TrashDialog(),
                ),
              ),
              const BrowseSortButton(),
              const HomeLayoutButton(),
              const SizedBox(width: 16),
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
                    hintText: '搜索当前文件夹中的笔记或子文件夹…',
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
          SliverToBoxAdapter(
            child: Padding(
              padding: const .fromLTRB(8, 6, 8, 2),
              child: PathComponents(
                path,
                onPathComponentTap: onPathComponentTap,
              ),
            ),
          ),
          const SliverPadding(padding: .only(bottom: 4)),
          GridFolders(
            isAtRoot: path?.isEmpty ?? true,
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
              final children = await FileManager.getChildrenOfDirectory(
                folderPath,
              );
              return children?.isEmpty ?? true;
            },
            deleteFolder: (String folderName) async {
              final folderPath = '${path ?? ''}/$folderName';
              await FileManager.deleteDirectory(folderPath);
              findChildrenOfPath();
            },
            folders: filteredFolders,
          ),
          if (children == null) ...[
            // loading
          ] else if (children!.isEmpty) ...[
            const SliverSafeArea(sliver: SliverToBoxAdapter(child: NoFiles())),
          ] else ...[
            SliverSafeArea(
              top: false,
              minimum: const .only(
                top: 8,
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
      floatingActionButton: NewNoteButton(
        cupertino: platform.isCupertino,
        path: path,
      ),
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
