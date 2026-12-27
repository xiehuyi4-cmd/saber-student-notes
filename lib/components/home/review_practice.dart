import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/editor/student_scratchpad.dart';
import 'package:saber/components/student_ai/study_result_view.dart';
import 'package:saber/data/student_ai/study_review_store.dart';
import 'package:saber/data/student_scratchpad_store.dart';

/// Masks use normalized image coordinates and remain aligned on rotation.
class ReviewImage extends StatelessWidget {
  const new({super.key, required this.path, required this.masks, this.onMask});

  final String path;
  final List<Rect> masks;
  final ValueChanged<Rect>? onMask;

  @override
  Widget build(BuildContext context) {
    Offset? anchor;
    Rect? pending;
    final image = Image.file(
      File(path), width: double.infinity, fit: .fitWidth,
      errorBuilder: (_, _, _) => const Text('无法读取原题图片'),
    );
    return Stack(children: [
      image,
      Positioned.fill(
        child: LayoutBuilder(builder: (context, constraints) {
          final size = constraints.biggest;
          Offset normalized(Offset p) => Offset(
            (p.dx / size.width).clamp(0.0, 1.0),
            (p.dy / size.height).clamp(0.0, 1.0),
          );
          return StatefulBuilder(builder: (context, refresh) => GestureDetector(
            behavior: .opaque,
            onPanDown: onMask == null ? null : (e) => anchor = normalized(e.localPosition),
            onPanUpdate: onMask == null ? null : (e) {
              if (anchor == null) return;
              refresh(() => pending = Rect.fromPoints(anchor!, normalized(e.localPosition)));
            },
            onPanCancel: onMask == null ? null : () => refresh(() => pending = null),
            onPanEnd: onMask == null ? null : (_) {
              final r = pending;
              refresh(() => pending = null);
              if (r != null && r.width * size.width > 4 && r.height * size.height > 4) onMask!(r);
            },
            child: Stack(children: [
              for (final r in [...masks, ?pending])
                Positioned(
                  left: r.left * size.width,
                  top: r.top * size.height,
                  width: r.width * size.width,
                  height: r.height * size.height,
                  child: DecoratedBox(decoration: BoxDecoration(
                    color: const Color(0xFFE1EBE6),
                    border: Border.all(color: const Color(0xFF80ABA0)),
                  )),
                ),
            ]),
          ));
        }),
      ),
    ]);
  }
}

Future<(ReviewGrade, String)?> chooseReviewGrade(BuildContext context) async {
  var cause = '';
  final grade = await showDialog<ReviewGrade>(
    context: context,
    builder: (dialog) => StatefulBuilder(builder: (context, refresh) {
      return AlertDialog(
        title: const Text('这次做得怎样？'),
        scrollable: true,
        content: SizedBox(
          width: 410,
          child: Column(crossAxisAlignment: .start, children: [
            const Text('错因 · 可选'),
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [
              for (final c in const ['概念', '审题', '思路', '符号', '单位', '计算', '作图'])
                ChoiceChip(
                  label: Text(c), selected: cause == c, showCheckmark: false,
                  onSelected: (on) => refresh(() => cause = on ? c : ''),
                ),
            ]),
            const Divider(),
            for (final grade in ReviewGrade.values)
              ListTile(
                contentPadding: .zero,
                title: Text(grade.label),
                trailing: Text(grade == ReviewGrade.blank ? '今天稍后' : '${grade.interval}后'),
                onTap: () => Navigator.pop(dialog, grade),
              ),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('继续写'))],
      );
    }),
  );
  if (grade == null) return null;
  return (grade, cause.isNotEmpty ? cause : switch (grade) {
    ReviewGrade.approach => '思路',
    ReviewGrade.arithmetic => '计算',
    _ => '',
  });
}

class ReviewPractice extends StatefulWidget {
  const new({super.key, required this.item, this.history});

  final StudyReviewItem item;
  final ReviewAttempt? history;

  @override
  State<ReviewPractice> createState() => _ReviewPracticeState();
}

class _ReviewPracticeState extends State<ReviewPractice> {
  late final masks = [...widget.item.masks];
  late final old = widget.history;
  late final loading = old == null
      ? Future<ScratchpadData?>.value()
      : StudyReviewStore.readSheet(old!);
  final draft = ScratchpadData(pages: [<ScratchpadStroke>[]]);
  var reveal = false;
  var masking = false;
  var saving = false;
  var changed = false;

