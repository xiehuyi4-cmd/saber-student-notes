import 'package:material_ui/material_ui.dart';

/// Empty shelf with the same actions and spacing as a filled one.
class const Welcome({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final dark = Theme.brightnessOf(context) == .dark;
    final ink = dark ? const Color(0xFF96CCBC) : const Color(0xFF246958);
    return Padding(
      padding: const .symmetric(vertical: 48),
      child: Column(
        mainAxisSize: .min,
        children: [
          Icon(Icons.auto_stories_outlined, size: 40, color: ink),
          const SizedBox(height: 18),
          const Text('还没有笔记', textAlign: .center,
              style: TextStyle(fontSize: 20, fontWeight: .w600)),
          const SizedBox(height: 8),
          Text('新建笔记或导入 PDF，开始书写', textAlign: .center,
              style: TextStyle(color: ColorScheme.of(context).onSurfaceVariant, fontSize: 14)),
        ],
      ),
    );
  }
}
