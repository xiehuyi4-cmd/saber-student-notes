import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/components/theming/tactile_press.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/student_ai/study_review_store.dart';
import 'package:saber/pages/editor/editor.dart';

/// Clean offline local study profile card that replaces the legacy Nextcloud
/// account banner in Settings. Stores nickname, motto, and optional local
/// avatar image purely on-device with live note/mistake counts and 1-tap backup.
class LocalStudyProfileCard extends StatefulHookWidget {
  const new({super.key, this.onBackup});

  final VoidCallback? onBackup;

  @override
  State<LocalStudyProfileCard> createState() => _LocalStudyProfileCardState();
}

class _LocalStudyProfileCardState extends State<LocalStudyProfileCard> {
  var _noteCount = 0;
  var _mistakeCount = 0;
  var _pendingMistakeCount = 0;

  @override
  void initState() {
    super.initState();
    StudyReviewStore.revision.addListener(_loadStats);
    _loadStats();
  }

  @override
  void dispose() {
    StudyReviewStore.revision.removeListener(_loadStats);
    super.dispose();
  }

  Future<void> _loadStats() async {
    try {
      final files = await FileManager.getAllFiles();
      final notes = files
          .where((path) => !Editor.isReservedPath(path))
          .toSet()
          .length;
      final items = await StudyReviewStore.loadAll();
      final pending = items
          .where((e) => e.mastery != StudyMastery.mastered)
          .length;
      if (!mounted) return;
      setState(() {
        _noteCount = notes;
        _mistakeCount = items.length;
        _pendingMistakeCount = pending;
      });
    } catch (_) {
      // Ignore stats read errors in headless tests or restricted storage.
    }
  }

  Future<String?> _pickAndStoreAvatar() async {
    final picked = await FilePicker.pickFiles(type: FileType.image);
    if (picked.isEmpty) return null;
    final bytes = await picked.first.readAsBytes();
    if (bytes.isEmpty) return null;
    final supportDir = await getApplicationSupportDirectory();
    final avatarDir = Directory(p.join(supportDir.path, 'student_profile'));
    if (!avatarDir.existsSync()) {
      await avatarDir.create(recursive: true);
    }
    final ts = DateTime.now().millisecondsSinceEpoch;
    final dest = File(p.join(avatarDir.path, 'avatar_$ts.png'));
    await dest.writeAsBytes(bytes, flush: true);

    // Clean up previous avatar file if any.
    final oldPath = stows.localProfileAvatarPath.value;
    if (oldPath != null && oldPath != dest.path) {
      try {
        final oldFile = File(oldPath);
        if (oldFile.existsSync()) oldFile.deleteSync();
      } catch (_) {}
    }
    return dest.path;
  }

