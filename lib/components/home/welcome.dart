import 'package:material_ui/material_ui.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/i18n/strings.g.dart';

class const Welcome({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;

    return Center(
      child: Padding(
        padding: const .symmetric(horizontal: 32, vertical: 64),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            padding: const .symmetric(horizontal: 32, vertical: 40),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: const .all(.circular(kSaberCardRadius)),
              boxShadow: isDark ? null : kSaberSoftShadow,
            ),
            child: Column(
              mainAxisSize: .min,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: const .all(.circular(kSaberCardRadius)),
                  ),
                  child: Icon(
                    Icons.edit_note_outlined,
                    size: 28,
                    color: colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  t.home.welcome,
                  textAlign: .center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: .w600,
                    letterSpacing: -0.3,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  t.home.createNewNote,
                  textAlign: .center,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.6,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
