import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/new_folder_dialog.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/student_folder_style.dart';
import 'package:saber/pages/editor/editor.dart';

/// Pure subject-folder navigation tree shown in the expanded left sidebar.
/// Never renders loose document rows—only folders with subject color dots and
/// recursive note counts.
class FileTree extends StatefulWidget {
  const new({super.key});

  @override
  State<FileTree> createState() => _FileTreeState();
}

class _FileTreeState extends State<FileTree> {
  static const _maxScanDepth = 12;

  StreamSubscription<FileOperation>? _fileWriteSubscription;
  final _expandedPaths = <String>{};

  var _roots = <_FolderNode>[];
  var _recursiveDocCounts = <String, int>{};
  var _hasLoaded = false;
  var _loadGeneration = 0;
  String? _lastAutoExpandedFor;

  @override
  void initState() {
    super.initState();
    _fileWriteSubscription = FileManager.fileWriteStream.stream.listen((_) {
      unawaited(_reload());
    });
    unawaited(_reload());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = _resolveActiveBrowseFolder(context);
    if (active != null && active != _lastAutoExpandedFor) {
      _lastAutoExpandedFor = active;
      var ancestor = StudentFolderStyle.parentFolderOf(active);
      while (ancestor.isNotEmpty) {
        _expandedPaths.add(ancestor);
        final next = StudentFolderStyle.parentFolderOf(ancestor);
        if (next == ancestor) break;
        ancestor = next;
      }
    }
  }

