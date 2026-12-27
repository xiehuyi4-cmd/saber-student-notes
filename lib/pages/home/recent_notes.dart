import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/invert_widget.dart';
import 'package:saber/components/home/course_folder_dialog.dart';
import 'package:saber/components/home/home_layout_button.dart';
import 'package:saber/components/home/masonry_files.dart';
import 'package:saber/components/home/move_note_button.dart';
import 'package:saber/components/home/new_note_button.dart';
import 'package:saber/components/home/note_selection_bar.dart';
import 'package:saber/components/home/welcome.dart';
import 'package:saber/components/theming/tactile_press.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/is_this_a_test.dart';
import 'package:saber/data/note_progress_store.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/student_ai/study_review_store.dart';
import 'package:saber/data/student_ai/vocab_store.dart';
import 'package:saber/data/student_folder_style.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:saber/pages/home/study_hub.dart';

class RecentPage extends StatefulHookWidget {
  const new({super.key, this.onQuickMove});

  final void Function(BuildContext context, String filePath)? onQuickMove;

  @override
  State<RecentPage> createState() => _RecentPageState();
}

class _RecentPageState extends State<RecentPage> {
  var expandRecent = false;

  final List<String> filePaths = [];
  List<String> allLibraryFiles = [];
  List<String> topFolders = [];
  Map<String, int> topFolderCounts = const {};
  var _loaded = false;
  var _scan = 0;
  Timer? _refreshTimer;
  final _coverRevisions = <String, int>{};
  final _scroll = ScrollController();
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
    stows.recentFiles.addListener(findRecentlyAccessedNotes);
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
    stows.recentFiles.removeListener(findRecentlyAccessedNotes);
    _refreshTimer?.cancel();
    _scroll.dispose();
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
    if (current.isEmpty) pinnedOnly = false;
    selectedFiles.value = [];
  }

  Future<void> _refreshSubjectFolders() async {
    final request = ++_scan;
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

    if (!mounted || request != _scan) return;
    setState(() {
      _loaded = true;
      topFolders = dirs;
      topFolderCounts = counts;
      allLibraryFiles = all;
    });
  }

  StreamSubscription? fileWriteSubscription;
  void fileWriteListener(FileOperation event) {
    if (FileManager.assetFileRegex.hasMatch(event.filePath)) {
      if (event.filePath.endsWith('.p')) {
        unawaited(FileImage(FileManager.getFile(event.filePath)).evict().then((_) {
          if (mounted) {
            setState(() => _coverRevisions.update(event.filePath, (v) => v + 1, ifAbsent: () => 1));
          }
        }));
      }
      return;
    }
    if (event.type == .write && allLibraryFiles.contains(event.filePath)) return;
    _refreshTimer?.cancel();
    _refreshTimer = Timer(const Duration(milliseconds: 250), () {
      findRecentlyAccessedNotes();
      _refreshSubjectFolders();
    });
  }

  void _setState() => setState(() {});

  Future<void> findRecentlyAccessedNotes() async {
    final children = await FileManager.getRecentlyAccessed();
    if (!mounted) return;
    setState(() {
      filePaths
        ..clear()
        ..addAll(children);
    });
  }

  void _changeFilter([String? value]) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    selectedFiles.value = [];
    setState(() {});
  }

  void _clearSearch() {
    searchController.clear();
    FocusScope.of(context).unfocus();
    _changeFilter();
  }

  void _select(String file) {
    FocusScope.of(context).unfocus();
    selectedFiles.value = [file];
  }

  Future<void> _promptCreateSubjectFolder() async {
    final chosen = await showDialog<({String path, Color color})>(
      context: context,
      builder: (_) => CourseFolderDialog(terms: topFolders),
    );
    if (!mounted || chosen == null) return;
    try {
      await FileManager.createFolder(chosen.path);
      final top = '/${chosen.path.substring(1).split('/').first}';
      if (!topFolders.contains(top.substring(1))) {
        StudentFolderStyle.setColor(top, chosen.color);
      }
      StudentFolderStyle.setColor(chosen.path, chosen.color);
      await _refreshSubjectFolders();
      if (!mounted) return;
      GoRouter.maybeOf(context)?.go(HomeRoutes.browseFilePath(chosen.path));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('未能创建课程目录，请检查名称和存储空间。'),
        ));
      }
    }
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
    StudyHubPage.dueOnNextOpen = StudyReviewStore.pendingCount.value > 0;
    GoRouter.maybeOf(context)?.go(HomeRoutes.studyPath());
  }

  @override
  Widget build(BuildContext context) {
    useListenable(stows.homeLayout);
    useListenable(stows.pinnedNotes);
    useListenable(StudyReviewStore.pendingCount);
    useListenable(VocabStore.dueCount);
    useListenable(stows.editorAutoInvert);
    useListenable(stows.noteProgressJson);
    useListenable(stows.noteBookmarks);
    return LayoutBuilder(
      builder: (context, bounds) => _buildLibrary(context, bounds.maxWidth),
    );
  }

  void _showBookmarks(List<(String, int)> entries) async {
    final chosen = await showModalBottomSheet<(String, int)>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => ListView.builder(
        shrinkWrap: true,
        itemCount: entries.length,
        itemBuilder: (_, index) {
          final (path, page) = entries[index];
          return ListTile(
            key: ValueKey('bookmark-$path-$page'),
            leading: const Icon(Icons.bookmark_border, size: 20),
            title: Text(path.split('/').last, maxLines: 1, overflow: .ellipsis),
            subtitle: Text('第 ${page + 1} 页'),
            onTap: () => Navigator.pop(ctx, (path, page)),
          );
        },
      ),
    );
    if (!mounted || chosen == null) return;
    final (path, page) = chosen;
    GoRouter.maybeOf(context)?.push('${RoutePaths.editFilePath(path)}&page=$page');
  }

  Widget _buildLibrary(BuildContext context, double contentWidth) {
    final dark = Theme.brightnessOf(context) == .dark;
    final surface = dark ? const Color(0xFF181A1C) : const Color(0xFFF7F8F8);
    const pine = Color(0xFF246958);
    final ink = dark ? const Color(0xFFF0F2F1) : const Color(0xFF202624);
    final subtle = dark ? const Color(0xFFACB4B0) : const Color(0xFF636D69);
    final accent = dark ? const Color(0xFF96CCBC) : pine;
    final rule = dark ? const Color(0xFF333735) : const Color(0xFFE0E4E2);
    final wide = contentWidth >= 720;
    final pad = wide ? 40.0 : contentWidth >= 480 ? 24.0 : 16.0;
    final area = math.max(0.0, contentWidth - 2 * pad);
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final gap = wide ? 28.0 : 18.0;
    final columns = area < 260 * math.min(scale, 1.25)
        ? 1 : ((area + gap) / (wide ? 192 : 164)).round().clamp(2, 6);
    final width = (area - (columns - 1) * gap) / columns;
    final folderCols = math.min(columns, (area / (205 * scale)).round().clamp(1, 4));
    final folderWidth = (area - (folderCols - 1) * gap) / folderCols;
    final query = searchController.text.trim().toLowerCase();
    final library = {...filePaths, ...allLibraryFiles};
    final pins = stows.pinnedNotes.value.where(library.contains).toSet();
    final effectivePinnedOnly = pinnedOnly && pins.isNotEmpty;
    final filtered = effectivePinnedOnly || query.isNotEmpty;
    final terms = query.split(RegExp(r'\s+'));
    final ordered = <String>{
      if (filePaths.isNotEmpty) filePaths.first,
      ...pins,
      ...filePaths,
      if (filePaths.isEmpty) ...library,
    };
    final visible = filtered
        ? (effectivePinnedOnly ? pins : library)
            .where((path) => terms.every(path.toLowerCase().contains)).toList()
        : ordered.take(expandRecent ? columns * 2 : columns).toList();
    final selecting = selectedFiles.value.isNotEmpty;
    final browsing = !filtered && !selecting;
    final folders = topFolders.take(showAllSubjects ? topFolders.length : folderCols * 2);
    final bookmarks = <(String, int)>[];
    if (browsing) {
      for (final key in stows.noteBookmarks.value.reversed) {
        final split = key.lastIndexOf('|');
        if (split <= 0) continue;
        final path = key.substring(0, split);
        final page = int.tryParse(key.substring(split + 1));
        if (library.contains(path) && page != null && page >= 0) bookmarks.add((path, page));
      }
    }
    final mistakes = StudyReviewStore.pendingCount.value;
    final vocab = VocabStore.dueCount.value;
    final due = [
      if (mistakes > 0) '$mistakes 道错题',
      if (vocab > 0) '$vocab 个生词',
    ].join(' · ');
    final fullActions = area >= 520 * scale;
    final heading = selecting ? '选择笔记' : effectivePinnedOnly ? '置顶笔记' : '最近笔记';
    final progress = NoteProgressStore.readAll();

    Widget action({
      required String key,
      required String label,
      required IconData icon,
      required VoidCallback tap,
      bool primary = false,
    }) {
      final iconWidget = Icon(icon, size: 20);
      final buttonKey = ValueKey(key);
      if (!fullActions) {
        if (primary) {
          return IconButton.filled(
            key: buttonKey, tooltip: label, onPressed: tap, icon: iconWidget,
            style: IconButton.styleFrom(backgroundColor: pine, foregroundColor: Colors.white,
                shape: const RoundedRectangleBorder(borderRadius: .all(.circular(12)))),
          );
        }
        return IconButton(key: buttonKey, tooltip: label, onPressed: tap, icon: iconWidget);
      }
      if (primary) {
        return FilledButton.icon(
          key: buttonKey, onPressed: tap, icon: iconWidget, label: Text(label),
          style: FilledButton.styleFrom(
            backgroundColor: pine, foregroundColor: Colors.white,
            minimumSize: const Size(44, 44),
            shape: const RoundedRectangleBorder(borderRadius: .all(.circular(12))),
          ),
        );
      }
      return TextButton.icon(
        key: buttonKey, onPressed: tap, icon: iconWidget, label: Text(label),
        style: TextButton.styleFrom(foregroundColor: ink),
      );
    }

    Widget link(String key, String label, IconData icon, VoidCallback tap) {
      return TextButton.icon(
        key: ValueKey(key),
        onPressed: tap,
        icon: Icon(icon, size: 18),
        label: Text(label, overflow: .ellipsis, maxLines: 1),
        style: TextButton.styleFrom(
          foregroundColor: subtle, padding: const .symmetric(horizontal: 6),
          textStyle: const TextStyle(fontSize: 13, fontWeight: .w500),
        ),
      );
    }

    return PopScope(
      canPop: !selecting && !searching && !filtered,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (selecting) {
          selectedFiles.value = [];
        } else if (searching || query.isNotEmpty) {
          searching = false;
          _clearSearch();
        } else {
          setState(() => pinnedOnly = false);
        }
      },
      child: Scaffold(
        backgroundColor: surface,
        appBar: AppBar(
          backgroundColor: surface,
          foregroundColor: ink,
          scrolledUnderElevation: 0,
          automaticallyImplyLeading: false,
          titleSpacing: pad,
          toolbarHeight: wide ? 76 : 64,
          centerTitle: false,
          title: searching && !selecting
              ? TextField(
                  autofocus: true,
                  controller: searchController,
                  onChanged: _changeFilter,
                  textInputAction: .search,
                  decoration: InputDecoration(
                    hintText: '搜索课程、章节或笔记',
                    prefixIcon: const Icon(Icons.search, size: 21),
                    suffixIcon: IconButton(
                      tooltip: '清空搜索',
                      icon: const Icon(Icons.close, size: 20),
                      onPressed: () {
                        searching = false;
                        _clearSearch();
                      },
                    ),
                  ),
                )
              : FittedBox(
                  fit: .scaleDown,
                  alignment: .centerLeft,
                  child: Text(heading, style: TextStyle(
                    fontSize: wide ? 28 : 22, fontWeight: .w600, color: ink,
                  )),
                ),
          actions: [
            if (!selecting && !searching && !effectivePinnedOnly) ...[
              IconButton(
                key: const ValueKey('home-search'),
                tooltip: '搜索笔记', icon: const Icon(Icons.search, size: 23),
                onPressed: () => setState(() => searching = true),
              ),
              action(key: 'home-import-note', label: '导入 PDF', icon: Icons.file_upload_outlined,
                  tap: () => NewNoteButton.importNotes(context)),
              if (fullActions) const SizedBox(width: 12),
              action(key: 'home-create-note', label: '新建笔记', icon: Icons.add,
                  primary: true, tap: () => GoRouter.maybeOf(context)?.push(RoutePaths.edit)),
            ] else if (effectivePinnedOnly && !selecting)
              IconButton(
                tooltip: '关闭置顶筛选',
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => pinnedOnly = false),
              ),
            if (filtered) const HomeLayoutButton(),
            SizedBox(width: pad),
          ],
        ),
        body: SafeArea(
          top: false,
          child: CustomScrollView(
            controller: _scroll,
            keyboardDismissBehavior: .onDrag,
            slivers: [
              if (browsing)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(pad, wide ? 22 : 12, pad, 40),
                    child: Column(
                      crossAxisAlignment: .stretch,
                      children: [
                        if (visible.isNotEmpty)
                          Wrap(
                            key: const ValueKey('home-recent-section'),
                            spacing: gap, runSpacing: 24,
                            children: [
                              for (var i = 0; i < visible.length; i++)
                                SizedBox(
                                  key: ValueKey('recent-${visible[i]}'),
                                  width: width.floorToDouble(),
                                  child: _PaperPreview(
                                    key: ValueKey(_coverRevisions['${visible[i]}${Editor.extension}.p'] ?? 0),
                                    path: visible[i],
                                    progress: progress[visible[i]],
                                    continueHere: i == 0 && filePaths.isNotEmpty,
                                    pinned: pins.contains(visible[i]),
                                    onOpen: () => _openNote(visible[i]),
                                    onSelect: () => _select(visible[i]),
                                  ),
                                ),
                            ],
                          )
                        else if (_loaded)
                          const Welcome(),
                        SizedBox(height: wide ? 24 : 12),
                        Wrap(
                          spacing: wide ? 24 : 6,
                          crossAxisAlignment: .center,
                          children: [
                            link('home-open-study', due.isEmpty ? '今日复习' : '今日复习   $due',
                                Icons.schedule_outlined, () => _openStudyReview(
                                  preferVocab: mistakes == 0 && vocab > 0,
                                )),
                            if (bookmarks.isNotEmpty)
                              link('home-bookmarks', '书签  ${bookmarks.length}', Icons.bookmark_border,
                                  () => _showBookmarks(bookmarks)),
                            if (pins.isNotEmpty)
                              link('home-pins', '置顶', Icons.push_pin_outlined,
                                  () => setState(() => pinnedOnly = true)),
                            if (ordered.length > columns)
                              link('home-more-recent', expandRecent ? '收起' : '更多最近笔记',
                                  expandRecent ? Icons.expand_less : Icons.expand_more,
                                  () => setState(() => expandRecent = !expandRecent)),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Divider(height: 1, color: rule),
                        SizedBox(height: wide ? 20 : 10),
                        Wrap(
                          alignment: .spaceBetween,
                          crossAxisAlignment: .center,
                          spacing: 12,
                          children: [
                            Text('课程', style: TextStyle(fontSize: 20, fontWeight: .w600, color: ink)),
                            link('home-create-subject', '新建课程', Icons.add, _promptCreateSubjectFolder),
                          ],
                        ),
                        if (folders.isNotEmpty)
                          Wrap(
                            key: const ValueKey('home-subject-shelf'),
                            spacing: gap, runSpacing: 6,
                            children: [
                              for (final folder in folders)
                                SizedBox(
                                  width: folderWidth.floorToDouble(),
                                  child: InkWell(
                                    borderRadius: const .all(.circular(8)),
                                    onTap: () => GoRouter.maybeOf(context)?.go(HomeRoutes.browseFilePath('/$folder')),
                                    child: Padding(
                                      padding: const .symmetric(vertical: 15),
                                      child: Row(children: [
                                        Icon(Icons.folder_outlined, color: accent, size: 23),
                                        const SizedBox(width: 10),
                                        Expanded(child: Text(folder, maxLines: 1, overflow: .ellipsis,
                                            style: TextStyle(color: ink, fontSize: 16, fontWeight: .w500))),
                                        const SizedBox(width: 6),
                                        Text('${topFolderCounts[folder] ?? 0}', style: TextStyle(
                                            color: subtle, fontSize: 13)),
                                      ]),
                                    ),
                                  ),
                                ),
                            ],
                          )
                        else if (_loaded)
                          Text('按学期和章节整理笔记', style: TextStyle(fontSize: 13, color: subtle)),
                        if (topFolders.length > folderCols * 2)
                          Align(alignment: .centerLeft, child: link('home-more-courses',
                              showAllSubjects ? '收起' : '全部课程',
                              showAllSubjects ? Icons.expand_less : Icons.expand_more,
                              () => setState(() => showAllSubjects = !showAllSubjects))),
                      ],
                    ),
                  ),
                )
              else if (visible.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false, child: Center(child: Text('没有匹配的笔记')),
                )
              else
                MasonryFiles(
                  crossAxisCount: columns,
                  files: visible,
                  selectedFiles: selectedFiles,
                  onQuickMove: _openQuickMove,
                ),
            ],
          ),
        ),
        bottomNavigationBar: selecting
            ? NoteSelectionBar(
                selectedFiles: selectedFiles.value,
                allVisibleFiles: visible,
                onCancel: () => selectedFiles.value = [],
                onTogglePin: _togglePinSelected,
                onToggleSelectAll: () {
                  selectedFiles.value = visible.every(selectedFiles.value.contains)
                      ? [] : List<String>.from(visible);
                },
              )
            : null,
      ),
    );
  }
}

