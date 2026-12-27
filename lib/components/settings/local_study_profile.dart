import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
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
    return dest.path;
  }

  Future<void> _openEditDialog(BuildContext context) async {
    final oldAvatarPath = stows.localProfileAvatarPath.value;
    final result = await showDialog<_LocalProfileDraft>(
      context: context,
      builder: (_) => _EditLocalProfileDialog(
        initialName: stows.localProfileName.value,
        initialBio: stows.localProfileBio.value,
        initialAvatarPath: oldAvatarPath,
        onPickAvatar: _pickAndStoreAvatar,
      ),
    );
    if (result == null) return;

    stows.localProfileName.value = result.name.isEmpty ? '我的学习笔记' : result.name;
    stows.localProfileBio.value = result.bio.isEmpty
        ? '离线专注 · 数据安全保存在本机'
        : result.bio;
    stows.localProfileAvatarPath.value = result.avatarPath;

    if (oldAvatarPath != null && oldAvatarPath != result.avatarPath) {
      try {
        final oldFile = File(oldAvatarPath);
        if (oldFile.existsSync()) oldFile.deleteSync();
      } catch (_) {}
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

    final accent = isDark ? const Color(0xff92cdbc) : const Color(0xff246958);
    final secondary = TextStyle(
      fontSize: 13,
      color: colorScheme.onSurfaceVariant,
    );
    return Padding(
      key: const ValueKey('local-study-profile-card'),
      padding: const EdgeInsets.fromLTRB(18, 18, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TactilePress(
                onTap: () => _openEditDialog(context),
                child: _AvatarBox(
                  size: 48,
                  avatarPath: hasAvatar ? avatarPath : null,
                  name: name,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      bio,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: secondary,
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const ValueKey('local-profile-edit-btn'),
                tooltip: '编辑',
                onPressed: () => _openEditDialog(context),
                icon: Icon(Icons.edit_outlined, size: 19, color: accent),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('离线本机', style: secondary),
              Text('$_noteCount 篇笔记', style: secondary),
              Text(
                _pendingMistakeCount > 0
                    ? '$_mistakeCount 道错题 · $_pendingMistakeCount 待复盘'
                    : '$_mistakeCount 道错题',
                style: secondary,
              ),
              if (widget.onBackup != null)
                TextButton.icon(
                  onPressed: widget.onBackup,
                  style: TextButton.styleFrom(foregroundColor: accent),
                  icon: const Icon(Icons.archive_outlined, size: 17),
                  label: const Text('本地备份'),
                ),
            ],
          ),
        ],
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

class _LocalProfileDraft {
  const new({
    required this.name,
    required this.bio,
    required this.avatarPath,
  });

  final String name;
  final String bio;
  final String? avatarPath;
}

class _EditLocalProfileDialog extends StatefulWidget {
  const new({
    required this.initialName,
    required this.initialBio,
    required this.initialAvatarPath,
    required this.onPickAvatar,
  });

  final String initialName;
  final String initialBio;
  final String? initialAvatarPath;
  final Future<String?> Function() onPickAvatar;

  @override
  State<_EditLocalProfileDialog> createState() =>
      _EditLocalProfileDialogState();
}

class _EditLocalProfileDialogState extends State<_EditLocalProfileDialog> {
  late final _nameController = TextEditingController(text: widget.initialName);
  late final _bioController = TextEditingController(text: widget.initialBio);
  late var _draftAvatar = widget.initialAvatarPath;

  @override
  void dispose() {
    _nameController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = ColorScheme.of(context);
    final hasAvatar =
        _draftAvatar != null &&
        _draftAvatar!.isNotEmpty &&
        File(_draftAvatar!).existsSync();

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
                    avatarPath: hasAvatar ? _draftAvatar : null,
                    name: _nameController.text,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () async {
                            final savedPath = await widget.onPickAvatar();
                            if (!mounted || savedPath == null) return;
                            setState(() => _draftAvatar = savedPath);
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
                                setState(() => _draftAvatar = null),
                            child: Text(
                              '恢复默认',
                              style: TextStyle(color: cs.onSurfaceVariant),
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
                controller: _nameController,
                maxLength: 20,
                onChanged: (_) => setState(() {}),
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
                controller: _bioController,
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
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            _LocalProfileDraft(
              name: _nameController.text.trim(),
              bio: _bioController.text.trim(),
              avatarPath: _draftAvatar,
            ),
          ),
          child: const Text('保存'),
        ),
      ],
    );
  }
}
