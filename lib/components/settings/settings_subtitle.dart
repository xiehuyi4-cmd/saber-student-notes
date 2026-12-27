import 'package:material_ui/material_ui.dart';

class SettingsSubtitle extends StatelessWidget {
  const new({super.key, required this.subtitle});

  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const .only(top: 32, left: 4, right: 4, bottom: 10),
      child: Text(
        subtitle,
        style: TextStyle(
          color: dark ? const Color(0xff92cdbc) : const Color(0xff246958),
          fontSize: 16,
          fontWeight: .w600,
        ),
      ),
    );
  }
}