  Future<void> _leave() async {
    if (saving) return;
    if (changed && old == null) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('放弃本次重做？'),
          content: const Text('本次笔迹与遮挡尚未保存。点「完成」选择结果，即可收入重做记录。'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('继续写')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('放弃')),
          ],
        ),
      );
      if (!mounted || discard != true) return;
    }
    Navigator.pop(context);
  }

  Future<void> _grade() async {
    final result = await chooseReviewGrade(context);
    if (result == null || !mounted) return;
    final (grade, cause) = result;
    setState(() => saving = true);
    try {
      await StudyReviewStore.recordAttempt(
        widget.item.id, grade,
        cause: cause,
        draft: draft, masks: masks,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() => saving = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('未能保存，请保留此页并重试')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final path = item.imagePath;
    final hasNotes = item.userNote.isNotEmpty || item.aiResult.isNotEmpty;
    final dark = Theme.brightnessOf(context) == .dark;
    final cs = ColorScheme.of(context);
    final page = Material(
      color: dark ? cs.surface : const Color(0xFFFFFEFA),
      borderRadius: const .all(.circular(14)),
      child: ListView(
        padding: const .all(16),
        physics: masking ? const NeverScrollableScrollPhysics() : null,
        children: [
          Text(item.subject.isEmpty ? item.category : item.subject,
              style: Theme.of(context).textTheme.titleMedium),
          if (item.sourceReference != null)
            Text(item.sourceReference!, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          if (path != null && File(path).existsSync()) ...[
            Wrap(spacing: 8, children: [
              if (old == null) TextButton.icon(
                onPressed: () => setState(() {
                  masking = !masking;
                  reveal = false;
                }),
                icon: const Icon(Icons.crop, size: 18),
                label: Text(masking ? '拖动框选答案 · 点此结束' : '遮住答案'),
              ),
              if (masks.isNotEmpty && old == null)
                TextButton(onPressed: () => setState(() {
                  masks.removeLast();
                  changed = true;
                }), child: const Text('撤掉最后一块')),
            ]),
            ReviewImage(
              path: path,
              masks: reveal ? const [] : masks,
              onMask: !masking ? null : (r) => setState(() {
                masks.add(r);
                changed = true;
              }),
            ),
          ] else
            const Text('此卡没有留存图片，可先查阅归档笔记，再在此处默写。'),
          if (masks.isNotEmpty || hasNotes) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => setState(() {
                reveal = !reveal;
                masking = false;
              }),
              icon: Icon(reveal ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              label: Text(reveal ? '重新遮住' : '核对思路与答案'),
            ),
          ],
          if (reveal && hasNotes)
            StudyResultView(text: [item.userNote, item.aiResult].where((s) => s.isNotEmpty).join('\n\n')),
        ],
      ),
    );
    return PopScope<bool>(
      canPop: !changed && !saving,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _leave();
      },
      child: Scaffold(
        backgroundColor: dark ? cs.surfaceContainerLowest : const Color(0xFFEDEFEB),
        appBar: AppBar(
          leading: IconButton(onPressed: _leave, icon: const Icon(Icons.close)),
          title: Text(old == null ? '在原题旁重做' : '历史副本 · ${old!.grade.label}',
              maxLines: 1, overflow: .ellipsis, style: const TextStyle(fontSize: 17, fontWeight: .w600)),
          actions: [
            if (old == null)
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF14675C), foregroundColor: Colors.white),
                onPressed: saving ? null : _grade, child: Text(saving ? '保存中' : '完成'),
              ),
            const SizedBox(width: 14),
          ],
        ),
        body: SafeArea(child: Padding(
          padding: const .all(10),
          child: LayoutBuilder(builder: (context, bounds) {
            final side = bounds.maxWidth >= 700 || bounds.maxHeight < 430;
            return Flex(
              direction: side ? .horizontal : .vertical,
              crossAxisAlignment: .stretch,
              children: [
                Expanded(flex: side ? 5 : 4, child: page),
                const SizedBox(width: 10, height: 10),
                Expanded(flex: 6, child: FutureBuilder<ScratchpadData?>(
                  future: loading,
                  builder: (context, snap) {
                    if (snap.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (old != null && snap.data == null) {
                      return const Center(child: Text('这次没有可查看的手写记录。'));
                    }
                    return StudentScratchpadPanel(
                      embedded: true,
                      title: old == null ? '本次作答' : '临时副本',
                      draft: snap.data ?? draft,
                      dockMode: side ? .side : .bottom,
                      onDockModeChanged: (_) {},
                      onClose: _leave,
                      onMinimize: _leave,
                      onDraftChanged: (_) {
                        if (!changed && mounted && old == null) setState(() => changed = true);
                      },
                    );
                  },
                )),
              ],
            );
          }),
        )),
      ),
    );
  }
}
