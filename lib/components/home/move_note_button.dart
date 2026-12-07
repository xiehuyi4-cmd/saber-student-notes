import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/new_folder_dialog.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/student_folder_style.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

class MoveNoteButton extends StatelessWidget {
  const new({
    super.key,
    required this.filesToMove,
    required this.unselectNotes,
  });

  final List<String> filesToMove;
  final VoidCallback unselectNotes;

  /// Opens the redesigned full-width folder picker dialog so both the batch
  /// selection toolbar and per-card `⋯` quick menus share one move workflow.
  static Future<void> openMoveDialog(
    BuildContext context, {
    required List<String> filesToMove,
    required VoidCallback unselectNotes,
  }) async {
    if (filesToMove.isEmpty) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return _MoveNoteDialog(
          filesToMove: filesToMove,
          unselectNotes: unselectNotes,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      padding: .zero,
      tooltip: t.home.moveNote.moveNote,
      onPressed: () => openMoveDialog(
        context,
        filesToMove: filesToMove,
        unselectNotes: unselectNotes,
      ),
      icon: const Icon(Icons.drive_file_move),
    );
  }
}

class _MoveNoteDialog extends StatefulWidget {
  const new({required this.filesToMove, required this.unselectNotes});

  final List<String> filesToMove;
  final VoidCallback unselectNotes;

  @override
  State<_MoveNoteDialog> createState() => _MoveNoteDialogState();
}

class _MoveNoteDialogState extends State<_MoveNoteDialog> {
  late final _normalizedFiles = <String>[
    for (final path in widget.filesToMove)
      StudentFolderStyle.normalizeFolderPath(path),
  ];

  late final _originalFileNames = <String>[
    for (final path in _normalizedFiles)
      path.substring(path.lastIndexOf('/') + 1),
  ];

  late final _originalParentFolders = <String>[
    for (final path in _normalizedFiles)
      StudentFolderStyle.parentFolderOf(path),
  ];

  late var _oldExtensions = List<bool>.filled(_normalizedFiles.length, false);
  late final Future<void> _oldExtensionsFuture;

  /// Canonical path currently browsed (`''` for root or `'/大学物理'`).
  var _browsingDir = '';

  /// Direct subfolder highlighted inside [_browsingDir], or `null` to target
  /// [_browsingDir] itself.
  String? _selectedSubfolder;

  var _subfolders = <String>[];
  var _recursiveDocCounts = <String, int>{};
  var _changedFileNames = <String>[];

  var _isLoadingDir = true;
  var _isMoving = false;
  var _dirRequestId = 0;
  var _conflictRequestId = 0;

  String? _doubleTapCandidate;
  Timer? _doubleTapResetTimer;

  String get _effectiveTargetDir {
    final selected = _selectedSubfolder;
    if (selected == null) return _browsingDir;
    return StudentFolderStyle.normalizeFolderPath('$_browsingDir/$selected');
  }

  bool get _isAllAlreadyInTarget {
    if (_originalParentFolders.isEmpty) return true;
    final target = _effectiveTargetDir;
    return _originalParentFolders.every((parent) => parent == target);
  }

  String get _subtitleText {
    if (_originalFileNames.length == 1) {
      return _originalFileNames.single;
    }
    return '已选 ${_originalFileNames.length} 份文档';
  }

  String get _confirmButtonLabel {
    final target = _effectiveTargetDir;
    if (target.isEmpty) return '移动到根目录';
    final folderName = target.substring(target.lastIndexOf('/') + 1);
    return '移动到「$folderName」';
  }

  String? get _renameWarningText {
    if (_changedFileNames.isEmpty) return null;
    if (_changedFileNames.length == 1) {
      return '目标目录已有同名文档，移动后将自动重命名为：${_changedFileNames.single}';
    }
    if (_changedFileNames.length < 5) {
      return '目标目录已有同名文档，移动后将自动重命名为：${_changedFileNames.join('、')}';
    }
    return '目标目录有 ${_changedFileNames.length} 份同名文档，移动后将自动重命名';
  }

  @override
  void initState() {
    super.initState();
    _browsingDir = _findMostCommonParentFolder();
    _oldExtensionsFuture = _findOldExtensions();
    unawaited(_loadAllDocCounts());
    unawaited(_loadCurrentDirectory());
  }

