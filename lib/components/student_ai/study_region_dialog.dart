import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

class StudyRegionSelection {
  const new(this.bytes, {required this.wholePage, required this.pageFraction});
  final Uint8List bytes;
  final bool wholePage;
  final Rect pageFraction;
}

/// Lets the user choose a rectangular part of a page rendered without UI.
class StudyRegionDialog extends StatefulWidget {
  const new({super.key, required this.png});
  final Uint8List png;

  @override
  State<StudyRegionDialog> createState() => _StudyRegionDialogState();
}

class _StudyRegionDialogState extends State<StudyRegionDialog> {
  ui.Image? image;
  Offset? start;
  Offset? end;
  Size? displaySize;
  var busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    decodeImageFromList(widget.png).then((value) {
      if (!mounted) { value.dispose(); return; }
      setState(() => image = value);
    }).catchError((Object e) {
      if (mounted) setState(() => error = '无法打开页面截图：$e');
    });
  }

  Offset clampPoint(Offset p, Size size) => Offset(
    p.dx.clamp(0.0, size.width), p.dy.clamp(0.0, size.height),
  );

  Future<void> crop() async {
    final current = image;
    final size = displaySize;
    if (current == null || size == null || start == null || end == null) return;
    final rect = Rect.fromPoints(start!, end!);
    if (rect.width < 8 || rect.height < 8) {
      setState(() => error = '选区太小，请重新框选。');
      return;
    }
    setState(() { busy = true; error = null; });
    try {
      final src = Rect.fromLTRB(
        rect.left * current.width / size.width, rect.top * current.height / size.height,
        rect.right * current.width / size.width, rect.bottom * current.height / size.height,
      );
      final w = math.max(1, src.width.ceil());
      final h = math.max(1, src.height.ceil());
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawImageRect(current, src, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint());
      final picture = recorder.endRecording();
      try {
        final cropped = await picture.toImage(w, h);
        try {
          final data = await cropped.toByteData(format: ui.ImageByteFormat.png);
          if (data == null) throw StateError('截图编码失败');
          if (mounted) Navigator.pop(context, StudyRegionSelection(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), wholePage: false,
            pageFraction: Rect.fromLTRB(rect.left / size.width, rect.top / size.height, rect.right / size.width, rect.bottom / size.height),
          ));
        } finally {
          cropped.dispose();
        }
      } finally {
        picture.dispose();
      }
    } catch (e) {
      if (mounted) setState(() => error = '选区处理失败：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('选择要整理的区域'),
    content: SizedBox(
      width: 700,
      height: MediaQuery.sizeOf(context).height * 0.65,
      child: Column(children: [
        const Text('拖动框选题目或笔记，也可以选择整页。'),
        if (error != null) Text(error!),
        Expanded(child: LayoutBuilder(builder: (context, constraints) {
          final current = image;
          if (current == null) return const Center(child: CircularProgressIndicator());
          final scale = math.min(constraints.maxWidth / current.width, constraints.maxHeight / current.height);
          final size = Size(current.width * scale, current.height * scale);
          displaySize = size;
          return Center(child: SizedBox.fromSize(size: size, child: Stack(children: [
            Positioned.fill(child: Image.memory(widget.png, fit: BoxFit.fill)),
            Positioned.fill(child: GestureDetector(
              key: const ValueKey('study-region-drag'),
              behavior: HitTestBehavior.opaque,
              onPanStart: busy ? null : (d) => setState(() { start = clampPoint(d.localPosition, size); end = start; }),
              onPanUpdate: busy ? null : (d) => setState(() => end = clampPoint(d.localPosition, size)),
            )),
            if (start != null && end != null)
              Positioned.fromRect(rect: Rect.fromPoints(start!, end!), child: IgnorePointer(child: DecoratedBox(
                decoration: BoxDecoration(border: Border.all(color: Colors.blue, width: 2), color: Colors.blue.withValues(alpha: 0.12)),
              ))),
          ])));
        })),
      ]),
    ),
    actions: [
      TextButton(onPressed: busy ? null : () => Navigator.pop(context), child: const Text('取消')),
      TextButton(onPressed: busy ? null : () => Navigator.pop(context, StudyRegionSelection(widget.png, wholePage: true, pageFraction: const Rect.fromLTWH(0, 0, 1, 1))), child: const Text('使用整页')),
      TextButton(onPressed: busy || start == null || end == null ? null : crop, child: const Text('使用选区')),
    ],
  );
}
