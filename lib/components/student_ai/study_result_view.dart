import 'package:flutter_math_fork/flutter_math.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/student_ai/study_latex.dart';

/// Rich zero-dependency Markdown + LaTeX renderer tailored for AI mistake
/// explanations and knowledge summaries:
/// - Renders headings (`#`–`####`), bold, italic, inline code, bullets,
///   numbered lists, blockquotes, horizontal rules, fenced code, and tables.
/// - Renders pure-ASCII LaTeX via `flutter_math_fork` (`Math.tex`) with
///   horizontally scrollable display equations (`$$...$$` / `\[...\]`).
/// - Automatically sanitizes LLM LaTeX quirks and converts CJK-embedded or
///   unparseable formulas into clean Unicode math so answers never show tofu
///   boxes or garbled raw markup.
class StudyResultView extends StatelessWidget {
  const new({super.key, required this.text});

  final String text;

  static final _inlineMathOrStylePattern = RegExp(
    r'\$\$([\s\S]+?)\$\$'
    r'|\\\[([\s\S]+?)\\\]'
    r'|\\\((.+?)\\\)'
    r'|\$([^\$\n]+?)\$'
    r'|`([^`\n]+?)`'
    r'|\*\*([^*\n]+?)\*\*'
    r'|__([^_\n]+?)__'
    r'|\*([^*\n]+?)\*',
  );

  static String _cleanInput(String raw) => raw
      .replaceAll('\uFEFF', '')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');