  @override
  void dispose() {
    _doubleTapResetTimer?.cancel();
    super.dispose();
  }

  String _findMostCommonParentFolder() {
    if (_originalParentFolders.isEmpty) return '';
    final counts = <String, int>{};
    for (final parent in _originalParentFolders) {
      counts[parent] = (counts[parent] ?? 0) + 1;
    }
    return counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
  }

  Future<void> _findOldExtensions() async {
    _oldExtensions = [
      for (final filePath in _normalizedFiles)
        FileManager.doesFileExist('$filePath${Editor.extensionOldJson}'),
    ];
  }

  Future<void> _loadAllDocCounts() async {
    try {
      final files = await FileManager.getAllFiles();
      final counts = <String, int>{};
      for (final rawPath in files) {
        if (Editor.isReservedPath(rawPath)) continue;
        final norm = StudentFolderStyle.normalizeFolderPath(rawPath);
        if (norm.isEmpty) continue;
        var parent = StudentFolderStyle.parentFolderOf(norm);
        while (true) {
          counts[parent] = (counts[parent] ?? 0) + 1;
          if (parent.isEmpty) break;
          final next = StudentFolderStyle.parentFolderOf(parent);
          if (next == parent) break;
          parent = next;
        }
      }
      if (!mounted) return;
      setState(() => _recursiveDocCounts = counts);
    } catch (_) {
      // Keep default 0 counts if storage cannot be enumerated.
    }
  }

  Future<void> _loadCurrentDirectory() async {
    final requestId = ++_dirRequestId;
    if (mounted) {
      setState(() {
        _isLoadingDir = true;
      });
    }

    final DirectoryChildren? children;
    try {
      children = await FileManager.getChildrenOfDirectory(
        StudentFolderStyle.toDirectoryApiPath(_browsingDir),
      );
    } catch (_) {
      children = null;
    }
    if (!mounted || requestId != _dirRequestId) return;

    final folders = List<String>.from(children?.directories ?? const <String>[]);
    setState(() {
      _subfolders = folders;
      if (_selectedSubfolder != null && !folders.contains(_selectedSubfolder)) {
        _selectedSubfolder = null;
      }
      _isLoadingDir = false;
    });

    await _checkTargetConflicts();
  }

  Future<void> _checkTargetConflicts() async {
    final requestId = ++_conflictRequestId;
    await _oldExtensionsFuture;
    if (!mounted || requestId != _conflictRequestId) return;

    final targetDir = _effectiveTargetDir;
    if (_isAllAlreadyInTarget) {
      setState(() => _changedFileNames = const []);
      return;
    }

    final targetApiDir = StudentFolderStyle.toDirectoryApiPath(targetDir);
    final changed = <String>[];
    for (var i = 0; i < _normalizedFiles.length; ++i) {
      if (_originalParentFolders[i] == targetDir) continue;
      final ext = _oldExtensions[i]
          ? Editor.extensionOldJson
          : Editor.extension;
      final uniquePath = await FileManager.suffixFilePathToMakeItUnique(
        '$targetApiDir${_originalFileNames[i]}',
        intendedExtension: ext,
        currentPath: '${_normalizedFiles[i]}$ext',
      );
      final uniqueName = uniquePath.substring(uniquePath.lastIndexOf('/') + 1);
      if (uniqueName != _originalFileNames[i]) {
        changed.add(uniqueName);
      }
    }

    if (!mounted || requestId != _conflictRequestId) return;
    setState(() => _changedFileNames = changed);
  }

  void _clearDoubleTapState() {
    _doubleTapResetTimer?.cancel();
    _doubleTapResetTimer = null;
    _doubleTapCandidate = null;
  }

  void _navigateToDir(String dir) {
    final norm = StudentFolderStyle.normalizeFolderPath(dir);
    _clearDoubleTapState();
    setState(() {
      _browsingDir = norm;
      _selectedSubfolder = null;
      _changedFileNames = const [];
    });
    unawaited(_loadCurrentDirectory());
  }

