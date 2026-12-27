import 'package:material_ui/material_ui.dart';
import 'package:saber/i18n/strings.g.dart';

class NoFiles extends StatelessWidget {
  const new({super.key});
  @override
  Widget build(BuildContext context) {
    final textTheme = TextTheme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 58),
        child: Column(
          mainAxisAlignment: .center,
          children: [
            Icon(
              Icons.menu_book_outlined,
              size: 38,
              color: ColorScheme.of(context).onSurfaceVariant,
            ),
            const SizedBox(height: 18),
            Text(
              t.home.noFiles,
              textAlign: TextAlign.center,
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              t.home.createNewNote,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: ColorScheme.of(context).onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
