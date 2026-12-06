import 'dart:async';

import 'package:collapsible/collapsible.dart';
import 'package:flutter/foundation.dart';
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
import 'package:saber/components/student_ai/study_note_picker.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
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
    if (searching) {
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
    final crossAxisCount = MediaQuery.sizeOf(context).width ~/ 300 + 1;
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
      for (final p in sourcePool)
        if (!pinnedSet.contains(p)) p,
    ];
    final visibleFiles = query.isEmpty
        ? orderedFiles
        : orderedFiles.where((p) => p.toLowerCase().contains(query)).toList();

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const .only(bottom: 8),
            sliver: SliverAppBar(
              collapsedHeight: kToolbarHeight,
              expandedHeight: platform.isMaterialNative ? 200 : null,
              pinned: true,
              scrolledUnderElevation: 1,
              flexibleSpace: FlexibleSpaceBar(
                title: Text(
                  t.home.titles.home,
                  style: TextStyle(color: colorScheme.onSurface),
                ),
                centerTitle: false,
                titlePadding: const EdgeInsetsDirectional.only(
                  start: 16,
                  bottom: 16,
                ),
              ),
              actions: [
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
                if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
                  IconButton(
                    tooltip: '离线学习整理',
                    icon: const Icon(Icons.auto_awesome),
                    onPressed: () => showDialog<void>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => const StudyNotePicker(),
                    ),
                  ),
                const HomeLayoutButton(),
                const SyncingButton(),
              ],
            ),
          ),
          if (searching)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: TextField(
                  controller: searchController,
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search, size: 20),
                    hintText: '全库搜索笔记名称或文件夹（含所有子目录）…',
                    border: const OutlineInputBorder(),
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