  void _enterSubfolder(String folder) {
    final nextDir = StudentFolderStyle.normalizeFolderPath(
      '$_browsingDir/$folder',
    );
    _navigateToDir(nextDir);
  }

  void _handleFolderRowTap(String folder) {
    if (_doubleTapCandidate == folder) {
      _enterSubfolder(folder);
      return;
    }

    _doubleTapResetTimer?.cancel();
    _doubleTapCandidate = folder;
    _doubleTapResetTimer = Timer(
      const Duration(milliseconds: 300),
      () => _doubleTapCandidate = null,
    );

    setState(() {
      _selectedSubfolder = _selectedSubfolder == folder ? null : folder;
      _changedFileNames = const [];
    });
    unawaited(_checkTargetConflicts());
  }

  Future<void> _openNewFolderDialog() async {
    await showDialog<void>(
      context: context,
      builder: (context) => NewFolderDialog(
        createFolder: (folderName) {
          unawaited(_createFolder(folderName));
        },
        doesFolderExist: (folderName) => _subfolders.contains(folderName),
      ),
    );
  }

  Future<void> _createFolder(String folderName) async {
    final folderPath = StudentFolderStyle.normalizeFolderPath(
      '$_browsingDir/$folderName',
    );
    await FileManager.createFolder(folderPath);
    if (!mounted) return;
    await _loadCurrentDirectory();
  }

  Future<void> _confirmMove() async {
    if (_isMoving || _isAllAlreadyInTarget) return;
    setState(() => _isMoving = true);

    try {
      await _oldExtensionsFuture;
      final targetDir = _effectiveTargetDir;
      final targetApiDir = StudentFolderStyle.toDirectoryApiPath(targetDir);

      for (var i = 0; i < _normalizedFiles.length; ++i) {
        if (_originalParentFolders[i] == targetDir) continue;
        final ext = _oldExtensions[i]
            ? Editor.extensionOldJson
            : Editor.extension;
        await FileManager.moveFile(
          '${_normalizedFiles[i]}$ext',
          '$targetApiDir${_originalFileNames[i]}$ext',
        );
      }

      widget.unselectNotes();
      if (!mounted) return;
      Navigator.of(context).pop();
    } finally {
      if (mounted) {
        setState(() => _isMoving = false);
      }
    }
  }

  List<String> get _breadcrumbSegments {
    if (_browsingDir.isEmpty) return const [];
    return _browsingDir.substring(1).split('/');
  }