  Future<void> _openEditDialog(BuildContext context) async {
    final nameController = TextEditingController(
      text: stows.localProfileName.value,
    );
    final bioController = TextEditingController(
      text: stows.localProfileBio.value,
    );
    var draftAvatar = stows.localProfileAvatarPath.value;

    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (dialogCtx) => StatefulBuilder(
          builder: (ctx, setDialogState) {
            final cs = ColorScheme.of(ctx);
            final hasAvatar =
                draftAvatar != null &&
                draftAvatar!.isNotEmpty &&
                File(draftAvatar!).existsSync();
            return AlertDialog(
              titlePadding: const .fromLTRB(24, 24, 24, 8),
              contentPadding: const .fromLTRB(24, 12, 24, 16),
              actionsPadding: const .fromLTRB(24, 0, 24, 20),
              title: const Text(
                '编辑本地学习档案',
                style: TextStyle(fontSize: 17, fontWeight: .w600),
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: .min,
                    crossAxisAlignment: .start,
                    children: [
                      Row(
                        children: [
                          _AvatarBox(
                            size: 56,
                            avatarPath: hasAvatar ? draftAvatar : null,
                            name: nameController.text,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () async {
                                    final savedPath =
                                        await _pickAndStoreAvatar();
                                    if (savedPath != null) {
                                      setDialogState(
                                        () => draftAvatar = savedPath,
                                      );
                                    }
                                  },
                                  icon: const Icon(
                                    Icons.photo_library_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('更换头像'),
                                ),
                                if (hasAvatar)
                                  TextButton(
                                    onPressed: () =>
                                        setDialogState(() => draftAvatar = null),
                                    child: Text(
                                      '恢复默认',
                                      style: TextStyle(
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Text(
                        '昵称',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: .w500,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: nameController,
                        maxLength: 20,
                        onChanged: (_) => setDialogState(() {}),
                        decoration: const InputDecoration(
                          counterText: '',
                          hintText: '例如：小林的笔记本',
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '学习签名',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: .w500,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: bioController,
                        maxLength: 40,
                        decoration: const InputDecoration(
                          counterText: '',
                          hintText: '离线专注 · 数据安全保存在本机',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx, false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogCtx, true),
                  child: const Text('保存'),
                ),
              ],
            );
          },
        ),
      );
      if (saved == true) {
        final nextName = nameController.text.trim();
        final nextBio = bioController.text.trim();
        stows.localProfileName.value = nextName.isEmpty ? '我的学习笔记' : nextName;
        stows.localProfileBio.value = nextBio.isEmpty
            ? '离线专注 · 数据安全保存在本机'
            : nextBio;
        stows.localProfileAvatarPath.value = draftAvatar;
      }
    } finally {
      nameController.dispose();
      bioController.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;
    final name = useValueListenable(stows.localProfileName);
    final bio = useValueListenable(stows.localProfileBio);
    final avatarPath = useValueListenable(stows.localProfileAvatarPath);
    final hasAvatar =
        avatarPath != null &&
        avatarPath.isNotEmpty &&
        File(avatarPath).existsSync();

    final primaryBtnBg = isDark ? SaberTheme.darkInk : SaberTheme.lightInk;
    final primaryBtnFg = isDark ? SaberTheme.darkCanvas : SaberTheme.lightSurface;

    return Padding(
      padding: const .fromLTRB(16, 8, 16, 8),
      child: DecoratedBox(
        key: const ValueKey('local-study-profile-card'),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: const .all(.circular(kSaberCardRadius)),
          border: isDark
              ? Border.all(
                  color: colorScheme.onSurface.withValues(alpha: 0.08),
                  width: 0.75,
                )
              : null,
          boxShadow: isDark ? null : kSaberSoftShadow,
        ),
        child: Padding(
          padding: const .all(20),
          child: Column(
            crossAxisAlignment: .start,
            children: [
              Row(
                children: [
                  TactilePress(
                    onTap: () => _openEditDialog(context),
                    child: _AvatarBox(
                      size: 56,
                      avatarPath: hasAvatar ? avatarPath : null,
                      name: name,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: .ellipsis,
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: .w600,
                                  letterSpacing: -0.25,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const .symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: colorScheme.surfaceContainerHigh,
                                borderRadius: const .all(
                                  .circular(kSaberCardRadius),
                                ),
                              ),
                              child: Text(
                                '离线本机',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: .w500,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          bio,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  TactilePress(
                    child: TextButton.icon(
                      key: const ValueKey('local-profile-edit-btn'),
                      onPressed: () => _openEditDialog(context),
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('编辑'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const .symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHigh.withValues(
                    alpha: 0.65,
                  ),
                  borderRadius: const .all(.circular(kSaberCardRadius)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 20,
                        runSpacing: 8,
                        children: [
                          _StatMetric(
                            label: '已存笔记',
                            value: '$_noteCount 篇',
                          ),
                          _StatMetric(
                            label: '错题归档',
                            value: _pendingMistakeCount > 0
                                ? '$_mistakeCount 道（$_pendingMistakeCount 待复盘）'
                                : '$_mistakeCount 道',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (widget.onBackup != null)
                      TactilePress(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: primaryBtnBg,
                            borderRadius: const .all(
                              .circular(kSaberCardRadius),
                            ),
                          ),
                          child: Material(
                            type: .transparency,
                            child: InkWell(
                              borderRadius: const .all(
                                .circular(kSaberCardRadius),
                              ),
                              onTap: widget.onBackup,
                              child: Padding(
                                padding: const .symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                child: Row(
                                  mainAxisSize: .min,
                                  children: [
                                    Icon(
                                      Icons.archive_outlined,
                                      size: 15,
                                      color: primaryBtnFg,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '本地备份',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: .w500,
                                        color: primaryBtnFg,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AvatarBox extends StatelessWidget {
  const new({
    required this.size,
    required this.avatarPath,
    required this.name,
  });

  final double size;
  final String? avatarPath;
  final String name;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final trimmed = name.trim();
    final initial = trimmed.isNotEmpty
        ? String.fromCharCode(trimmed.runes.first)
        : '';

    return ClipRRect(
      borderRadius: const .all(.circular(kSaberCardRadius)),
      child: SizedBox(
        width: size,
        height: size,
        child: avatarPath != null
            ? Image.file(File(avatarPath!), fit: .cover)
            : ColoredBox(
                color: colorScheme.primaryContainer,
                child: Center(
                  child: initial.isNotEmpty
                      ? Text(
                          initial,
                          style: TextStyle(
                            fontSize: size * 0.4,
                            fontWeight: .w600,
                            color: colorScheme.primary,
                          ),
                        )
                      : Icon(
                          Icons.person_outline,
                          size: size * 0.5,
                          color: colorScheme.primary,
                        ),
                ),
              ),
      ),
    );
  }
}

class _StatMetric extends StatelessWidget {
  const new({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: .w600,
            color: colorScheme.onSurface,
          ),
        ),
      ],
    );
  }
}
