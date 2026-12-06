import 'package:material_ui/material_ui.dart';
import 'package:saber/data/student_trash.dart';

class TrashDialog extends StatefulWidget {
  const new({super.key});

  @override
  State<TrashDialog> createState() => _TrashDialogState();
}

class _TrashDialogState extends State<TrashDialog> {
  late Future<List<TrashNoteItem>> itemsFuture = StudentTrash.listItems();

  void _reload() {
    setState(() {
      itemsFuture = StudentTrash.listItems();
    });
  }

  String _formatDate(DateTime dt) {
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${pad(dt.month)}-${pad(dt.day)} ${pad(dt.hour)}:${pad(dt.minute)}';
  }

  Future<void> _restore(TrashNoteItem item) async {
    final restored = await StudentTrash.restoreItem(item.id);
    if (!mounted) return;
    _reload();
    if (restored != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已恢复到 $restored')),
      );
    }
  }

  Future<void> _deleteForever(TrashNoteItem item) async {
    await StudentTrash.deletePermanently(item.id);
    if (mounted) _reload();
  }

  Future<void> _emptyTrash() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空回收站'),
        content: const Text('回收站中的所有笔记将被彻底永久删除，无法恢复，确认清空吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('彻底清空'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await StudentTrash.emptyTrash();
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Dialog(
      insetPadding: const .symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 560),
        child: Padding(
          padding: const .all(18),
          child: Column(
            children: [
              Row(
                children: [
                  const Icon(Icons.delete_outline, size: 22),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '回收站',
                      style: TextStyle(fontSize: 18, fontWeight: .bold),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _emptyTrash,
                    icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                    label: const Text('清空'),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const Divider(height: 16),
              Expanded(
                child: FutureBuilder<List<TrashNoteItem>>(
                  future: itemsFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == .waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final items = snapshot.data ?? const [];
                    if (items.isEmpty) {
                      return Center(
                        child: Text(
                          '回收站为空。\n删除的笔记会暂存在这里，支持随时一键还原。',
                          textAlign: .center,
                          style: TextStyle(color: colorScheme.onSurfaceVariant),
                        ),
                      );
                    }
                    return ListView.separated(
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final item = items[index];
                        return ListTile(
                          title: Text(
                            item.displayName,
                            maxLines: 1,
                            overflow: .ellipsis,
                          ),
                          subtitle: Text(
                            '原路径：${item.originalPath} · 删除于 ${_formatDate(item.deletedAt)}',
                            maxLines: 2,
                            overflow: .ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: Row(
                            mainAxisSize: .min,
                            children: [
                              FilledButton.tonal(
                                onPressed: () => _restore(item),
                                child: const Text('还原'),
                              ),
                              const SizedBox(width: 4),
                              IconButton(
                                tooltip: '彻底删除',
                                icon: Icon(
                                  Icons.delete_forever_outlined,
                                  color: colorScheme.error,
                                ),
                                onPressed: () => _deleteForever(item),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
