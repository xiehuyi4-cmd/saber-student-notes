import 'package:flutter_math_fork/flutter_math.dart';
import 'package:material_ui/material_ui.dart';

/// Render delimited LaTeX while keeping unsupported expressions visible.
class StudyResultView extends StatelessWidget {
  const new({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final expressions = RegExp(r'\$\$([\s\S]+?)\$\$|\\\[([\s\S]+?)\\\]|\\\((.+?)\\\)|\$([^\$\n]+?)\$');
    final pieces = <InlineSpan>[];
    var cursor = 0;
    for (final match in expressions.allMatches(text)) {
      if (match.start > cursor) pieces.add(TextSpan(text: text.substring(cursor, match.start)));
      final tex = match.group(1) ?? match.group(2) ?? match.group(3) ?? match.group(4)!;
      pieces.add(WidgetSpan(alignment: PlaceholderAlignment.middle, child: Math.tex(
        tex,
        onErrorFallback: (_) => Text(match.group(0)!),
      )));
      cursor = match.end;
    }
    if (cursor < text.length) pieces.add(TextSpan(text: text.substring(cursor)));
    return Text.rich(TextSpan(children: pieces));
  }
}
