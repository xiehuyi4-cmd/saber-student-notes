import 'package:material_ui/material_ui.dart';
import 'package:saber/data/student_folder_style.dart';

/// Courses are ordinary folders. Existing subjects need no migration.
class CourseFolderDialog extends StatefulWidget {
  const new({super.key, this.terms = const []});

  final List<String> terms;

  static String? coursePath(String term, String subject, String chapter) {
    if (subject.trim().isEmpty) return null;
    final parts = [term, subject, chapter].map((v) => v.trim()).where((v) => v.isNotEmpty);
    for (final p in parts) {
      if (p.startsWith('.') || p.endsWith('.') || p.length > 72 ||
          RegExp(r'[\\/:*?"<>|\x00-\x1f]').hasMatch(p)) return null;
    }
    return '/${parts.join('/')}';
  }

  @override
  State<CourseFolderDialog> createState() => _CourseFolderDialogState();
}

class _CourseFolderDialogState extends State<CourseFolderDialog> {
  final term = TextEditingController();
  final subject = TextEditingController();
  final chapter = TextEditingController();
  var selected = StudentFolderStyle.palette[1].color;
  String? error;

  @override
  void dispose() {
    term.dispose();
    subject.dispose();
    chapter.dispose();
    super.dispose();
  }

  void _create() {
    final path = CourseFolderDialog.coursePath(term.text, subject.text, chapter.text);
    if (path == null) {
      setState(() => error = '请填写课程名称，避免路径符号和过长的名称。');
      return;
    }
    Navigator.pop(context, (path: path, color: selected));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('新建课程'),
      scrollable: true,
      content: SizedBox(width: 390, child: Column(
        crossAxisAlignment: .start,
        children: [
          TextField(
            controller: term, textInputAction: .next,
            decoration: InputDecoration(
              labelText: '学期（可选）', hintText: '大二 · 上学期',
              suffixIcon: widget.terms.isEmpty ? null : PopupMenuButton<String>(
                icon: const Icon(Icons.expand_more), tooltip: '选用已有上级目录',
                onSelected: (v) => term.text = v,
                itemBuilder: (_) => [
                  for (final name in widget.terms) PopupMenuItem(value: name, child: Text(name)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: subject, autofocus: true, textInputAction: .next,
            decoration: InputDecoration(labelText: '课程', hintText: '理论力学', errorText: error),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: chapter, onSubmitted: (_) => _create(),
            decoration: const InputDecoration(labelText: '章节（可选）', hintText: '第 1 章 · 受力分析'),
          ),
          const SizedBox(height: 18),
          Wrap(spacing: 4, children: [
            for (final swatch in StudentFolderStyle.palette)
              IconButton(
                tooltip: swatch.name,
                onPressed: () => setState(() => selected = swatch.color),
                icon: Icon(selected == swatch.color ? Icons.check_circle : Icons.circle, color: swatch.color),
              ),
          ]),
          const Text('按学期、课程、章节建立目录。后续可在课程里新建更多章节。'),
        ],
      )),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(onPressed: _create, child: const Text('创建并打开')),
      ],
    );
  }
}