class _PaperPreview extends HookWidget {
  const new({
    super.key,
    required this.path, required this.progress, required this.continueHere,
    required this.pinned, required this.onOpen, required this.onSelect,
  });

  final String path;
  final NoteProgressEntry? progress;
  final bool continueHere;
  final bool pinned;
  final VoidCallback onOpen;
  final VoidCallback onSelect;

  ImageProvider? _cover() {
    try {
      final file = FileManager.getFile('$path${Editor.extension}.p');
      if (isThisATest) return file.existsSync() ? MemoryImage(file.readAsBytesSync()) : null;
      return FileImage(file);
    } on Object {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.brightnessOf(context) == .dark;
    final accent = dark ? const Color(0xFF96CCBC) : const Color(0xFF246958);
    final subtle = dark ? const Color(0xFFADB6B2) : const Color(0xFF636D69);
    final cover = useMemoized(_cover, [path]);
    final entry = progress;
    final parent = StudentFolderStyle.parentFolderOf(path);
    final subtitle = entry == null
        ? (parent.isEmpty ? '笔记' : parent.split('/').last)
        : '${entry.displayPage} / ${entry.totalPages} 页';
    final fallback = Center(child: Icon(Icons.description_outlined, size: 32,
        color: dark ? const Color(0xFF707774) : const Color(0xFFB3BFBB)));
    return TactilePress(
      pressedScale: 0.985,
      child: InkWell(
        borderRadius: const .all(.circular(8)),
        onTap: onOpen,
        onLongPress: onSelect,
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            AspectRatio(
              aspectRatio: 0.80,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: dark ? const Color(0xFF25292A) : Colors.white,
                  borderRadius: const .all(.circular(7)),
                  border: Border.all(color: dark ? const Color(0xFF373D3C) : const Color(0xFFE4E8E6)),
                  boxShadow: const [
                    BoxShadow(color: Color(0x0A101A18), offset: Offset(0, 4), blurRadius: 10),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: const .all(.circular(6)),
                  child: cover == null ? fallback : InvertWidget(
                    invert: dark && stows.editorAutoInvert.value,
                    child: Image(
                      image: cover, fit: .contain,
                      errorBuilder: (_, _, _) => fallback,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(path.split('/').last, maxLines: 1, overflow: .ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: .w600)),
            const SizedBox(height: 4),
            Row(children: [
              if (continueHere) ...[
                Text('继续', style: TextStyle(fontSize: 13, fontWeight: .w600, color: accent)),
                const SizedBox(width: 8),
              ] else if (pinned) ...[
                Icon(Icons.push_pin_outlined, color: subtle, size: 14),
                const SizedBox(width: 5),
              ],
              Expanded(child: Text(subtitle, maxLines: 1, overflow: .ellipsis,
                  style: TextStyle(fontSize: 13, color: subtle))),
            ]),
          ],
        ),
      ),
    );
  }
}