  @override
  void dispose() {
    _fileWriteSubscription?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    final generation = ++_loadGeneration;
    try {
      final roots = await _scanFolders('', 0);
      final allFiles = await FileManager.getAllFiles();
      final counts = <String, int>{};
      for (final rawPath in allFiles) {
        if (Editor.isReservedPath(rawPath)) continue;
        final norm = StudentFolderStyle.normalizeFolderPath(rawPath);
        if (norm.isEmpty) continue;
        var parent = StudentFolderStyle.parentFolderOf(norm);
        while (parent.isNotEmpty) {
          counts[parent] = (counts[parent] ?? 0) + 1;
          final next = StudentFolderStyle.parentFolderOf(parent);
          if (next == parent) break;
          parent = next;
        }
      }

      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _roots = roots;
        _recursiveDocCounts = counts;
        _hasLoaded = true;
      });
    } catch (_) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() => _hasLoaded = true);
    }
  }

  Future<List<_FolderNode>> _scanFolders(String parentNorm, int depth) async {
    if (depth >= _maxScanDepth) return const [];
    final children = await FileManager.getChildrenOfDirectory(
      StudentFolderStyle.toDirectoryApiPath(parentNorm),
    );
    if (children == null || children.directories.isEmpty) return const [];

    final nodes = <_FolderNode>[];
    for (final name in children.directories) {
      final norm = StudentFolderStyle.normalizeFolderPath('$parentNorm/$name');
      final subNodes = await _scanFolders(norm, depth + 1);
      nodes.add(
        _FolderNode(name: name, normalizedPath: norm, children: subNodes),
      );
    }
    return nodes;
  }

  String? _resolveActiveBrowseFolder(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router == null) return null;

    final Uri uri;
    try {
      uri = GoRouterState.of(context).uri;
    } catch (_) {
      try {
        uri = router.routerDelegate.currentConfiguration.uri;
      } catch (_) {
        return null;
      }
    }

    final browsePath = HomeRoutes.browseFilePath(null);
    if (uri.path != browsePath) return null;
    final norm = StudentFolderStyle.normalizeFolderPath(
      uri.queryParameters['path'],
    );
    return norm.isEmpty ? null : norm;
  }

  void _toggleExpanded(String normalizedPath) {
    setState(() {
      if (_expandedPaths.contains(normalizedPath)) {
        _expandedPaths.remove(normalizedPath);
      } else {
        _expandedPaths.add(normalizedPath);
      }
    });
  }

  void _navigateToFolder(BuildContext context, String normalizedPath) {
    GoRouter.maybeOf(context)?.go(HomeRoutes.browseFilePath(normalizedPath));
  }

  Future<void> _openNewRootFolderDialog(BuildContext context) async {
    final existingNames = {for (final node in _roots) node.name};
    await showDialog<void>(
      context: context,
      builder: (context) => NewFolderDialog(
        createFolder: (folderName) {
          unawaited(_createRootFolder(folderName));
        },
        doesFolderExist: existingNames.contains,
      ),
    );
  }

  Future<void> _createRootFolder(String folderName) async {
    final norm = StudentFolderStyle.normalizeFolderPath('/$folderName');
    if (norm.isEmpty) return;
    await FileManager.createFolder(norm);
    await _reload();
  }

  List<Widget> _buildNodeWidgets(
    BuildContext context,
    List<_FolderNode> nodes,
    int depth,
    String? activeFolder,
  ) {
    final widgets = <Widget>[];
    for (final node in nodes) {
      final hasChildren = node.children.isNotEmpty;
      final isExpanded = hasChildren && _expandedPaths.contains(node.normalizedPath);
      final isActive = activeFolder == node.normalizedPath;
      final docCount = _recursiveDocCounts[node.normalizedPath] ?? 0;

      widgets.add(
        _FolderTreeRow(
          key: ValueKey('sidebar-folder-${node.normalizedPath}'),
          node: node,
          depth: depth,
          hasChildren: hasChildren,
          isExpanded: isExpanded,
          isActive: isActive,
          docCount: docCount,
          onToggleExpand: () => _toggleExpanded(node.normalizedPath),
          onTap: () => _navigateToFolder(context, node.normalizedPath),
        ),
      );

      if (isExpanded) {
        widgets.addAll(
          _buildNodeWidgets(context, node.children, depth + 1, activeFolder),
        );
      }
    }
    return widgets;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final activeFolder = _resolveActiveBrowseFolder(context);

    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Padding(
          padding: const .fromLTRB(10, 2, 4, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '文件夹',
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: .w600,
                    letterSpacing: 0.3,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('sidebar-new-folder-btn'),
                tooltip: '新建文件夹',
                onPressed: () => _openNewRootFolderDialog(context),
                style: IconButton.styleFrom(
                  fixedSize: const Size(26, 26),
                  minimumSize: const Size(26, 26),
                  padding: .zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: Icon(
                  Icons.add_rounded,
                  size: 17,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ValueListenableBuilder<String>(
            valueListenable: stows.folderColorsJson,
            builder: (context, _, _) {
              if (_hasLoaded && _roots.isEmpty) {
                return Align(
                  alignment: .topLeft,
                  child: Padding(
                    padding: const .fromLTRB(10, 6, 10, 8),
                    child: Text(
                      '暂无文件夹，点右上角 + 新建',
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant.withValues(
                          alpha: 0.78,
                        ),
                      ),
                    ),
                  ),
                );
              }

              return ListView(
                padding: const .only(bottom: 12),
                children: _buildNodeWidgets(context, _roots, 0, activeFolder),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _FolderNode {
  const new({
    required this.name,
    required this.normalizedPath,
    required this.children,
  });

  final String name;
  final String normalizedPath;
  final List<_FolderNode> children;
}

class _FolderTreeRow extends StatelessWidget {
  const new({
    super.key,
    required this.node,
    required this.depth,
    required this.hasChildren,
    required this.isExpanded,
    required this.isActive,
    required this.docCount,
    required this.onToggleExpand,
    required this.onTap,
  });

  final _FolderNode node;
  final int depth;
  final bool hasChildren;
  final bool isExpanded;
  final bool isActive;
  final int docCount;
  final VoidCallback onToggleExpand;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final dotColor = StudentFolderStyle.dotColorFor(
      node.normalizedPath,
      colorScheme.primary,
    );
    final iconColor = (isActive || isExpanded)
        ? colorScheme.primary
        : colorScheme.onSurfaceVariant;
    final rowBg = isActive
        ? colorScheme.primaryContainer.withValues(alpha: 0.65)
        : Colors.transparent;

    return Padding(
      padding: .directional(start: depth * 12.0, top: 1, bottom: 1, end: 2),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: rowBg,
          borderRadius: const .all(.circular(10)),
        ),
        child: Row(
          children: [
            if (hasChildren)
              Material(
                type: .transparency,
                child: InkWell(
                  key: ValueKey('sidebar-toggle-${node.normalizedPath}'),
                  borderRadius: const .all(.circular(6)),
                  onTap: onToggleExpand,
                  child: SizedBox(
                    width: 24,
                    height: 34,
                    child: Icon(
                      isExpanded
                          ? Icons.keyboard_arrow_down_rounded
                          : Icons.keyboard_arrow_right_rounded,
                      size: 16,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else
              const SizedBox(width: 24),
            Expanded(
              child: Material(
                type: .transparency,
                child: InkWell(
                  borderRadius: const .all(.circular(10)),
                  onTap: onTap,
                  child: Padding(
                    padding: const .fromLTRB(2, 7, 10, 7),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 8,
                          height: 8,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: dotColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Icon(
                          Icons.folder_outlined,
                          size: 17,
                          color: iconColor,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            node.name,
                            maxLines: 1,
                            overflow: .ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: isActive ? .w600 : .w400,
                              color: isActive
                                  ? colorScheme.primary
                                  : colorScheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '$docCount',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: isActive ? .w600 : .w400,
                            color: docCount > 0
                                ? colorScheme.onSurfaceVariant
                                : colorScheme.onSurfaceVariant.withValues(
                                    alpha: 0.45,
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
      ),
    );
  }
}
