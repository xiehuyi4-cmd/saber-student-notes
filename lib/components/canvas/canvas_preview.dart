import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/inner_canvas.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/extensions/list_extensions.dart';
import 'package:saber/data/prefs.dart';

class CanvasPreview extends StatelessWidget implements PreferredSizeWidget {
  new({
    super.key,
    this.pageIndex = 0,
    this.renderedBackground,
    required this.height,
    required this.coreInfo,
  });

  final int pageIndex;
  final ui.Image? renderedBackground;
  final double? height;
  final EditorCoreInfo coreInfo;

  late final pageSize =
      coreInfo.pages.getOrNull(pageIndex)?.size ?? EditorPage.defaultSize;
  @override
  late final preferredSize = Size(pageSize.width, height ?? pageSize.height);

  @override
  Widget build(BuildContext context) {
    return InnerCanvas(
      renderedBackground: renderedBackground,
      pageIndex: pageIndex,
      width: preferredSize.width,
      height: preferredSize.height,
      showPageIndicator: stows.printPageIndicators.value,
      coreInfo: coreInfo,
      currentStroke: null,
      currentStrokeDetectedShape: null,
      currentSelection: null,
      currentToolIsSelect: false,
      currentScale: double.maxFinite,
    );
  }
}