  Widget _buildHeader(ColorScheme colorScheme) {
    return Padding(
      padding: const .fromLTRB(20, 18, 14, 12),
      child: Row(
        crossAxisAlignment: .center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              mainAxisSize: .min,
              children: [
                Text(
                  '移动文档',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: .w600,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _subtitleText,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            key: const ValueKey('move-dialog-new-folder-btn'),
            onPressed: _isMoving ? null : _openNewFolderDialog,
            style: TextButton.styleFrom(
              padding: const .symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 34),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: const RoundedRectangleBorder(
                borderRadius: .all(.circular(10)),
              ),
            ),
            icon: const Icon(Icons.create_new_folder_outlined, size: 17),
            label: const Text(
              '+ 新建',
              style: TextStyle(fontSize: 13, fontWeight: .w500),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBreadcrumbBar(ColorScheme colorScheme) {
    final segments = _breadcrumbSegments;
    return DecoratedBox(
      key: const ValueKey('move-dialog-breadcrumb'),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        border: Border.symmetric(
          horizontal: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.55),
            width: 0.75,
          ),
        ),
      ),
      child: SizedBox(
        height: 40,
        width: double.infinity,
        child: SingleChildScrollView(
          scrollDirection: .horizontal,
          padding: const .symmetric(horizontal: 14),
          child: Row(
            mainAxisSize: .min,
            children: [
              _BreadcrumbChip(
                key: const ValueKey('move-breadcrumb-root'),
                label: '全部笔记',
                isCurrent: segments.isEmpty,
                onTap: () => _navigateToDir(''),
              ),
              for (var i = 0; i < segments.length; ++i) ...[
                Padding(
                  padding: const .symmetric(horizontal: 2),
                  child: Text(
                    '›',
                    style: TextStyle(
                      fontSize: 14,
                      color: colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.7,
                      ),
                    ),
                  ),
                ),
                _BreadcrumbChip(
                  label: segments[i],
                  isCurrent: i == segments.length - 1,
                  onTap: () => _navigateToDir(
                    '/${segments.sublist(0, i + 1).join('/')}',
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildParentRow(ColorScheme colorScheme) {
    final parentDir = StudentFolderStyle.parentFolderOf(_browsingDir);
    final parentLabel = parentDir.isEmpty
        ? '全部笔记'
        : parentDir.substring(parentDir.lastIndexOf('/') + 1);

    return Material(
      type: .transparency,
      child: InkWell(
        onTap: () => _navigateToDir(parentDir),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const .symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHigh,
                    borderRadius: const .all(.circular(10)),
                  ),
                  child: SizedBox(
                    width: 34,
                    height: 34,
                    child: Icon(
                      Icons.subdirectory_arrow_left_rounded,
                      size: 18,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    mainAxisSize: .min,
                    children: [
                      Text(
                        '返回上一级',
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: .w500,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      Text(
                        '回到「$parentLabel」',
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
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(ColorScheme colorScheme) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const .symmetric(horizontal: 24, vertical: 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: constraints.maxHeight > 40
                  ? constraints.maxHeight - 40
                  : 0.0,
            ),
            child: Center(
              child: Column(
                mainAxisSize: .min,
                children: [
                  Icon(
                    Icons.folder_open_outlined,
                    size: 32,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.55),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '当前目录下暂无子文件夹，可直接移动到此处或新建文件夹',
                    textAlign: .center,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.45,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFolderList(ColorScheme colorScheme) {
    if (_isLoadingDir) {
      return const Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2.2),
        ),
      );
    }

    final showParentRow = _browsingDir.isNotEmpty;
    if (_subfolders.isEmpty) {
      if (!showParentRow) {
        return _buildEmptyState(colorScheme);
      }
      return Column(
        children: [
          _buildParentRow(colorScheme),
          Divider(
            height: 1,
            color: colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),
          Expanded(child: _buildEmptyState(colorScheme)),
        ],
      );
    }

    final totalCount = _subfolders.length + (showParentRow ? 1 : 0);
    return ValueListenableBuilder<String>(
      valueListenable: stows.folderColorsJson,
      builder: (context, _, _) {
        return ListView.separated(
          padding: const .symmetric(vertical: 4),
          itemCount: totalCount,
          separatorBuilder: (_, _) => Divider(
            height: 1,
            indent: 16,
            endIndent: 16,
            color: colorScheme.outlineVariant.withValues(alpha: 0.35),
          ),
          itemBuilder: (context, index) {
            if (showParentRow && index == 0) {
              return _buildParentRow(colorScheme);
            }
            final folder = _subfolders[showParentRow ? index - 1 : index];
            final folderPath = StudentFolderStyle.normalizeFolderPath(
              '$_browsingDir/$folder',
            );
            final isSelected = _selectedSubfolder == folder;
            final dotColor = StudentFolderStyle.dotColorFor(
              folderPath,
              colorScheme.primary,
            );
            final docCount = _recursiveDocCounts[folderPath] ?? 0;

            return _MoveFolderRow(
              folderName: folder,
              docCount: docCount,
              dotColor: dotColor,
              selected: isSelected,
              onTap: () => _handleFolderRowTap(folder),
              onEnter: () => _enterSubfolder(folder),
            );
          },
        );
      },
    );
  }

  Widget _buildFooter(ColorScheme colorScheme) {
    final targetLabel =
        '目标位置：${StudentFolderStyle.formatBreadcrumbLabel(_effectiveTargetDir)}';
    final alreadyInTarget = _isAllAlreadyInTarget;
    final renameWarning = alreadyInTarget ? null : _renameWarningText;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.55),
            width: 0.75,
          ),
        ),
      ),
      child: Padding(
        padding: const .fromLTRB(18, 12, 18, 14),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.75),
                borderRadius: const .all(.circular(10)),
              ),
              child: Padding(
                padding: const .symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.drive_file_move_outlined,
                      size: 16,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        targetLabel,
                        key: const ValueKey('move-dialog-target-label'),
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: .w500,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (alreadyInTarget) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 15,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '文档已在当前目录',
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ] else if (renameWarning != null) ...[
              const SizedBox(height: 8),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colorScheme.secondaryContainer.withValues(alpha: 0.65),
                  borderRadius: const .all(.circular(8)),
                ),
                child: Padding(
                  padding: const .symmetric(horizontal: 10, vertical: 6),
                  child: Row(
                    crossAxisAlignment: .start,
                    children: [
                      Padding(
                        padding: const .only(top: 1),
                        child: Icon(
                          Icons.info_outline_rounded,
                          size: 15,
                          color: colorScheme.onSecondaryContainer,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          renameWarning,
                          maxLines: 2,
                          overflow: .ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.35,
                            color: colorScheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                TextButton(
                  onPressed: _isMoving
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Align(
                    alignment: .centerRight,
                    child: FilledButton(
                      key: const ValueKey('move-dialog-confirm-btn'),
                      onPressed: (alreadyInTarget || _isMoving)
                          ? null
                          : _confirmMove,
                      child: Text(
                        _confirmButtonLabel,
                        maxLines: 1,
                        overflow: .ellipsis,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final screenHeight = MediaQuery.sizeOf(context).height;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final availableHeight = screenHeight - keyboardInset - 40;
    final maxDialogHeight = availableHeight >= 540.0
        ? 540.0
        : (availableHeight > 180.0 ? availableHeight : 180.0);

    return Dialog(
      insetPadding: const .symmetric(horizontal: 16, vertical: 20),
      shape: const RoundedRectangleBorder(
        borderRadius: .all(.circular(kSaberCardRadius)),
      ),
      clipBehavior: .antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 480, maxHeight: maxDialogHeight),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            _buildHeader(colorScheme),
            _buildBreadcrumbBar(colorScheme),
            Expanded(child: _buildFolderList(colorScheme)),
            _buildFooter(colorScheme),
          ],
        ),
      ),
    );
  }
}

class _BreadcrumbChip extends StatelessWidget {
  const new({
    super.key,
    required this.label,
    required this.isCurrent,
    required this.onTap,
  });

  final String label;
  final bool isCurrent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Material(
      type: .transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: const .all(.circular(6)),
        child: Padding(
          padding: const .symmetric(horizontal: 6, vertical: 5),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: isCurrent ? .w600 : .w400,
              color: isCurrent
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _MoveFolderRow extends StatelessWidget {
  const new({
    required this.folderName,
    required this.docCount,
    required this.dotColor,
    required this.selected,
    required this.onTap,
    required this.onEnter,
  });

  final String folderName;
  final int docCount;
  final Color dotColor;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onEnter;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final rowBg = selected
        ? colorScheme.primaryContainer.withValues(alpha: 0.55)
        : Colors.transparent;

    return ColoredBox(
      color: rowBg,
      child: Material(
        type: .transparency,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 54),
            child: Padding(
              padding: const .fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: selected
                          ? colorScheme.primary.withValues(alpha: 0.14)
                          : colorScheme.surfaceContainerHigh,
                      borderRadius: const .all(.circular(10)),
                    ),
                    child: SizedBox(
                      width: 34,
                      height: 34,
                      child: Icon(
                        Icons.folder_outlined,
                        size: 19,
                        color: selected
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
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
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      mainAxisSize: .min,
                      children: [
                        Text(
                          folderName,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: selected ? .w600 : .w500,
                            color: selected
                                ? colorScheme.primary
                                : colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          '$docCount 份文档',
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
                  if (selected)
                    Padding(
                      padding: const .only(right: 2),
                      child: Icon(
                        Icons.check_circle_rounded,
                        size: 18,
                        color: colorScheme.primary,
                      ),
                    ),
                  IconButton(
                    key: ValueKey('move-enter-$folderName'),
                    tooltip: '进入子文件夹',
                    onPressed: onEnter,
                    style: IconButton.styleFrom(
                      fixedSize: const Size(36, 36),
                      minimumSize: const Size(36, 36),
                      padding: .zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: colorScheme.onSurfaceVariant,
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