  @override
  Widget build(BuildContext context) {
    final cleaned = _cleanInput(text).trim();
    if (cleaned.isEmpty) return const SizedBox.shrink();

    final blocks = _parseBlocks(cleaned);
    if (blocks.length == 1 && blocks.first is _ParagraphBlock) {
      return _buildRichInline(
        context,
        (blocks.first as _ParagraphBlock).text,
      );
    }

    return Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      children: [
        for (var i = 0; i < blocks.length; i++) ...[
          if (i > 0) SizedBox(height: _spacingBefore(blocks[i])),
          _buildBlock(context, blocks[i]),
        ],
      ],
    );
  }

  double _spacingBefore(_MdBlock block) => switch (block) {
    _HeadingBlock() => 12,
    _DividerBlock() => 8,
    _DisplayMathBlock() => 10,
    _CodeBlock() => 10,
    _TableBlock() => 10,
    _QuoteBlock() => 8,
    _ListItemBlock() => 5,
    _ParagraphBlock() => 8,
  };

  Widget _buildBlock(BuildContext context, _MdBlock block) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final baseStyle =
        theme.textTheme.bodyMedium?.copyWith(
          height: 1.65,
          letterSpacing: 0.15,
          color: colorScheme.onSurface,
        ) ??
        TextStyle(
          fontSize: 14.5,
          height: 1.65,
          letterSpacing: 0.15,
          color: colorScheme.onSurface,
        );

    return switch (block) {
      _HeadingBlock(:final level, :final text) => Padding(
        padding: const .only(top: 2, bottom: 2),
        child: _buildRichInline(
          context,
          text,
          style: baseStyle.copyWith(
            fontSize: switch (level) {
              1 => 17.5,
              2 => 16.0,
              3 => 15.0,
              _ => 14.5,
            },
            fontWeight: .w700,
            color: level <= 2 ? colorScheme.primary : colorScheme.onSurface,
            height: 1.35,
          ),
        ),
      ),
      _DividerBlock() => Divider(
        height: 12,
        thickness: 1,
        color: colorScheme.outlineVariant,
      ),
      _DisplayMathBlock(:final tex) => _buildDisplayMath(
        context,
        tex,
        baseStyle,
      ),
      _CodeBlock(:final code) => Container(
        width: double.infinity,
        padding: const .all(10),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
          borderRadius: const .all(.circular(8)),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.7),
          ),
        ),
        child: SingleChildScrollView(
          scrollDirection: .horizontal,
          child: SelectableText(
            code,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 12.5,
              height: 1.45,
              color: colorScheme.onSurface,
            ),
          ),
        ),
      ),
      _QuoteBlock(:final text) => Container(
        width: double.infinity,
        padding: const .fromLTRB(12, 8, 12, 8),
        decoration: BoxDecoration(
          color: colorScheme.primaryContainer.withValues(alpha: 0.25),
          borderRadius: const .all(.circular(8)),
          border: Border(
            left: BorderSide(color: colorScheme.primary, width: 3),
          ),
        ),
        child: _buildRichInline(
          context,
          text,
          style: baseStyle.copyWith(color: colorScheme.onSurfaceVariant),
        ),
      ),
      _ListItemBlock(:final marker, :final text, :final indent) => Padding(
        padding: EdgeInsets.only(left: indent * 14.0),
        child: Row(
          crossAxisAlignment: .start,
          children: [
            SizedBox(
              width: marker.length > 2 ? 28 : 20,
              child: Text(
                marker,
                style: baseStyle.copyWith(
                  fontWeight: .w700,
                  color: colorScheme.primary,
                ),
              ),
            ),
            Expanded(
              child: _buildRichInline(context, text, style: baseStyle),
            ),
          ],
        ),
      ),
      _TableBlock(:final headers, :final rows) => _buildTable(
        context,
        headers,
        rows,
        baseStyle,
      ),
      _ParagraphBlock(:final text) => _buildRichInline(
        context,
        text,
        style: baseStyle,
      ),
    };
  }

  Widget _buildDisplayMath(
    BuildContext context,
    String rawTex,
    TextStyle baseStyle,
  ) {
    final colorScheme = ColorScheme.of(context);
    final sanitized = sanitizeLatexForKatex(rawTex);
    final useFallback =
        sanitized.isEmpty || containsCjkOrUnsupportedForKatex(sanitized);

    Widget content;
    if (useFallback) {
      content = SelectableText(
        latexToReadableUnicode(rawTex),
        style: baseStyle.copyWith(
          fontSize: 15.5,
          fontWeight: .w500,
          letterSpacing: 0.2,
        ),
      );
    } else {
      content = Math.tex(
        sanitized,
        mathStyle: MathStyle.display,
        textStyle: baseStyle.copyWith(fontSize: 15.5),
        onErrorFallback: (_) => SelectableText(
          latexToReadableUnicode(rawTex),
          style: baseStyle.copyWith(fontSize: 15.0, fontWeight: .w500),
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const .symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.6),
        borderRadius: const .all(.circular(kSaberCardRadius)),
      ),
      child: SingleChildScrollView(
        scrollDirection: .horizontal,
        child: content,
      ),
    );
  }

  Widget _buildTable(
    BuildContext context,
    List<String> headers,
    List<List<String>> rows,
    TextStyle baseStyle,
  ) {
    final colorScheme = ColorScheme.of(context);
    final colCount = headers.length;
    return SingleChildScrollView(
      scrollDirection: .horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(
          color: colorScheme.outlineVariant,
          borderRadius: const .all(.circular(8)),
        ),
        children: [
          TableRow(
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.7),
            ),
            children: [
              for (final h in headers)
                Padding(
                  padding: const .symmetric(horizontal: 10, vertical: 7),
                  child: _buildRichInline(
                    context,
                    h,
                    style: baseStyle.copyWith(
                      fontWeight: .w700,
                      fontSize: 13.5,
                    ),
                  ),
                ),
            ],
          ),
          for (final row in rows)
            TableRow(
              children: [
                for (var c = 0; c < colCount; c++)
                  Padding(
                    padding: const .symmetric(horizontal: 10, vertical: 6),
                    child: _buildRichInline(
                      context,
                      c < row.length ? row[c] : '',
                      style: baseStyle.copyWith(fontSize: 13.5),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildRichInline(
    BuildContext context,
    String source, {
    TextStyle? style,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final effectiveStyle =
        style ??
        theme.textTheme.bodyMedium?.copyWith(
          height: 1.65,
          letterSpacing: 0.15,
          color: colorScheme.onSurface,
        ) ??
        TextStyle(
          fontSize: 14.5,
          height: 1.65,
          letterSpacing: 0.15,
          color: colorScheme.onSurface,
        );

    final spans = _buildInlineSpans(
      context,
      source,
      effectiveStyle,
      allowStyleNesting: true,
    );
    return Text.rich(TextSpan(style: effectiveStyle, children: spans));
  }

  List<InlineSpan> _buildInlineSpans(
    BuildContext context,
    String source,
    TextStyle effectiveStyle, {
    required bool allowStyleNesting,
  }) {
    final colorScheme = ColorScheme.of(context);
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in _inlineMathOrStylePattern.allMatches(source)) {
      if (match.start > cursor) {
        spans.add(
          TextSpan(
            text: source.substring(cursor, match.start),
            style: effectiveStyle,
          ),
        );
      }
      final mathTex =
          match.group(1) ??
          match.group(2) ??
          match.group(3) ??
          match.group(4);
      if (mathTex != null) {
        final sanitized = sanitizeLatexForKatex(mathTex);
        if (sanitized.isEmpty || containsCjkOrUnsupportedForKatex(sanitized)) {
          spans.add(
            TextSpan(
              text: latexToReadableUnicode(mathTex),
              style: effectiveStyle.copyWith(
                fontWeight: .w500,
                color: colorScheme.primary,
              ),
            ),
          );
        } else {
          spans.add(
            WidgetSpan(
              alignment: .middle,
              child: Padding(
                padding: const .symmetric(horizontal: 1.5),
                child: Math.tex(
                  sanitized,
                  mathStyle: MathStyle.text,
                  textStyle: effectiveStyle,
                  onErrorFallback: (_) => Text(
                    latexToReadableUnicode(mathTex),
                    style: effectiveStyle.copyWith(
                      fontWeight: .w500,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ),
          );
        }
      } else if (match.group(5) != null) {
        spans.add(
          WidgetSpan(
            alignment: .middle,
            child: Container(
              padding: const .symmetric(horizontal: 5, vertical: 1),
              margin: const .symmetric(horizontal: 1),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.75,
                ),
                borderRadius: const .all(.circular(5)),
              ),
              child: Text(
                match.group(5)!,
                style: effectiveStyle.copyWith(
                  fontFamily: 'monospace',
                  fontSize: (effectiveStyle.fontSize ?? 14.5) - 1.0,
                ),
              ),
            ),
          ),
        );
      } else if (match.group(6) != null || match.group(7) != null) {
        final inner = match.group(6) ?? match.group(7)!;
        final boldStyle = effectiveStyle.copyWith(fontWeight: .w700);
        if (allowStyleNesting &&
            (inner.contains(r'$') || inner.contains(r'\(') || inner.contains('`'))) {
          spans.addAll(
            _buildInlineSpans(
              context,
              inner,
              boldStyle,
              allowStyleNesting: false,
            ),
          );
        } else {
          spans.add(TextSpan(text: inner, style: boldStyle));
        }
      } else if (match.group(8) != null) {
        final inner = match.group(8)!;
        final italicStyle = effectiveStyle.copyWith(fontStyle: .italic);
        if (allowStyleNesting &&
            (inner.contains(r'$') || inner.contains(r'\(') || inner.contains('`'))) {
          spans.addAll(
            _buildInlineSpans(
              context,
              inner,
              italicStyle,
              allowStyleNesting: false,
            ),
          );
        } else {
          spans.add(TextSpan(text: inner, style: italicStyle));
        }
      }
      cursor = match.end;
    }
    if (cursor < source.length) {
      spans.add(TextSpan(text: source.substring(cursor), style: effectiveStyle));
    }
    return spans;
  }

  static List<_MdBlock> _parseBlocks(String input) {
    final lines = input.split('\n');
    final blocks = <_MdBlock>[];
    var i = 0;

    bool isTableSeparator(String line) =>
        RegExp(r'^\s*\|?(\s*:?-{2,}:?\s*\|)+\s*:?-{2,}:?\s*\|?\s*$')
            .hasMatch(line);

    List<String> splitTableRow(String line) {
      var trimmed = line.trim();
      if (trimmed.startsWith('|')) trimmed = trimmed.substring(1);
      if (trimmed.endsWith('|')) {
        trimmed = trimmed.substring(0, trimmed.length - 1);
      }
      return trimmed.split('|').map((cell) => cell.trim()).toList();
    }

    while (i < lines.length) {
      final rawLine = lines[i];
      final trimmed = rawLine.trim();

      if (trimmed.isEmpty) {
        i++;
        continue;
      }

      // Fenced code block: ```...```
      if (trimmed.startsWith('```')) {
        final codeBuf = StringBuffer();
        i++;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          if (codeBuf.isNotEmpty) codeBuf.writeln();
          codeBuf.write(lines[i]);
          i++;
        }
        if (i < lines.length) i++;
        blocks.add(_CodeBlock(codeBuf.toString()));
        continue;
      }

      // Display math block: $$...$$ or \[...\]
      if (trimmed.startsWith(r'$$') || trimmed.startsWith(r'\[')) {
        final isDollar = trimmed.startsWith(r'$$');
        final closeToken = isDollar ? r'$$' : r'\]';
        final afterOpen = trimmed.substring(2).trim();
        if (afterOpen.endsWith(closeToken) &&
            afterOpen.length > closeToken.length) {
          final inner =
              afterOpen.substring(0, afterOpen.length - closeToken.length).trim();
          blocks.add(_DisplayMathBlock(inner));
          i++;
          continue;
        }
        final mathBuf = StringBuffer();
        if (afterOpen.isNotEmpty) mathBuf.write(afterOpen);
        i++;
        while (i < lines.length) {
          final l = lines[i].trim();
          if (l.endsWith(closeToken)) {
            final beforeClose =
                l.substring(0, l.length - closeToken.length).trim();
            if (beforeClose.isNotEmpty) {
              if (mathBuf.isNotEmpty) mathBuf.writeln();
              mathBuf.write(beforeClose);
            }
            i++;
            break;
          }
          if (mathBuf.isNotEmpty) mathBuf.writeln();
          mathBuf.write(l);
          i++;
        }
        blocks.add(_DisplayMathBlock(mathBuf.toString().trim()));
        continue;
      }

      // Horizontal rule
      if (RegExp(r'^(\-{3,}|\*{3,}|_{3,})$').hasMatch(trimmed)) {
        blocks.add(const _DividerBlock());
        i++;
        continue;
      }

      // Heading: # / ## / ### / ####
      final headingMatch = RegExp(r'^(#{1,4})\s+(.+)$').firstMatch(trimmed);
      if (headingMatch != null) {
        blocks.add(
          _HeadingBlock(
            headingMatch.group(1)!.length,
            headingMatch.group(2)!.trim(),
          ),
        );
        i++;
        continue;
      }

      // Blockquote: > ...
      if (trimmed.startsWith('>')) {
        final quoteBuf = StringBuffer();
        while (i < lines.length && lines[i].trim().startsWith('>')) {
          final stripped = lines[i].trim().replaceFirst(RegExp(r'^>\s?'), '');
          if (quoteBuf.isNotEmpty) quoteBuf.writeln();
          quoteBuf.write(stripped);
          i++;
        }
        blocks.add(_QuoteBlock(quoteBuf.toString().trim()));
        continue;
      }

      // Markdown table: header row + separator row
      if (trimmed.contains('|') &&
          i + 1 < lines.length &&
          isTableSeparator(lines[i + 1])) {
        final headers = splitTableRow(trimmed);
        i += 2;
        final rows = <List<String>>[];
        while (i < lines.length &&
            lines[i].trim().isNotEmpty &&
            lines[i].contains('|')) {
          rows.add(splitTableRow(lines[i]));
          i++;
        }
        if (headers.isNotEmpty) {
          blocks.add(_TableBlock(headers, rows));
          continue;
        }
      }

      // Unordered list item: - / * / •
      final bulletMatch = RegExp(r'^(\s*)[-*•]\s+(.+)$').firstMatch(rawLine);
      if (bulletMatch != null) {
        final indent = (bulletMatch.group(1)!.length ~/ 2).clamp(0, 3);
        blocks.add(_ListItemBlock('•', bulletMatch.group(2)!.trim(), indent));
        i++;
        continue;
      }

      // Ordered list item: 1. / 1) / 1、
      final orderedMatch = RegExp(
        r'^(\s*)(\d+[.)、])\s*(.+)$',
      ).firstMatch(rawLine);
      if (orderedMatch != null) {
        final indent = (orderedMatch.group(1)!.length ~/ 2).clamp(0, 3);
        blocks.add(
          _ListItemBlock(
            orderedMatch.group(2)!,
            orderedMatch.group(3)!.trim(),
            indent,
          ),
        );
        i++;
        continue;
      }

      // Normal paragraph: merge consecutive plain lines until next block token.
      final paraBuf = StringBuffer(trimmed);
      i++;
      while (i < lines.length) {
        final nextRaw = lines[i];
        final nextTrim = nextRaw.trim();
        if (nextTrim.isEmpty ||
            nextTrim.startsWith('```') ||
            nextTrim.startsWith(r'$$') ||
            nextTrim.startsWith(r'\[') ||
            nextTrim.startsWith('>') ||
            RegExp(r'^#{1,4}\s+').hasMatch(nextTrim) ||
            RegExp(r'^(\-{3,}|\*{3,}|_{3,})$').hasMatch(nextTrim) ||
            RegExp(r'^\s*[-*•]\s+').hasMatch(nextRaw) ||
            RegExp(r'^\s*\d+[.)、]\s*').hasMatch(nextRaw) ||
            (nextTrim.contains('|') &&
                i + 1 < lines.length &&
                isTableSeparator(lines[i + 1]))) {
          break;
        }
        paraBuf
          ..writeln()
          ..write(nextTrim);
        i++;
      }
      blocks.add(_ParagraphBlock(paraBuf.toString()));
    }

    return blocks;
  }
}

sealed class _MdBlock {
  const new();
}

class const _HeadingBlock(final int level, final String text) extends _MdBlock;
class const _DividerBlock() extends _MdBlock;
class const _DisplayMathBlock(final String tex) extends _MdBlock;
class const _CodeBlock(final String code) extends _MdBlock;
class const _QuoteBlock(final String text) extends _MdBlock;
class const _ListItemBlock(
  final String marker,
  final String text,
  final int indent,
) extends _MdBlock;
class const _TableBlock(
  final List<String> headers,
  final List<List<String>> rows,
) extends _MdBlock;
class const _ParagraphBlock(final String text) extends _MdBlock;
