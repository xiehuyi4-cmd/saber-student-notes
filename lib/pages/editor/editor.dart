import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:collapsible/collapsible.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as flutter_quill;
import 'package:go_router/go_router.dart';
import 'package:keybinder/keybinder.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/canvas.dart';
import 'package:saber/components/canvas/canvas_gesture_detector.dart';
import 'package:saber/components/canvas/canvas_image.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/save_indicator.dart';
import 'package:saber/components/editor/engineering_tools.dart';
import 'package:saber/components/editor/focus_writing.dart';
import 'package:saber/components/editor/ink_search.dart';
import 'package:saber/components/editor/read_only_banner.dart';
import 'package:saber/components/editor/reference_pane.dart';
import 'package:saber/components/editor/student_scratchpad.dart';
import 'package:saber/components/editor/vocab_quick_drawer.dart';
import 'package:saber/components/editor/writing_paper.dart';
import 'package:saber/components/home/review_practice.dart' show chooseReviewGrade;
import 'package:saber/components/student_ai/handwriting_recognition_dialog.dart';
import 'package:saber/components/student_ai/student_ai_dialog.dart';
import 'package:saber/components/student_ai/study_region_dialog.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/components/theming/dynamic_material_app.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/components/toolbar/color_bar.dart';
import 'package:saber/components/toolbar/editor_bottom_sheet.dart';
import 'package:saber/components/toolbar/editor_page_manager.dart';
import 'package:saber/components/toolbar/toolbar.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/editor_exporter.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:saber/data/editor/folio_archive.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/editor/studio.dart';
import 'package:saber/data/extensions/change_notifier_extensions.dart';
import 'package:saber/data/extensions/matrix4_extensions.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/nextcloud/saber_syncer.dart';
import 'package:saber/data/note_progress_store.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/student_ai/study_page_capture.dart';
import 'package:saber/data/student_ai/study_review_store.dart';
import 'package:saber/data/student_batch_import.dart';
import 'package:saber/data/student_folder_style.dart';
import 'package:saber/data/student_scratchpad_store.dart';
import 'package:saber/data/tools/_tool.dart';
import 'package:saber/data/tools/eraser.dart';
import 'package:saber/data/tools/handwriting_beautifier.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/ink_profiles.dart';
import 'package:saber/data/tools/laser_pointer.dart';
import 'package:saber/data/tools/memory_tape.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pencil.dart';
import 'package:saber/data/tools/scribble_eraser.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/data/tools/shape_pen.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/home/study_hub.dart';
import 'package:saber/pages/home/whiteboard.dart';
import 'package:sbn/change.dart';
import 'package:super_clipboard/super_clipboard.dart';

part 'desk_actions.dart';
part 'desk_tools.dart';
part 'studio_actions.dart';

class const _PhotoInfo(final Uint8List bytes, final String extension);

class Editor extends StatefulWidget {
  new({super.key, String? path, this.customTitle, this.pdfPath, this.reference, this.startPage, this.startRegion})
    : initialPath = path != null
          ? Future.value(path)
          : FileManager.newFilePath('/'),
      needsNaming = path == null;

  final Future<String> initialPath;
  final bool needsNaming;

  final String? customTitle;
  final String? pdfPath;
  final PageReference? reference;
  final int? startPage;
  final String? startRegion;

  /// The file extension used by the app.
  /// Files with this extension are
  /// encoded in BSON format.
  static const extension = '.sbn2';

  /// The old file extension used by the app.
  /// Files with this extension are
  /// encoded in JSON format.
  static const extensionOldJson = '.sbn';

  static const double gapBetweenPages = 10;

  /// Returns true if [path] belongs to a hidden file
  /// used by other functions of the app
  static bool isReservedPath(String path) {
    return _reservedFilePaths.any((regex) => regex.hasMatch(path));
  }

  static final _reservedFilePaths = <RegExp>[
    RegExp(RegExp.escape(Whiteboard.filePath)),
  ];

  /// Whether the platform can rasterize a pdf
  static var canRasterPdf = true;

  @override
  State<Editor> createState() => EditorState();
}

class EditorState extends State<Editor> with SingleTickerProviderStateMixin {
  final log = Logger('EditorState');

  late var coreInfo = EditorCoreInfo.placeholder;

  final _canvasGestureDetectorKey = GlobalKey<CanvasGestureDetectorState>();
  final _transformationController = TransformationController();
  double get scrollY {
    final transformation = _transformationController.value;
    final scale = transformation.approxScale;
    final translation = transformation.getTranslation();
    final gestureDetector = _canvasGestureDetectorKey.currentState;

    if (gestureDetector == null) {
      log.warning('scrollY: Could not find CanvasGestureDetectorState');
      return translation.y / scale;
    } else {
      final middle = gestureDetector.containerBounds.maxHeight / 2;
      return (translation.y - middle) / scale + middle;
    }
  }

  var history = EditorHistory();

  late bool needsNaming = widget.needsNaming && stows.editorPromptRename.value;

  late Tool _currentTool = () {
    switch (stows.lastTool.value) {
      case .fountainPen:
        if (Pen.currentPen.toolId != stows.lastTool.value) {
          Pen.currentPen = Pen.fountainPen();
        }
        return Pen.currentPen;
      case .ballpointPen:
        if (Pen.currentPen.toolId != stows.lastTool.value) {
          Pen.currentPen = Pen.ballpointPen();
        }
        return Pen.currentPen;
      case .shapePen:
        if (Pen.currentPen.toolId != stows.lastTool.value) {
          Pen.currentPen = ShapePen();
        }
        return Pen.currentPen;
      case .highlighter:
        return Highlighter.currentHighlighter;
      case .pencil:
        return Pencil.currentPencil;
      case .eraser:
        return Eraser();
      case .select:
        return Select.currentSelect;
      case .textEditing:
        return Tool.textEditing;
      case .laserPointer:
        return LaserPointer.currentLaserPointer;
    }
  }();
  Tool get currentTool => _currentTool;
  set currentTool(Tool tool) {
    _currentTool = tool;
    if (tool is! Eraser) _lastNonEraserTool = tool;
    stows.lastTool.value = tool.toolId;
  }

  ValueNotifier<SavingState> savingState = ValueNotifier(SavingState.saved);
  Future<void>? _inFlightSave;
  Timer? _positionTimer;
  var _hasDocument = false;
  int? _renderedPage;
  var _switching = false;
  late final AppLifecycleListener _lifecycle;

  void _onViewportChanged() {
    _positionTimer?.cancel();
    _positionTimer = Timer(const Duration(milliseconds: 280), _rememberPage);
  }

  void _rememberPage() {
    if (!mounted || coreInfo.pages.isEmpty) return;
    _positionTimer?.cancel();
    final page = currentPageIndex;
    if (!_hasDocument) {
      if (_renderedPage != page) _refreshStudio();
      return;
    }
    _storeDesk(page);
    final changed = NoteProgressStore.of(coreInfo.filePath)?.lastPageIndex != page;
    if (changed) _syncNoteProgressAndTabs(page: page);
    if (changed || page != _renderedPage) {
      setState(() {});
    }
  }
  var _exitingAfterSave = false;
  var _toolbarCollapsed = true;
  var _showTabs = false;
  var _focusWriting = false;
  var _seamless = false;
  var _systemBarsHidden = false;

  void _syncSystemBars({bool leaving = false}) {
    if (!Platform.isAndroid) return;
    final hide = !leaving && _focusWriting && stows.immersiveInk.value;
    if (hide == _systemBarsHidden) return;
    _systemBarsHidden = hide;
    unawaited(tabletChannel.invokeMethod<void>('bars', hide).catchError((_) {}));
  }

  Timer? _liftDelay;
  late final _lift = AnimationController(
    vsync: this, duration: const Duration(milliseconds: 215),
  )..addListener(_stepPaper);
  Matrix4? _liftStart;
  double _liftDistance = 0;

  void _stopLift() {
    _liftDelay?.cancel();
    _liftDelay = null;
    if (_liftStart != null) {
      _lift.stop();
      _liftStart = null;
    }
  }

  void _stepPaper() {
    final base = _liftStart;
    if (base == null || _activeContactCount != 0) return;
    final shift = Curves.easeOutCubic.transform(_lift.value) * _liftDistance;
    _transformationController.value = base.clone()
      ..leftTranslateByDouble(0, -shift, 0, 1);
    if (_lift.value == 1) _liftStart = null;
  }

  double? _screenEraserRadius() {
    final tool = currentTool;
    final index = dragPageIndex;
    if (tool is! Eraser || index == null || index >= coreInfo.pages.length) {
      return null;
    }
    final paper = coreInfo.pages[index].renderBox;
    if (paper == null || !paper.attached || !paper.hasSize) return null;
    final radius = _partial ? 9.0 : tool.size;
    return (paper.localToGlobal(Offset(radius, 0)) -
        paper.localToGlobal(Offset.zero)).distance;
  }

  void _trackTip(Offset? at) {
    final previous = _penPosition.value;
    _penPosition.value = at;
    if (at != null || previous == null || !stows.liftPaper.value ||
        currentTool is! Pen || currentTool is Highlighter ||
        _scratchpadOpen || _reference != null || coreInfo.readOnly) return;
    final box = _canvasGestureDetectorKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final local = box.globalToLocal(previous);
    if (local.dy < box.size.height * 0.82 || !box.size.contains(local)) return;
    final original = _transformationController.value;
    final height = box.size.height;
    _liftDelay?.cancel();
    _liftDelay = Timer(const Duration(milliseconds: 480), () {
      if (!mounted || _activeContactCount != 0 || _penPosition.value != null ||
          !identical(original, _transformationController.value) ||
          !box.attached || box.size.height != height ||
          ModalRoute.of(context)?.isCurrent == false) return;
      final zoom = original.approxScale;
      final last = CanvasGestureDetector.getTopOfPage(
        pageIndex: coreInfo.pages.length, pages: coreInfo.pages,
        screenWidth: box.size.width, seamless: _seamless,
      );
      final remaining = last * zoom + original.getTranslation().y - height * 0.74;
      if (remaining < 4) return;
      _liftDistance = math.min(remaining, height * 0.24);
      _liftStart = original;
      _lift.forward(from: 0);
    });
  }

  Future<void> _writingPaper() async {
    if (coreInfo.pages.isEmpty || _penPosition.value != null) return;
    _stopLift();
    final source = coreInfo;
    final original = source.backgroundPattern;
    final guides = source.guides;
    final page = source.pages[currentPageIndex];
    final choice = await choosePaper(context, pattern: original, guides: guides,
      lineHeight: source.lineHeight, edge: _seamless,
      overPdf: page.backgroundImage != null, writable: !source.readOnly);
    if (!mounted || choice == null || !identical(source, coreInfo)) return;
    if (!source.readOnly && (choice.pattern != original || choice.guides != guides)) {
      void apply(bool forward) {
        source.backgroundPattern = forward ? choice.pattern : original;
        source.guides = forward ? choice.guides : guides;
        _refreshStudio();
      }
      history.recordChange(HistoricEdit(() => apply(false), () => apply(true)));
      apply(true);
      autosaveAfterDelay();
    }
    final index = currentPageIndex;
    setState(() => _seamless = choice.edge);
    // The layout first re-anchors the page, then we apply calibrated zoom.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !identical(source, coreInfo)) return;
    final cell = choice.calibratedCell;
    final viewport = _canvasGestureDetectorKey.currentState;
    if (cell != null && viewport != null && page.backgroundImage == null) {
      stows.paperCalibration.value = cell * 6;
      final bounds = viewport.containerBounds;
      final w = CanvasGestureDetector.fittedWidth(bounds.maxWidth, _seamless);
      final ratio = w / page.size.width;
      final zoom = (cell / (choice.guides.cell(page.size.shortestSide) * ratio))
          .clamp(CanvasGestureDetector.kMinScale, CanvasGestureDetector.kMaxScale)
          .toDouble();
      final top = CanvasGestureDetector.getTopOfPage(pageIndex: index,
        pages: coreInfo.pages, screenWidth: bounds.maxWidth, seamless: _seamless);
      viewport.setCalibratedTransform(
        Matrix4.translationValues(bounds.maxWidth * (1 - zoom) / 2, -top * zoom, 0)
          ..scaleByDouble(zoom, zoom, zoom, 1),
      );
    }
    _onViewportChanged();
  }
  late bool _partial = stows.segmentCut.value;
  final _desk = _Desk();
  var _directDuringContact = false;
  bool get _directPen {
    if (_activeContactCount == 0) {
      _directDuringContact = _focusWriting || ((stows.alwaysPen.value ||
          (!stows.editorFingerDrawing.value && Platform.isAndroid)) &&
          currentTool != Tool.textEditing && !coreInfo.readOnly);
    }
    return _directDuringContact;
  }
  List<Stroke>? _beforeCut;
  Offset? _lastCut;
  final _prediction = InkPrediction();
  final _sound = _Lecture();
  void _refreshStudio() {
    if (mounted) setState(() {});
  }
  final _penPosition = ValueNotifier<Offset?>(null);

  void _chooseFocusTool(Tool tool) {
    if (_penPosition.value != null) return;
    Pen.cancelHoldToShape();
    setState(() {
      if (tool is Pencil) {
        Pencil.currentPencil = tool;
      } else if (tool is Pen && tool is! Highlighter) {
        Pen.currentPen = tool;
      }
      currentTool = tool;
    });
  }

  void _toggleFocusWriting() {
    if (_penPosition.value != null) return;
    if (_focusWriting) {
      unawaited(_stopLecture());
      if (_scratchpadOpen) _scratchpadOpen = false;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    if (!_focusWriting) {
      Select.currentSelect.unselect();
      if (currentTool is! Pen && currentTool is! Eraser || currentTool is ShapePen) {
        _chooseFocusTool(Pen.currentPen is ShapePen ? Pen.fountainPen() : Pen.currentPen);
      }
    }
    _stopLift();
    setState(() => _focusWriting = !_focusWriting);
    _syncSystemBars();
    _onViewportChanged();
  }

  void _showPages() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AdaptiveAlertDialog(
        title: Text(t.editor.pages),
        content: pageManager(dialogContext,
          onNavigateDone: () => Navigator.of(dialogContext).pop()),
        actions: const [],
      ),
    );
  }
  Timer? _delayedSaveTimer;
  Timer? _watchServerTimer;

  // used to prevent accidentally drawing when pinch zooming
  var lastSeenPointerCount = 0;
  var _activeContactCount = 0;
  Timer? _lastSeenPointerCountTimer;

  ValueNotifier<QuillStruct?> quillFocus = ValueNotifier(null);

  /// The last non-Eraser [currentTool] value.
  late Tool _lastNonEraserTool = Pen.currentPen;

  /// If the stylus button is pressed, or was pressed, during the current draw gesture.
  ///
  /// For now, this also includes when an [PointerDeviceKind.inverseStylus] is
  /// used since the stylus rear-end and stylus button currently act the same.
  /// If we add customized button bindings, we may have to separate this again.
  var stylusButtonWasPressed = false;

  @override
  void initState() {
    DynamicMaterialApp.addFullscreenListener(_setState);
    Pen.onHoldShapeChanged = _onHoldShapeChanged;

    _nativePen(stows.nativeInk.value);
    _penCursor(true);
    _lifecycle = AppLifecycleListener(onInactive: _checkpointOnPause,
        onHide: () => unawaited(_stopLecture()));
    _transformationController.addListener(_onViewportChanged);
    _initAsync();
    _assignKeybindings();

    super.initState();
  }

  void _onHoldShapeChanged() {
    if (!mounted) return;
    final pageIndex = dragPageIndex;
    if (pageIndex != null &&
        pageIndex >= 0 &&
        pageIndex < coreInfo.pages.length) {
      coreInfo.pages[pageIndex].redrawStrokes();
    }
    setState(() {});
  }

  void _initAsync() async {
    final filePath = await widget.initialPath;
    if (!mounted) return;
    filenameTextEditingController.text = p.basename(filePath);

    if (needsNaming) {
      filenameTextEditingController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: filenameTextEditingController.text.length,
      );
    }

    await _loadCoreInfo(filePath);

    if (mounted && widget.pdfPath != null) {
      await importPdfFromFilePath(widget.pdfPath!);
    }
  }

  Future _loadCoreInfo(String filePath) async {
    final loaded = await EditorCoreInfo.loadFromFilePath(filePath);
    if (!mounted) {
      loaded.dispose();
      return;
    }
    coreInfo = loaded;
    if (coreInfo.readOnly) {
      log.info('Loaded file as read-only: ${coreInfo.readOnlyReason}');
    }

    for (int pageIndex = 0; pageIndex < coreInfo.pages.length; pageIndex++) {
      listenToQuillChanges(coreInfo.pages[pageIndex].quill);
    }

    if (coreInfo.isEmpty) {
      createPage(-1);
    } else {
      for (final page in coreInfo.pages) {
        page.backgroundImage?.onMoveImage = onMoveImage;
        page.backgroundImage?.onDeleteImage = onDeleteImage;
        page.backgroundImage?.onMiscChange = autosaveAfterDelay;
        for (final image in page.images) {
          image.onMoveImage = onMoveImage;
          image.onDeleteImage = onDeleteImage;
          image.onMiscChange = autosaveAfterDelay;
        }
      }
    }

    _hasDocument = widget.customTitle == null &&
        filePath.isNotEmpty &&
        !Editor.isReservedPath(filePath) &&
        coreInfo.readOnlyReason != .corrupted &&
        FileManager.existingNoteFile(filePath) != null;
    if (_hasDocument) {
      FileManager.markNoteOpened(filePath);
      final cached = NoteProgressStore.of(filePath);
      if (widget.startPage != null) CanvasTransformCache.remove(filePath);
      final resume = widget.startPage ?? cached?.lastPageIndex ?? coreInfo.initialPageIndex;
      final count = widget.startPage == null ? coreInfo.readablePageCount : coreInfo.pages.length;
      coreInfo.initialPageIndex = resume?.clamp(0, count - 1);
      if (!coreInfo.readOnly && widget.startPage == null && widget.pdfPath == null) {
        _resumeDesk();
      }
    }

    if (currentTool == Tool.textEditing) {
      int pageIndex;
      if (coreInfo.initialPageIndex != null) {
        pageIndex = coreInfo.initialPageIndex!;
      } else {
        pageIndex = 0;
      }
      assert(pageIndex < coreInfo.pages.length);

      quillFocus.value = coreInfo.pages[pageIndex].quill
        ..focusNode.requestFocus();
    }

    if (coreInfo.filePath == Whiteboard.filePath &&
        stows.autoClearWhiteboardOnExit.value &&
        Whiteboard.needsToAutoClearWhiteboard) {
      // clear whiteboard (and add to history)
      clearAllPages();

      // save cleared whiteboard
      await saveToFile();
      Whiteboard.needsToAutoClearWhiteboard = false;
    } else {
      _syncNoteProgressAndTabs(page: coreInfo.initialPageIndex ?? 0);
      setState(() {});
      if (widget.startRegion != null && widget.startPage != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _revealRegion());
      }
      if (!coreInfo.readOnly &&
          coreInfo.pages.isNotEmpty &&
          coreInfo.pages.first.backgroundImage != null) {
        unawaited(_refreshLegacyCroppedCoverIfNeeded(filePath));
      }
    }
  }

  void _syncNoteProgressAndTabs({int? page}) {
    final path = coreInfo.filePath;
    if (path.isEmpty || path == Whiteboard.filePath || widget.customTitle != null) {
      return;
    }
    if (_hasDocument) {
      NoteProgressStore.registerOpenTab(path);
      NoteProgressStore.record(
        filePath: path,
        pageIndex: page ?? currentPageIndex,
        totalPages: coreInfo.readablePageCount,
      );
    }
  }

  Future<void> _refreshLegacyCroppedCoverIfNeeded(String notePath) async {
    final thumbFile = FileManager.getFile('$notePath${Editor.extension}.p');
    if (!StudentBatchImport.isLegacyCroppedPdfThumbnailFile(thumbFile)) return;
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (!mounted || coreInfo.pages.isEmpty) return;
    try {
      final page = coreInfo.pages.first;
      final previewHeight = page.previewHeight(lineHeight: coreInfo.lineHeight);
      if (previewHeight <= 0 || page.size.width <= 0) return;
      final thumbnailSize = Size(720, 720 * previewHeight / page.size.width);
      final thumbnail = await EditorExporter.screenshotPage(
        coreInfo: coreInfo,
        pageIndex: 0,
        rasterizeAllStrokes: true,
        targetSize: thumbnailSize,
        cropHeight: previewHeight,
        pixelRatio: 1,
      );
      final thumbnailPng = await thumbnail.toByteData(format: .png);
      thumbnail.dispose();
      if (thumbnailPng == null) return;
      await FileManager.writeFile(
        '$notePath${Editor.extension}.p',
        thumbnailPng.buffer.asUint8List(),
        awaitWrite: true,
      );
    } catch (e) {
      log.fine('Legacy cover refresh skipped for $notePath: $e');
    }
  }

  void _setState() => setState(() {});

  Keybinding? _ctrlZ, _ctrlY, _ctrlShiftZ;
  void _assignKeybindings() {
    _ctrlZ = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.keyZ),
    ], inclusive: true);
    _ctrlY = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.keyY),
    ], inclusive: true);
    _ctrlShiftZ = Keybinding([
      KeyCode.ctrl,
      KeyCode.shift,
      KeyCode.from(LogicalKeyboardKey.keyZ),
    ], inclusive: true);
    Keybinder.bind(_ctrlZ!, undo);
    Keybinder.bind(_ctrlY!, redo);
    Keybinder.bind(_ctrlShiftZ!, redo);
  }

  void _removeKeybindings() {
    if (_ctrlZ != null) Keybinder.remove(_ctrlZ!);
    if (_ctrlY != null) Keybinder.remove(_ctrlY!);
    if (_ctrlShiftZ != null) Keybinder.remove(_ctrlShiftZ!);
  }

  /// Creates pages until the given page index exists,
  /// plus an extra blank page
  void createPage(int pageIndex) {
    while (pageIndex >= coreInfo.pages.length - 1) {
      final page = EditorPage();
      coreInfo.pages.add(page);
      listenToQuillChanges(page.quill);
    }
  }

  void removeExcessPages() {
    bool removedAPage = false;

    // remove excess pages if all pages >= this one are empty
    for (int i = coreInfo.pages.length - 1; i >= 1; --i) {
      final thisPage = coreInfo.pages[i];
      final prevPage = coreInfo.pages[i - 1];
      if (thisPage.isEmpty && prevPage.isEmpty) {
        final page = coreInfo.pages.removeAt(i);
        page.dispose();
        removedAPage = true;
      } else {
        break;
      }
    }

    if (removedAPage) {
      // scroll to the last page (only if we're below the last page)

      final scrollY = this.scrollY;
      late final topOfLastPage = -CanvasGestureDetector.getTopOfPage(
        pageIndex: coreInfo.pages.length - 1,
        pages: coreInfo.pages,
        seamless: _seamless,
        screenWidth: _canvasGestureDetectorKey.currentState?.containerBounds.maxWidth ??
            MediaQuery.sizeOf(context).width,
      );
      final bottomOfLastPage = -CanvasGestureDetector.getTopOfPage(
        pageIndex: coreInfo.pages.length,
        pages: coreInfo.pages,
        seamless: _seamless,
        screenWidth: _canvasGestureDetectorKey.currentState?.containerBounds.maxWidth ??
            MediaQuery.sizeOf(context).width,
      );

      if (scrollY < bottomOfLastPage) {
        _transformationController.value = Matrix4.translationValues(
          0,
          // Slight upwards offset so that the page is not flush with the top of the screen
          topOfLastPage + 50,
          0,
        );
      }
    }
  }

  // Keep page identity across edits, including pages held by undo history.
  final _bookmarked = Expando<bool>();

  void _beforePageChange() {
    final bookmarks = stows.noteBookmarks.value.toSet();
    for (var i = 0; i < coreInfo.pages.length; i++) {
      _bookmarked[coreInfo.pages[i]] = bookmarks.contains('${coreInfo.filePath}|$i');
    }
  }

  void _afterPageChange() {
    final prefix = '${coreInfo.filePath}|';
    final bookmarks = <String>[
      for (final key in stows.noteBookmarks.value)
        if (!key.startsWith(prefix) || int.tryParse(key.substring(prefix.length)) == null)
          key,
    ];
    for (var i = 0; i < coreInfo.pages.length; i++) {
      final page = coreInfo.pages[i];
      page.updatePageIndex(i);
      if (_bookmarked[page] == true) bookmarks.add('$prefix$i');
    }
    stows.noteBookmarks.value = bookmarks;
  }

  void movePage(int from, int to) {
    final pages = coreInfo.pages;
    if (coreInfo.readOnly || from == to || from < 0 || to < 0 ||
        from >= pages.length || to >= pages.length) return;
    _beforePageChange();
    pages.insert(to, pages.removeAt(from));
    _afterPageChange();
    history.recordChange(HistoricPageMove(from: from, to: to));
    setState(() {});
    autosaveAfterDelay();
  }

  void undo([Historic? historic]) {
    if (historic == null) {
      if (!history.canUndo) return;

      // if we disabled redo, re-enable it
      if (!history.canRedo) {
        // no redo is possible, so clear the redo stack
        history.clearRedo();
        // don't disable redoing anymore
        history.canRedo = true;
      }

      historic = history.undo();
    }

    final changesPages = historic is HistoricPageMove ||
        historic is HistoricPageInsert || historic is HistoricPageDelete ||
        historic is HistoricMultiplePageInsert || historic is HistoricMultiplePageDelete;
    if (changesPages) _beforePageChange();

    switch (historic) {
      case (final HistoricEdit edit):
        edit.restore();
      case (final HistoricPageMove historic):
        coreInfo.pages.insert(historic.from, coreInfo.pages.removeAt(historic.to));

      case (final HistoricAdd historic):
        for (final stroke in historic.strokes) {
          coreInfo.pages[stroke.pageIndex].strokes.remove(stroke);
        }
        for (final image in historic.images) {
          coreInfo.pages[image.pageIndex].images.remove(image);
        }
        removeExcessPages();

      case (final HistoricDelete historic):
        for (final stroke in historic.strokes) {
          createPage(stroke.pageIndex);
          coreInfo.pages[stroke.pageIndex].insertStroke(stroke);
        }
        for (final image in historic.images) {
          createPage(image.pageIndex);
          coreInfo.pages[image.pageIndex].images.add(image);
          image.newImage = true;
        }

      case (final HistoricPageDelete historic):
        // make sure we already have a (blank/otherwise) page at this index
        createPage(historic.pageIndex - 1);

        // insert the page at the correct index
        coreInfo.pages.insert(historic.pageIndex, historic.page);

      case (final HistoricMultiplePageDelete historic):
        // make sure we already have a (blank/otherwise) page at this index
        createPage(historic.pageIndex - 1);

        // insert the pages at the correct index
        coreInfo.pages.insertAll(historic.pageIndex, historic.pages);

      case (final HistoricPageInsert historic):
        // remove the page at the given index
        coreInfo.pages.removeAt(historic.pageIndex);

      case (final HistoricMultiplePageInsert historic):
        // remove the page at the given index
        coreInfo.pages.removeRange(
          historic.pageIndex,
          historic.pageIndex + historic.pages.length,
        );

      case (final HistoricMove historic):
        for (final stroke in historic.strokes) {
          stroke.shift(Offset(-historic.offset.left, -historic.offset.top));
          if (historic.pageIndex != historic.prevPageIndex) {
            moveStrokeToPage(
              stroke,
              historic.pageIndex,
              historic.prevPageIndex,
            );
          }
        }
        final select = Select.currentSelect;
        if (select.doneSelecting) {
          select.selectResult.path = select.selectResult.path.shift(
            Offset(-historic.offset.left, -historic.offset.top),
          );
          if (historic.pageIndex != historic.prevPageIndex) {
            select.selectResult.pageIndexStart = historic.prevPageIndex;
            select.selectResult.pageIndex = historic.prevPageIndex;
          }
        }
        for (final image in historic.images) {
          image.dstRect = .fromLTRB(
            image.dstRect.left - historic.offset.left,
            image.dstRect.top - historic.offset.top,
            image.dstRect.right - historic.offset.right,
            image.dstRect.bottom - historic.offset.bottom,
          );
          if (historic.pageIndex != historic.prevPageIndex) {
            moveImageToPage(image, historic.pageIndex, historic.prevPageIndex);
          }
        }

      case (final HistoricQuillChange historic):
        final quill = coreInfo.pages[historic.pageIndex].quill;
        quill.controller.undo();

      case (final HistoricQuillReverseChange historic):
        final quill = coreInfo.pages[historic.pageIndex].quill;
        quill.controller.redo();

      case (final HistoricColorChange historic):
        for (final entry in historic.colorChanges.entries) {
          entry.key.color = entry.value.previous;
        }

      case (final HistoricBackgroundPatternChange historic):
        coreInfo.backgroundPattern = historic.change.previous;

      case (final HistoricScale historic):
        _applyScaleToSelection(
          strokes: historic.strokes,
          images: historic.images,
          origin: historic.origin,
          factor: 1 / historic.factor,
          updateSelectPath: true,
        );
    }

    if (changesPages) _afterPageChange();
    if (historic is! HistoricMove &&
        historic is! HistoricScale &&
        historic is! HistoricColorChange) {
      Select.currentSelect.unselect();
    }

    if (mounted) setState(() {});

    autosaveAfterDelay();
  }

  void redo() {
    if (!history.canRedo) return;
    final historic = history.redo();
    undo(historic.reverse());
  }

  int? onWhichPageIsFocalPoint(Offset focalPoint) {
    for (int i = 0; i < coreInfo.pages.length; ++i) {
      if (coreInfo.pages[i].renderBox == null) continue;
      final pageBounds = Offset.zero & coreInfo.pages[i].size;
      if (pageBounds.contains(
        coreInfo.pages[i].renderBox!.globalToLocal(focalPoint),
      ))
        return i;
    }
    return null;
  }

  /// The position of the previous draw gesture event.
  /// Used to move a selection.
  Offset previousPosition = .zero;

  /// The total offset of the current move gesture.
  /// Used to record a move in the history.
  Offset moveOffset = .zero;

  var isHovering = true;
  int? dragPageIndex;
  PointerDeviceKind? currentPointerKind;
  double? currentPressure;

  /// Original positions of strokes erased during the current eraser drag,
  /// so an accidental erasure (e.g. a pinch-to-zoom gesture starting
  /// with one finger) can be restored exactly.
  final Map<Stroke, int> _erasureIndices = {};
  final Map<Stroke, int> _lastTouchErasureIndices = {};
  PointerDeviceKind? _drawPointerKind;
  Historic? _lastTouchGestureChange;
  var _redoWasPossibleBeforeTouch = false;

  void _eraseStroke(EditorPage page, Stroke stroke) {
    _erasureIndices[stroke] = page.strokes.indexOf(stroke);
    page.strokes.remove(stroke);
  }

  /// Restores strokes erased by the current eraser drag when the gesture
  /// turns out to be a pinch-to-zoom instead of an intentional erasure.
  void _cancelAccidentalErasure() {
    if (currentTool is! Eraser) return;
    final erased = (currentTool as Eraser).onDragEnd();
    if (erased.isEmpty) return;
    _restoreErasedStrokes(erased, _erasureIndices);
    _erasureIndices.clear();
  }

  void _restoreErasedStrokes(List<Stroke> erased, Map<Stroke, int> indices) {
    setState(() {
      // Each index was captured after earlier removals, so restore in reverse.
      for (final stroke in erased.reversed) {
        createPage(stroke.pageIndex);
        final page = coreInfo.pages[stroke.pageIndex];
        final index = indices[stroke];
        if (index != null && index >= 0 && index <= page.strokes.length) {
          page.strokes.insert(index, stroke);
        } else {
          page.strokes.add(stroke);
        }
        page.redrawStrokes();
      }
    });
  }

  void _rejectLastTouchGesture() {
    final change = _lastTouchGestureChange;
    if (change == null) {
      if (_drawPointerKind == PointerDeviceKind.touch) {
        _cancelAccidentalErasure();
      }
      return;
    }
    if (!history.discardLastGestureChange(
      change,
      redoWasPossible: _redoWasPossibleBeforeTouch,
    )) return;
    _lastTouchGestureChange = null;
    if (change is HistoricDelete) {
      _restoreErasedStrokes(change.strokes, _lastTouchErasureIndices);
      _lastTouchErasureIndices.clear();
      autosaveAfterDelay();
    } else {
      undo(change);
    }
  }

  // The very first stylus down may arrive after a palm has started a finger
  // stroke. Discard only that in-progress stroke, never an earlier edit.
  void _rejectActivePalm() {
    if (_drawPointerKind != .touch || dragPageIndex == null) return;
    final page = coreInfo.pages[dragPageIndex!];
    if (currentTool is Pen) {
      Pen.cancelHoldToShape();
      Pen.currentStroke = null;
      page.liveInk.value++;
    } else if (currentTool is Eraser) {
      _cancelAccidentalErasure();
    }
    history.canRedo = _redoWasPossibleBeforeTouch;
    dragPageIndex = null;
  }

  bool isDrawGesture(ScaleStartDetails details) {
    if (coreInfo.readOnly) return false;

    CanvasImage.activeListener
        .notifyListenersPlease(); // un-select active image

    _lastSeenPointerCountTimer?.cancel();
    if (currentPointerKind == .stylus || currentPointerKind == .invertedStylus) {
      lastSeenPointerCount = 0;
    }
    if (lastSeenPointerCount >= 2) {
      // was a zoom gesture, ignore
      lastSeenPointerCount = lastSeenPointerCount;
      return false;
    } else if (details.pointerCount >= 2) {
      // is a zoom gesture, remove accidental stroke
      if (lastSeenPointerCount == 1 && stows.editorFingerDrawing.value) {
        _rejectLastTouchGesture();
      }
      lastSeenPointerCount = details.pointerCount;
      return false;
    } else {
      // is a stroke
      lastSeenPointerCount = details.pointerCount;
    }

    if (currentTool == Tool.textEditing) return false;

    if (!stows.editorFingerDrawing.value &&
        currentPointerKind != .stylus &&
        currentPointerKind != .invertedStylus &&
        currentPressure == null) {
      log.fine('Non-stylus found, rejected stroke');
      return false;
    }

    dragPageIndex = onWhichPageIsFocalPoint(details.focalPoint);
    if (dragPageIndex != null) {
      final page = coreInfo.pages[dragPageIndex!];
      if (_focusWriting && _sound.playing != null) {
        _seekInk(page, details.focalPoint);
        return false;
      }
      if (currentTool is Pen &&
          (page.studio.writing.locked || !page.studio.writing.visible)) {
        _notice('当前图层已锁定或隐藏，请在图层中切换');
        return false;
      }
    }
    return dragPageIndex != null;
  }

  static const changePageThreshold = 50.0;

  void onDrawStart(ScaleStartDetails details) {
    final page = coreInfo.pages[dragPageIndex!];
    final position = page.renderBox!.globalToLocal(details.focalPoint);
    _drawPointerKind = currentPointerKind;
    if (_desk.gap) {
      _desk.gapStart = position;
      _desk.gapEnd = position;
      _desk.gapPage = dragPageIndex;
      return;
    }
    _lastTouchGestureChange = null;
    _lastTouchErasureIndices.clear();
    _redoWasPossibleBeforeTouch = history.canRedo;
    history.canRedo = false;

    if (currentTool is Pen) {
      _prediction.start(position, details.sourceTimeStamp);
      _sound.penTime = _sound.watch.elapsedMilliseconds;
      (currentTool as Pen).onDragStart(
        position,
        page,
        dragPageIndex!,
        currentPressure,
      );
    } else if (currentTool is Eraser && _partial && (_drawPointerKind == .stylus || _drawPointerKind == .invertedStylus || _drawPointerKind == .mouse)) {
      _beforeCut = List.of(page.strokes);
      _lastCut = null;
      _cutInk(page, position);
    } else if (currentTool is Eraser) {
      _erasureIndices.clear();
      for (final stroke in (currentTool as Eraser).checkForOverlappingStrokes(
        position,
        page.editableInk,
      )) {
        _eraseStroke(page, stroke);
      }
      removeExcessPages();
    } else if (currentTool is Select) {
      final select = currentTool as Select;
      if (select.doneSelecting &&
          select.selectResult.pageIndex == dragPageIndex! &&
          select.selectResult.path.contains(position)) {
        // drag selection in onDrawUpdate
      } else {
        select.onDragStart(position, dragPageIndex!);
        history.canRedo = true; // selection doesn't affect history
      }
    } else if (currentTool is LaserPointer) {
      (currentTool as LaserPointer).onDragStart(position, page, dragPageIndex!);
    }

    previousPosition = position;
    moveOffset = .zero;

    if (currentTool is! Select) {
      Select.currentSelect.unselect();
    }

    // setState to let canvas know about currentStroke
    setState(() {});
  }

  void onDrawUpdate(ScaleUpdateDetails details) {
    if (dragPageIndex == null) {
      return;
    }
    final page = coreInfo.pages[dragPageIndex!];
    Offset position = page.renderBox!.globalToLocal(details.focalPoint);
    if (_desk.gap) { _desk.gapEnd = position; return; }
    Offset offset = position - previousPosition;

    if (currentTool is Pen) {
      (currentTool as Pen).onDragUpdate(position, currentPressure);
      if (stows.focusPrediction.value && currentTool is! Highlighter && _drawPointerKind != .touch) {
        _prediction.update(position, details.sourceTimeStamp);
        Pen.currentStroke?.predictedTip = _prediction.tip;
      }
      page.liveInk.value++;
    } else if (currentTool is Eraser && _beforeCut != null) {
      _cutInk(page, position);
    } else if (currentTool is Eraser) {
      // A second finger turns this gesture into a pinch-to-zoom:
      // stop erasing (already-erased strokes are restored in isDrawGesture).
      if (lastSeenPointerCount >= 2) return;
      final overlapping = (currentTool as Eraser).checkForOverlappingStrokes(
        position,
        page.editableInk,
      );
      if (overlapping.isNotEmpty) {
        for (final stroke in overlapping) {
          _eraseStroke(page, stroke);
        }
        page.redrawStrokes();
        removeExcessPages();
      }
    } else if (currentTool is Select) {
      final select = currentTool as Select;
      if (select.doneSelecting) {
        // Between -1 and 1
        int pageOffset = 0;
        if (!stows.moveAcross.value) {
          final bounds = select.selectResult.path.getBounds();
          if (bounds.height <= page.size.height) {
            offset = Offset(offset.dx, offset.dy.clamp(-bounds.top, page.size.height - bounds.bottom));
          }
        } else if (position.dy > page.size.height + changePageThreshold) {
          // Selection is dragged past the bottom of the original page
          if (coreInfo.pages.length > select.selectResult.pageIndex + 1) {
            offset = Offset(
              offset.dx,
              offset.dy - (page.size.height + changePageThreshold),
            );
            pageOffset = 1;
          }
        } else if (position.dy < -changePageThreshold) {
          // Selection is dragged past the top of the original page
          if (select.selectResult.pageIndex > 0) {
            offset = Offset(
              offset.dx,
              offset.dy + (page.size.height + changePageThreshold),
            );
            pageOffset = -1;
          }
        }
        for (final stroke in select.selectResult.strokes) {
          stroke.shift(offset);
        }
        for (final image in select.selectResult.images) {
          image.dstRect = image.dstRect.shift(offset);
        }
        select.selectResult.path = select.selectResult.path.shift(offset);

        if (pageOffset != 0) {
          offset = position - previousPosition;
          selectionOffsetPage(select, pageOffset);
          dragPageIndex = onWhichPageIsFocalPoint(details.focalPoint);

          if (dragPageIndex == null) {
            return;
          }
          final pageNew = coreInfo.pages[dragPageIndex!];
          // Recalculate position according new drag page
          position = pageNew.renderBox!.globalToLocal(details.focalPoint);
          // Recalculate the offset as if the selection were always moving to one page. Important for undo/redo
          offset = Offset(
            offset.dx,
            offset.dy - pageOffset * (page.size.height + changePageThreshold),
          );
          pageNew.redrawStrokes();
        }
      } else {
        select.onDragUpdate(position);
      }
      page.redrawStrokes();
    } else if (currentTool is LaserPointer) {
      (currentTool as LaserPointer).onDragUpdate(position);
      page.redrawStrokes();
    }
    previousPosition = position;
    moveOffset += offset;
  }

  bool moveStrokeToPage(Stroke stroke, int pageIndexOrig, int pageIndexDest) {
    if (pageIndexOrig == pageIndexDest ||
        pageIndexOrig == -1 ||
        pageIndexDest == -1) {
      return false;
    }
    if (pageIndexOrig < 0 || pageIndexOrig > coreInfo.pages.length - 1) {
      return false;
    }
    if (pageIndexDest < 0 || pageIndexDest > coreInfo.pages.length - 1) {
      return false;
    }
    final pageOrig = coreInfo.pages[pageIndexOrig];
    final pageDest = coreInfo.pages[pageIndexDest];

    pageOrig.strokes.remove(stroke);
    stroke.pageIndex = pageIndexDest;
    stroke.page = pageDest;
    pageDest.insertStroke(stroke);
    return true;
  }

  bool moveImageToPage(
    EditorImage image,
    int pageIndexOrig,
    int pageIndexDest,
  ) {
    if (pageIndexOrig == pageIndexDest ||
        pageIndexOrig == -1 ||
        pageIndexDest == -1) {
      return false;
    }
    if (pageIndexOrig < 0 || pageIndexOrig > coreInfo.pages.length - 1) {
      return false;
    }
    if (pageIndexDest < 0 || pageIndexDest > coreInfo.pages.length - 1) {
      return false;
    }
    final pageOrig = coreInfo.pages[pageIndexOrig];
    final pageDest = coreInfo.pages[pageIndexDest];

    pageOrig.images.remove(image);
    image.pageIndex = pageIndexDest;
    pageDest.images.add(image);
    return true;
  }

  void selectionOffsetPage(Select select, int pageOffset) {
    final int oldPage = select.selectResult.pageIndex;
    final int newPage = select.selectResult.pageIndex + pageOffset;
    if (oldPage < 0 || oldPage > coreInfo.pages.length - 1) {
      return;
    }
    if (newPage < 0 || newPage > coreInfo.pages.length - 1) {
      return;
    }
    final strokes = select.selectResult.strokes;
    final images = select.selectResult.images;

    setState(() {
      for (final stroke in strokes) {
        moveStrokeToPage(stroke, oldPage, newPage);
      }
      for (final image in images) {
        moveImageToPage(image, oldPage, newPage);
      }
      select.selectResult.pageIndex += pageOffset;
    });
  }

  void onDrawEnd(ScaleEndDetails details) {
    if (dragPageIndex == null) {
      return;
    }
    final page = coreInfo.pages[dragPageIndex!];
    if (_desk.gap) { _finishSpace(page); return; }
    bool shouldSave = true;
    setState(() {
      if (currentTool is Pen) {
        final newStroke = (currentTool as Pen).onDragEnd();
        if (newStroke == null) return;
        if (newStroke.isEmpty) return;
        newStroke.predictedTip = null;
        newStroke.layerIndex = page.studio.active;
        if (_sound.recording != null) {
          newStroke.audioId = _sound.recording;
          newStroke.audioMs = _sound.penTime;
        }

        // Short tap on an existing Memory Tape strip toggles reveal/cover
        // instead of committing an accidental ink dot on top of the tape.
        final pts = newStroke.pointVectors;
        final tapSpan = (Offset(pts.last.x, pts.last.y) -
                Offset(pts.first.x, pts.first.y))
            .distance;
        if (pts.length <= 8 && tapSpan < 11.0) {
          final hitTape = MemoryTape.hitTestTape(
            page.editableInk,
            Offset(pts.last.x, pts.last.y),
          );
          if (hitTape != null) {
            MemoryTape.toggleReveal(hitTape);
            page.redrawStrokes();
            shouldSave = false;
            unawaited(HapticFeedback.selectionClick());
            return;
          }
        }

        final wasSnappedShape = Pen.lastStrokeWasSnappedShape;
        final wasRealtimeMapped = Pen.lastStrokeWasRealtimeMapped;

        if (currentTool is Highlighter) {
          if (MemoryTape.isTapeModeEnabled.value) {
            newStroke.color = MemoryTape.encodeTapeColor(newStroke.color);
            newStroke.convertToHighlighterLine();
          } else if (!wasSnappedShape && stows.straightHighlighter.value) {
            newStroke.convertToHighlighterLine();
          }
        }

        if (!wasSnappedShape && stows.loopSelect.value &&
            _drawPointerKind == .stylus && currentTool is! Highlighter &&
            currentTool is! ShapePen && pts.length >= 10 && tapSpan <= 18) {
          final loop = [for (final p in pts) Offset(p.x, p.y)];
          if (Select.closedLoop(loop)) {
            final select = Select.currentSelect;
            select.onDragStart(loop.first, dragPageIndex!);
            for (final point in loop.skip(1)) {
              select.onDragUpdate(point);
            }
            final bounds = select.selectResult.path.getBounds();
            select.onDragEnd(
              page.editableInk.where((s) => bounds.overlaps(s.lowQualityPath.getBounds())).toList(),
              page.images,
            );
            if (!select.selectResult.isEmpty) {
              currentTool = select;
              shouldSave = false;
              history.canRedo = _redoWasPossibleBeforeTouch;
              page.redrawStrokes();
              unawaited(HapticFeedback.selectionClick());
              return;
            }
            select.unselect();
          }
        }

        if (!wasSnappedShape &&
            stows.scribbleToErase.value &&
            currentTool is! ShapePen &&
            currentTool is! Highlighter) {
          final erased = ScribbleEraser.findStrokesToErase(
            newStroke,
            page.editableInk,
          );
          if (erased.isNotEmpty) {
            for (final stroke in erased) {
              page.strokes.remove(stroke);
            }
            page.redrawStrokes();
            removeExcessPages();
            unawaited(HapticFeedback.mediumImpact());
            final change = HistoricDelete(strokes: erased, images: []);
            history.recordChange(change);
            if (_drawPointerKind == PointerDeviceKind.touch) {
              _lastTouchGestureChange = change;
            }
            return;
          }
        }

        var didStraighten = false;
        if (!wasSnappedShape &&
            stows.autoStraightenLines.value &&
            currentTool is! ShapePen &&
            currentTool is! Highlighter &&
            newStroke.isStraightLine()) {
          newStroke.convertToLine();
          didStraighten = true;
        }

        if (!wasSnappedShape &&
            !didStraighten &&
            currentTool is! ShapePen &&
            currentTool is! Highlighter) {
          HandwritingBeautifier.polishStroke(
            newStroke,
            stows.handwritingBeautifyLevel.value,
            pressureCurve: stows.stylusPressureCurve.value,
            nibProfile: stows.calligraphyNibProfile.value,
            alreadyMappedRealtime: wasRealtimeMapped,
          );
        }

        createPage(newStroke.pageIndex);
        page.insertStroke(newStroke);
        page.redrawStrokes();
        final change = HistoricAdd(strokes: [newStroke], images: []);
        history.recordChange(change);
        if (_drawPointerKind == PointerDeviceKind.touch) {
          _lastTouchGestureChange = change;
        }
      } else if (currentTool is Eraser && _beforeCut != null) {
        final before = _beforeCut!;
        final after = List<Stroke>.of(page.strokes);
        _beforeCut = null;
        _lastCut = null;
        if (stylusButtonWasPressed || stows.disableEraserAfterUse.value) {
          stylusButtonWasPressed = false;
          currentTool = _lastNonEraserTool;
        }
        void restore(List<Stroke> ink) {
          page.strokes..clear()..addAll(ink);
          page.redrawStrokes();
        }
        if (before.length != after.length ||
            before.asMap().entries.any((e) => after[e.key] != e.value)) {
          history.recordChange(HistoricEdit(() => restore(before), () => restore(after)));
        } else {
          shouldSave = false;
        }
      } else if (currentTool is Eraser) {
        final erased = (currentTool as Eraser).onDragEnd();
        if (stylusButtonWasPressed || stows.disableEraserAfterUse.value) {
          // restore previous tool
          stylusButtonWasPressed = false;
          currentTool = _lastNonEraserTool;
        }
        if (erased.isEmpty) return;
        final change = HistoricDelete(strokes: erased, images: []);
        history.recordChange(change);
        if (_drawPointerKind == PointerDeviceKind.touch) {
          _lastTouchGestureChange = change;
          _lastTouchErasureIndices.addAll(_erasureIndices);
        }
        _erasureIndices.clear();
      } else if (currentTool is Select) {
        if (moveOffset == .zero) return;
        final select = currentTool as Select;
        if (select.doneSelecting) {
          history.recordChange(
            HistoricMove(
              pageIndex: select.selectResult.pageIndex,
              prevPageIndex: select.selectResult.pageIndexStart!,
              strokes: select.selectResult.strokes,
              images: select.selectResult.images,
              offset: .fromLTRB(
                moveOffset.dx,
                moveOffset.dy,
                moveOffset.dx,
                moveOffset.dy,
              ),
            ),
          );
          select.selectResult.pageIndexStart = select.selectResult.pageIndex;
        } else {
          shouldSave = false;
          select.onDragEnd(page.editableInk, page.images);

          if (select.selectResult.isEmpty) {
            Select.currentSelect.unselect();
          }
        }
      } else if (currentTool is LaserPointer) {
        shouldSave = false;
        final newStroke = (currentTool as LaserPointer).onDragEnd(
          page.redrawStrokes,
          (Stroke stroke) {
            page.laserStrokes.remove(stroke);
          },
        );
        if (newStroke != null) page.laserStrokes.add(newStroke);
      }
    });

    if (shouldSave) autosaveAfterDelay();
  }

  void onInteractionEnd(ScaleEndDetails details) {
    if (_activeContactCount == 0) _scheduleGestureReset();
  }

  void onContactCountChanged(int count) {
    if (count > 0) _stopLift();
    _activeContactCount = count;
    if (count == 0) {
      // Auto-detected pen mode may have changed mid-stroke. Switch only when
      // the recognizer has delivered its final pointer-up to the old mode.
      if (mounted && Platform.isAndroid && !_directDuringContact &&
          !stows.editorFingerDrawing.value) setState(() {});
      _scheduleGestureReset();
    } else {
      _lastSeenPointerCountTimer?.cancel();
    }
  }

  void _scheduleGestureReset() {
    _lastSeenPointerCountTimer?.cancel();
    _lastSeenPointerCountTimer = Timer(const Duration(milliseconds: 10), () {
      lastSeenPointerCount = 0;
      _lastTouchGestureChange = null;
      _lastTouchErasureIndices.clear();
    });
  }

  void updatePointerData(PointerDeviceKind kind, double? pressure) {
    currentPointerKind = kind;
    currentPressure = pressure;
  }

  void onHovering() {
    isHovering = true;
    if (mounted && Platform.isAndroid && _activeContactCount == 0 &&
        stows.editorFingerDrawing.value &&
        stows.autoDisableFingerDrawingWhenStylusDetected.value &&
        !stows.hideFingerDrawingToggle.value) {
      setState(() => stows.editorFingerDrawing.value = false);
    }
  }

  void onHoveringEnd() {
    isHovering = false;
  }

  void onStylusButtonChanged(bool buttonIsPressed) {
    if (stows.sideDouble.value) {
      if (buttonIsPressed && Pen.currentStroke == null) {
        final now = DateTime.now();
        if (_desk.sideTime != null && now.difference(_desk.sideTime!).inMilliseconds < 380) {
          _desk.sideTime = null;
          _chooseFocusTool(currentTool is Eraser ? _lastNonEraserTool : Eraser());
        } else {
          _desk.sideTime = now;
        }
      }
      return;
    }
    _temporaryEraser(buttonIsPressed);
  }

  void _temporaryEraser(bool pressed) {
    if (!mounted || _penPosition.value != null || Pen.currentStroke != null) return;
    if (pressed && currentTool is! Eraser) {
      stylusButtonWasPressed = true;
      setState(() => currentTool = Eraser());
    } else if (!pressed && stylusButtonWasPressed) {
      stylusButtonWasPressed = false;
      if (currentTool is Eraser) setState(() => currentTool = _lastNonEraserTool);
    }
  }

  void onMoveImage(EditorImage image, Rect offset) {
    history.recordChange(
      HistoricMove(
        pageIndex: image.pageIndex,
        prevPageIndex: image.pageIndex,
        strokes: [],
        images: [image],
        offset: offset,
      ),
    );
    // setState to update undo button
    setState(() {});
    autosaveAfterDelay();
  }

  void onDeleteImage(EditorImage image) {
    history.recordChange(HistoricDelete(strokes: [], images: [image]));
    setState(() {
      coreInfo.pages[image.pageIndex].images.remove(image);
    });
    autosaveAfterDelay();
  }

  void listenToQuillChanges(QuillStruct quill) {
    quill.changeSubscription?.cancel();
    quill.changeSubscription = quill.controller.changes.listen((event) {
      final pageIndex = coreInfo.pages.indexWhere((page) => identical(page.quill, quill));
      if (pageIndex < 0) return;
      final undoRedoButtonsNeedUpdating = !history.canUndo || history.canRedo;
      _addQuillChangeToHistory(
        quill: quill,
        pageIndex: pageIndex,
        event: event,
      );
      createPage(pageIndex); // create empty last page
      if (undoRedoButtonsNeedUpdating) {
        setState(() {});
      }
      autosaveAfterDelay();
    });
    quill.focusNode.addListener(_onQuillFocusChange);
  }

  void _onQuillFocusChange() {
    for (final page in coreInfo.pages) {
      if (!page.quill.focusNode.hasFocus) continue;
      quillFocus.value = page.quill;
    }
  }

  void _addQuillChangeToHistory({
    required QuillStruct quill,
    required int pageIndex,
    required flutter_quill.DocChange event,
  }) {
    final eventWasUndo = quill.controller.hasRedo;
    if (eventWasUndo) return;

    // the change subscription sometimes fires multiple times for the same change
    // so compare the "before" of each change to merge them
    if (history.canUndo && !history.canRedo) {
      final lastChange = history.peekUndo();
      if (lastChange is HistoricQuillChange &&
          lastChange.pageIndex == pageIndex &&
          lastChange.quillChange.before == event.before) {
        // Remove the last change, to be replaced.
        // This only pops it from the list; [this.undo] is not called.
        history.undo();
      }
    }

    history.recordChange(
      HistoricQuillChange(pageIndex: pageIndex, quillChange: event),
    );
  }

  void _refreshCurrentNote() async {
    if (coreInfo.readOnlyReason != .watchingServer) return;
    if (!stows.loggedIn) return;

    final relativeFilePath = coreInfo.filePath;
    assert(relativeFilePath.isNotEmpty, 'Cannot refresh unnamed file');
    final syncFile = await SaberSyncFile.relative(
      relativeFilePath + Editor.extension,
    );

    final bestFile = await SaberSyncInterface.getBestFile(
      syncFile,
      onLocalFileNotFound: .local,
      onEqualFiles: .local,
      preferCache: false,
    );
    if (bestFile != .remote) return;

    late final StreamSubscription<SaberSyncFile> subscription;
    void listener(SaberSyncFile transferred) {
      if (transferred != syncFile) return;
      subscription.cancel();
      _loadCoreInfo(relativeFilePath)
          .then((_) => coreInfo.readOnlyReason = .watchingServer);
    }

    subscription = syncer.downloader.transferStream.listen(listener);

    await syncer.downloader.enqueue(syncFile: syncFile);
    syncer.downloader.bringToFront(syncFile);
  }

  void autosaveAfterDelay() {
    if (_inFlightSave == null && history.isCurrentStateSaved) {
      return cancelAutosaveAndMarkSaved();
    }

    late final void Function() callback;

    void startTimer() {
      _delayedSaveTimer?.cancel();
      if (stows.autosaveDelay.value < 0) return;
      _delayedSaveTimer = Timer(
        Duration(milliseconds: stows.autosaveDelay.value),
        callback,
      );
    }

    callback = () {
      if (Pen.currentStroke != null) {
        // don't save yet if the pen is currently drawing
        startTimer();
        return;
      }
      saveToFile();
    };

    savingState.value = .waitingToSave;
    startTimer();
  }

  void cancelAutosaveAndMarkSaved() {
    _delayedSaveTimer?.cancel();
    savingState.value = .saved;
    history.markLastChangeAsSaved();
  }

  Future<void> saveToFile() {
    if (coreInfo.readOnly) return Future.value();
    final pending = _inFlightSave;
    if (pending != null) return pending;
    if (savingState.value == .saved) return Future.value();

    final future = _flushChanges();
    _inFlightSave = future;
    return future.whenComplete(() {
      if (identical(_inFlightSave, future)) _inFlightSave = null;
    });
  }

  // A save may overlap another stroke, an undo or an exit request. Only
  // acknowledge the exact snapshot written, and serialize subsequent writes.
  Future<void> _flushChanges() async {
    try {
      while (!history.isCurrentStateSaved) {
        _delayedSaveTimer?.cancel();
        savingState.value = .saving;
        await _performSaveToFile();
      }
      _delayedSaveTimer?.cancel();
      savingState.value = .saved;
    } catch (e, st) {
      log.severe('Failed to save file: $e', e, st);
      savingState.value = .waitingToSave;
    }
  }

  Future<void> _performSaveToFile() async {
    final slots = _desk.assets ??= OrderedAssetCache.forDocument(
      FileManager.getFile(coreInfo.filePath + Editor.extension),
    );
    await _renameFileNow();

    final filePath = coreInfo.filePath + Editor.extension;
    if (mounted && _hasDocument) _storeDesk(currentPageIndex);
    final markWritten = history.captureSavePoint();
    final Uint8List bson;
    final OrderedAssetCache assets;
    coreInfo.assetCache.allowRemovingAssets = false;
    try {
      (bson, assets) = coreInfo.saveToBinary(
        currentPageIndex: currentPageIndex,
        slots: slots,
      );
    } finally {
      coreInfo.assetCache.allowRemovingAssets = true;
    }
    // Write new assets first. An interrupted save leaves existing references valid.
    for (var i = 0; i < assets.length; i++) {
      if (assets.usesFile(i, FileManager.getFile('$filePath.$i'))) continue;
      await FileManager.writeFile('$filePath.$i', await assets.getBytes(i), awaitWrite: true);
    }
    await FileManager.writeFile(filePath, bson, awaitWrite: true);
    assets.committed();
    markWritten();
    if (stows.keepVersions.value && widget.customTitle == null &&
        !Editor.isReservedPath(coreInfo.filePath)) {
      await _archive(assets.length, false);
    }
    final firstSave = !_hasDocument;
    _hasDocument = widget.customTitle == null &&
        !Editor.isReservedPath(coreInfo.filePath);
    _syncNoteProgressAndTabs();
    if (firstSave && _hasDocument && mounted) setState(() {});

    // A failed preview must never mark an otherwise saved note as unsaved.
    try {
      await FileManager.removeUnusedAssets(filePath, numAssets: assets.length);
      if (mounted && history.isCurrentStateSaved) await _writeCover(filePath);
    } catch (e, st) {
      log.warning('Could not update note preview or clean up assets', e, st);
    }
  }

  Future<void> _writeCover(String filePath) async {
    final page = coreInfo.pages.first;
    final previewHeight = page.previewHeight(lineHeight: coreInfo.lineHeight);
    final thumbnailSize = Size(720, 720 * previewHeight / page.size.width);
    final thumbnail = await EditorExporter.screenshotPage(
      coreInfo: coreInfo,
      pageIndex: 0,
      rasterizeAllStrokes: true,
      targetSize: thumbnailSize,
      cropHeight: previewHeight,
      pixelRatio: 1,
    );
    final thumbnailPng = await thumbnail.toByteData(format: .png);
    thumbnail.dispose();
    await FileManager.writeFile(
      // Note that this ends with .sbn2.p
      '$filePath.p',
      thumbnailPng!.buffer.asUint8List(),
      awaitWrite: true,
    );
  }

  /// Saves pending changes silently and exits the editor in one action,
  /// avoiding blocking SnackBars and double back taps.
  Future<void> saveAndExit() async {
    if (_exitingAfterSave || _switching) return;
    _exitingAfterSave = true;
    _rememberPage();
    try {
      await saveToFile();
      if (!mounted) return;
      if (savingState.value != .saved && !coreInfo.readOnly) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('保存失败，请重试')),
        );
        return;
      }
      final navigator = Navigator.of(context);
      if (navigator.canPop()) {
        navigator.pop();
      } else {
        context.go(HomeRoutes.routes[0].path);
      }
    } finally {
      _exitingAfterSave = false;
    }
  }

  late PageReference? _reference = widget.reference;
  var _capturing = false;
  var _captureId = 0;

  void _setReference(PageReference? sheet) {
    final previous = _reference;
    if (previous != null && previous.bytes != sheet?.bytes) {
      unawaited(MemoryImage(previous.bytes).evict());
    }
    setState(() {
      _captureId++;
      _capturing = false;
      _reference = sheet;
      if (sheet != null) _scratchpadOpen = false;
    });
  }

  Future<void> _pinReference() async {
    if (_capturing || coreInfo.pages.isEmpty || coreInfo.filePath.isEmpty) return;
    final index = currentPageIndex;
    final page = coreInfo.pages[index];
    final request = ++_captureId;
    setState(() => _capturing = true);
    try {
      final bytes = await captureStudyPage(index, maxDimension: 2048);
      if (!mounted || request != _captureId) return;
      final actualIndex = coreInfo.pages.indexOf(page);
      if (actualIndex < 0) return;
      _setReference(PageReference(
        name: coreInfo.fileName,
        page: actualIndex + 1,
        bytes: bytes,
        right: _reference?.right ?? false,
        fraction: _reference?.fraction ?? 0.4,
      ));
    } catch (e, st) {
      log.warning('Reference page capture failed', e, st);
      if (!mounted || request != _captureId) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('对照页加载失败，请等页面显示完整后重试')),
      );
    } finally {
      if (mounted && request == _captureId) setState(() => _capturing = false);
    }
  }

  var _scratchpadOpen = false;
  var _scratchpadMinimized = false;
  ScratchpadDockMode? _scratchpadDockOverride;
  var _scratchpadSplitRatio = 0.42;
  var _scratchpadOpacity = 0.90;
  Offset? _scratchpadFloatOffset;
  var _scratchpadFloatSize = const Size(420, 320);

  void _toggleScratchpad() {
    setState(() {
      if (_scratchpadOpen && _scratchpadMinimized) {
        _scratchpadMinimized = false;
      } else {
        _scratchpadOpen = !_scratchpadOpen;
        _scratchpadMinimized = false;
      }
    });
    _onViewportChanged();
  }

  ScratchpadDockMode _resolveScratchpadDockMode(BoxConstraints constraints) {
    final override = _scratchpadDockOverride;
    if (override != null) return override;
    switch (stows.scratchpadLayout.value) {
      case 'side':
        return .side;
      case 'bottom':
        return .bottom;
      case 'floating':
        return .floating;
      default:
        return constraints.maxWidth >= 760 ? .side : .bottom;
    }
  }

  void _setScratchpadDockMode(ScratchpadDockMode mode) {
    setState(() {
      _scratchpadDockOverride = mode;
      _scratchpadMinimized = false;
    });
    stows.scratchpadLayout.value = mode.name;
  }

  Future<void> _insertScratchpadPng(Uint8List pngBytes) async {
    if (coreInfo.readOnly) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('当前笔记为只读模式，无法贴入草稿')),
        );
      }
      return;
    }
    final targetPage = currentPageIndex;
    createPage(targetPage);
    final image = PngEditorImage(
      id: coreInfo.nextImageId++,
      extension: '.png',
      imageProvider: MemoryImage(pngBytes),
      pageIndex: targetPage,
      pageSize: coreInfo.pages[targetPage].size,
      onMoveImage: onMoveImage,
      onDeleteImage: onDeleteImage,
      onMiscChange: autosaveAfterDelay,
      onLoad: () => setState(() {}),
      assetCache: coreInfo.assetCache,
    );
    setState(() {
      currentTool = _focusWriting ? Pen.currentPen : Select.currentSelect;
      coreInfo.pages[targetPage].images.add(image);
      history.recordChange(HistoricAdd(strokes: const [], images: [image]));
    });
    autosaveAfterDelay();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(_focusWriting ? '已贴入当前页，退出专注后可用套索调整位置' : '已将草稿贴入当前页，可拖动调整位置'),
        ),
      );
    }
  }

  Widget _wrapBodyWithScratchpad(Widget mainBody) {
    if (!_scratchpadOpen) return mainBody;

    final colorScheme = ColorScheme.of(context);
    if (_scratchpadMinimized) {
      return Stack(
        children: [
          mainBody,
          Positioned(
            right: 14,
            bottom: 76,
            child: FilledButton.tonalIcon(
              key: const ValueKey('scratchpad-restore-pill'),
              onPressed: () => setState(() => _scratchpadMinimized = false),
              icon: const Icon(Icons.draw_outlined, size: 18),
              label: const Text('草稿纸'),
            ),
          ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final mode = _resolveScratchpadDockMode(constraints);
        final maxW = constraints.maxWidth;
        final maxH = constraints.maxHeight;

        Widget buildPanel({GestureDragUpdateCallback? onHeaderPanUpdate}) {
          final page = coreInfo.pages[currentPageIndex];
          return StudentScratchpadPanel(
            key: _focusWriting ? ObjectKey(page) : null,
            draft: _focusWriting ? page.studio.margin : null,
            onDraftChanged: _focusWriting ? (data) => _saveMargin(page, data) : null,
            penOnly: _focusWriting,
            dockMode: mode,
            onDockModeChanged: _setScratchpadDockMode,
            onMinimize: () => setState(() => _scratchpadMinimized = true),
            onClose: () => setState(() {
              _scratchpadOpen = false;
              _scratchpadMinimized = false;
            }),
            opacity: _scratchpadOpacity,
            onOpacityChanged: (v) => setState(() => _scratchpadOpacity = v),
            onHeaderPanUpdate: onHeaderPanUpdate,
            onInsertPngToNote: coreInfo.readOnly ? null : _insertScratchpadPng,
          );
        }

        if (mode == .side) {
          final sideWidth = (maxW * _scratchpadSplitRatio)
              .clamp(240.0, (maxW * 0.65).clamp(240.0, maxW));
          return Row(
            children: [
              Expanded(child: mainBody),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragUpdate: (details) {
                  if (maxW <= 0) return;
                  setState(() {
                    _scratchpadSplitRatio =
                        (_scratchpadSplitRatio - details.delta.dx / maxW)
                            .clamp(0.24, 0.62);
                  });
                },
                child: Container(
                  width: 12,
                  color: colorScheme.surfaceContainerHighest,
                  alignment: .center,
                  child: Container(
                    width: 4,
                    height: 44,
                    decoration: BoxDecoration(
                      color: colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
              SizedBox(width: sideWidth, child: buildPanel()),
            ],
          );
        }

        if (mode == .bottom) {
          final bottomHeight = (maxH * _scratchpadSplitRatio)
              .clamp(200.0, (maxH * 0.65).clamp(200.0, maxH));
          return Column(
            children: [
              Expanded(child: mainBody),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragUpdate: (details) {
                  if (maxH <= 0) return;
                  setState(() {
                    _scratchpadSplitRatio =
                        (_scratchpadSplitRatio - details.delta.dy / maxH)
                            .clamp(0.24, 0.62);
                  });
                },
                child: Container(
                  height: 12,
                  color: colorScheme.surfaceContainerHighest,
                  alignment: .center,
                  child: Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
              SizedBox(height: bottomHeight, child: buildPanel()),
            ],
          );
        }

        // Floating translucent mode: freely draggable & resizable without
        // blocking touches outside the floating card.
        final floatW = _scratchpadFloatSize.width
            .clamp(280.0, (maxW - 24).clamp(280.0, maxW));
        final floatH = _scratchpadFloatSize.height
            .clamp(220.0, (maxH - 24).clamp(220.0, maxH));
        final defaultOffset = Offset(
          (maxW - floatW - 16).clamp(8.0, maxW),
          (maxH - floatH - 72).clamp(8.0, maxH),
        );
        final currentOffset = _scratchpadFloatOffset ?? defaultOffset;
        final clampedLeft = currentOffset.dx
            .clamp(4.0, (maxW - floatW - 4).clamp(4.0, maxW));
        final clampedTop = currentOffset.dy
            .clamp(4.0, (maxH - floatH - 4).clamp(4.0, maxH));

        return Stack(
          children: [
            mainBody,
            Positioned(
              left: clampedLeft,
              top: clampedTop,
              width: floatW,
              height: floatH,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: buildPanel(
                      onHeaderPanUpdate: (details) {
                        setState(() {
                          _scratchpadFloatOffset = Offset(
                            clampedLeft + details.delta.dx,
                            clampedTop + details.delta.dy,
                          );
                        });
                      },
                    ),
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: (details) {
                        setState(() {
                          _scratchpadFloatSize = Size(
                            (floatW + details.delta.dx).clamp(280.0, maxW - 16),
                            (floatH + details.delta.dy).clamp(220.0, maxH - 16),
                          );
                        });
                      },
                      child: Container(
                        width: 24,
                        height: 24,
                        alignment: .bottomRight,
                        padding: const .all(3),
                        child: Icon(
                          Icons.south_east,
                          size: 14,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  void _applyScaleToSelection({
    required List<Stroke> strokes,
    required List<EditorImage> images,
    required Offset origin,
    required double factor,
    required bool updateSelectPath,
  }) {
    if (factor == 1 || factor <= 0) return;
    for (final stroke in strokes) {
      stroke.scale(origin, factor);
    }
    for (final image in images) {
      final r = image.dstRect;
      image.dstRect = .fromLTRB(
        origin.dx + (r.left - origin.dx) * factor,
        origin.dy + (r.top - origin.dy) * factor,
        origin.dx + (r.right - origin.dx) * factor,
        origin.dy + (r.bottom - origin.dy) * factor,
      );
    }
    if (updateSelectPath && currentTool is Select) {
      final select = currentTool as Select;
      if (select.doneSelecting) {
        final m = Matrix4.translationValues(origin.dx, origin.dy, 0)
          ..multiply(Matrix4.diagonal3Values(factor, factor, 1))
          ..multiply(Matrix4.translationValues(-origin.dx, -origin.dy, 0));
        select.selectResult.path = select.selectResult.path.transform(
          m.storage,
        );
      }
    }
  }

  void _scaleSelection(double factor) {
    if (currentTool is! Select) return;
    final select = currentTool as Select;
    if (!select.doneSelecting || select.selectResult.isEmpty) return;

    final strokes = select.selectResult.strokes.toList();
    final images = select.selectResult.images.toList();
    final origin = select.selectResult.path.getBounds().center;

    setState(() {
      _applyScaleToSelection(
        strokes: strokes,
        images: images,
        origin: origin,
        factor: factor,
        updateSelectPath: true,
      );
      history.recordChange(
        HistoricScale(
          pageIndex: select.selectResult.pageIndex,
          strokes: strokes,
          images: images,
          origin: origin,
          factor: factor,
        ),
      );
      autosaveAfterDelay();
    });
  }

  static Future<Size> _decodePngSize(Uint8List bytes) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        try {
          if (descriptor.width > 0 && descriptor.height > 0) {
            return Size(
              descriptor.width.toDouble(),
              descriptor.height.toDouble(),
            );
          }
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
    } catch (_) {
      // Fall back to a sensible default aspect ratio if PNG decoding fails.
    }
    return const Size(360, 120);
  }

  static Rect _computeTypesetPasteRect({
    required Rect? strokesBounds,
    required Size naturalSize,
    required Size pageSize,
  }) {
    final aspect = (naturalSize.width > 0 && naturalSize.height > 0)
        ? naturalSize.width / naturalSize.height
        : 3.0;
    const margin = 16.0;
    final maxW = math.max(80.0, pageSize.width - margin * 2);
    final maxH = math.max(48.0, pageSize.height - margin * 2);

    final naturalLogicalW = naturalSize.width / 3.0;
    final targetBaseW = strokesBounds != null
        ? math.max(strokesBounds.width, math.min(naturalLogicalW, maxW))
        : math.min(naturalLogicalW, maxW);
    var width = targetBaseW.clamp(math.min(180.0, maxW), maxW).toDouble();
    var height = width / aspect;
    if (height > maxH) {
      height = maxH;
      width = (height * aspect).clamp(math.min(80.0, maxW), maxW).toDouble();
    }
    if (height < CanvasImage.minImageSize) {
      height = CanvasImage.minImageSize;
      width = (height * aspect).clamp(CanvasImage.minImageSize, maxW).toDouble();
    }

    final center =
        strokesBounds?.center ??
        Offset(pageSize.width / 2, pageSize.height / 3);
    final left = (center.dx - width / 2)
        .clamp(margin, math.max(margin, pageSize.width - width - margin))
        .toDouble();
    final top = (center.dy - height / 2)
        .clamp(margin, math.max(margin, pageSize.height - height - margin))
        .toDouble();
    return Rect.fromLTWH(left, top, width, height);
  }

  Future<void> _recognizeSelectedHandwriting() async {
    if (coreInfo.readOnly) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('当前笔记为只读模式，无法贴回识别结果')),
        );
      }
      return;
    }
    if (currentTool is! Select) return;
    final select = currentTool as Select;
    if (!select.doneSelecting) return;

    final selectedStrokes = select.selectResult.strokes.toList();
    if (selectedStrokes.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            duration: Duration(seconds: 2),
            content: Text('请先用套索圈选需要识别的手写笔迹'),
          ),
        );
      }
      return;
    }

    final targetPageIndex = select.selectResult.pageIndex;
    if (targetPageIndex < 0 || targetPageIndex >= coreInfo.pages.length) return;

    final result = await showDialog<HandwritingPasteResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => HandwritingRecognitionDialog(
        strokes: selectedStrokes,
        targetLineHeight: coreInfo.lineHeight.toDouble(),
      ),
    );
    if (!mounted || result == null || result.pngBytes.isEmpty) return;

    final naturalSize = await _decodePngSize(result.pngBytes);
    if (!mounted || targetPageIndex >= coreInfo.pages.length) return;

    final page = coreInfo.pages[targetPageIndex];
    final bounds = computeStrokesBounds(selectedStrokes);
    final dstRect = _computeTypesetPasteRect(
      strokesBounds: bounds,
      naturalSize: naturalSize,
      pageSize: page.size,
    );

    final image = PngEditorImage(
      id: coreInfo.nextImageId++,
      extension: '.png',
      imageProvider: MemoryImage(result.pngBytes),
      pageIndex: targetPageIndex,
      pageSize: page.size,
      naturalSize: naturalSize,
      dstRect: dstRect,
      srcRect: Offset.zero & naturalSize,
      onMoveImage: onMoveImage,
      onDeleteImage: onDeleteImage,
      onMiscChange: autosaveAfterDelay,
      onLoad: () => setState(() {}),
      assetCache: coreInfo.assetCache,
    );

    setState(() {
      if (result.replaceOriginal) {
        final removedStrokes = <Stroke>[];
        for (final stroke in selectedStrokes) {
          if (page.strokes.remove(stroke)) {
            removedStrokes.add(stroke);
          }
        }
        select.unselect();
        if (removedStrokes.isNotEmpty) {
          history.recordChange(
            HistoricDelete(strokes: removedStrokes, images: const []),
          );
        }
      }
      createPage(targetPageIndex);
      page.images.add(image);
      history.recordChange(HistoricAdd(strokes: const [], images: [image]));
      page.redrawStrokes();
    });
    autosaveAfterDelay();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          content: Text('已转换为印刷体贴入当前页'),
        ),
      );
    }
  }

  Future<void> _openQuickNoteSwitcher() async {
    final recent = await FileManager.getRecentlyAccessed();
    final pinned = stows.pinnedNotes.value;
    final current = coreInfo.filePath;
    final ordered = <String>[];
    for (final item in pinned) {
      if (item != current &&
          !ordered.contains(item) &&
          (FileManager.doesFileExist(item + Editor.extension) ||
              FileManager.doesFileExist(item + Editor.extensionOldJson))) {
        ordered.add(item);
      }
    }
    for (final item in recent) {
      if (item != current && !ordered.contains(item)) {
        ordered.add(item);
      }
    }
    if (!mounted) return;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) {
        var filter = '';
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final visible = filter.isEmpty
                ? ordered
                : ordered
                      .where((p) => p.toLowerCase().contains(filter))
                      .toList();
            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.65,
                ),
                child: Column(
                  mainAxisSize: .min,
                  children: [
                    Padding(
                      padding: const .fromLTRB(16, 0, 16, 8),
                      child: Row(
                        children: [
                          const Icon(Icons.swap_horiz, size: 20),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              '快速切换笔记（自动静默保存当前页）',
                              style: TextStyle(
                                fontWeight: .w600,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          Text(
                            '共 ${ordered.length} 篇',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    if (ordered.length > 6)
                      Padding(
                        padding: const .fromLTRB(16, 0, 16, 8),
                        child: TextField(
                          onChanged: (v) => setSheetState(
                            () => filter = v.trim().toLowerCase(),
                          ),
                          decoration: const InputDecoration(
                            isDense: true,
                            prefixIcon: Icon(Icons.search, size: 18),
                            hintText: '筛选笔记名称…',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    if (visible.isEmpty)
                      const Padding(
                        padding: .all(28),
                        child: Text('暂无其他可切换的最近笔记'),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: visible.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, index) {
                            final path = visible[index];
                            final name = path.substring(
                              path.lastIndexOf('/') + 1,
                            );
                            final folder = path.substring(
                              0,
                              path.lastIndexOf('/') + 1,
                            );
                            final isPinned = pinned.contains(path);
                            return ListTile(
                              dense: true,
                              leading: Icon(
                                isPinned
                                    ? Icons.push_pin
                                    : Icons.description_outlined,
                                size: 18,
                              ),
                              title: Text(
                                name,
                                maxLines: 1,
                                overflow: .ellipsis,
                              ),
                              subtitle: folder == '/'
                                  ? null
                                  : Text(
                                      folder,
                                      maxLines: 1,
                                      overflow: .ellipsis,
                                      style: const TextStyle(fontSize: 11),
                                    ),
                              onTap: () => Navigator.pop(sheetCtx, path),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    if (chosen == null || !mounted) return;
    await _switchToDocumentTab(chosen);
  }

  late final _filenameFormKey = GlobalKey<FormState>();
  late final filenameTextEditingController = TextEditingController();
  Timer? _renameTimer;
  void renameFile([String? _]) {
    _renameTimer?.cancel();
    _renameTimer = Timer(const Duration(seconds: 5), () async {
      await _inFlightSave;
      if (mounted) await _renameFileNow();
    });
  }

  Future<void> _renameFileNow() async {
    _renameTimer?.cancel();
    final newName = filenameTextEditingController.text.trim();
    if (newName == coreInfo.fileName) return;

    if (_filenameFormKey.currentState?.validate() ??
        _validateFilenameTextField(newName) == null) {
      final source = FileManager.existingNoteFile(coreInfo.filePath) ??
          coreInfo.filePath + Editor.extension;
      final ext = p.extension(source);
      _desk.assets ??= OrderedAssetCache.forDocument(
        FileManager.getFile(coreInfo.filePath + Editor.extension),
      );
      final moved = await FileManager.moveFile(source, newName + ext);
      coreInfo.filePath = moved.substring(0, moved.length - ext.length);
      needsNaming = false;
      _syncNoteProgressAndTabs();
      if (mounted) setState(() {});
    }

    final actualName = coreInfo.fileName;
    if (actualName != newName) {
      // update text field if renamed differently
      filenameTextEditingController.value = filenameTextEditingController.value
          .copyWith(
            text: actualName,
            selection: TextSelection.fromPosition(
              TextPosition(offset: actualName.length),
            ),
            composing: TextRange.empty,
          );
    }
  }

  String? _validateFilenameTextField(String? newName) {
    if (newName == null) return null;
    return FileManager.validateFilename(newName);
  }

  void updateColorBar(Color color) {
    if (stows.recentColorsDontSavePresets.value) {
      if (ColorBar.colorPresets.any(
        (colorPreset) => colorPreset.color == color,
      )) {
        return;
      }
    }

    final newColorString = color.toARGB32().toString();

    // migrate from old pref format
    if (stows.recentColorsChronological.value.length !=
        stows.recentColorsPositioned.value.length) {
      log.info(
        'MIGRATING recentColors: ${stows.recentColorsChronological.value.length} vs ${stows.recentColorsPositioned.value.length}',
      );
      stows.recentColorsChronological.value = List.of(
        stows.recentColorsPositioned.value,
      );
    }

    if (stows.pinnedColors.value.contains(newColorString)) {
      // do nothing, color is already pinned
    } else if (stows.recentColorsPositioned.value.contains(newColorString)) {
      // if it's already a recent color, move it to the top
      stows.recentColorsChronological.value.remove(newColorString);
      stows.recentColorsChronological.value.add(newColorString);
      stows.recentColorsChronological.notifyListeners();
    } else {
      if (stows.recentColorsPositioned.value.length >=
          stows.recentColorsLength.value) {
        // if full, replace the oldest color with the new one
        final removedColorString = stows.recentColorsChronological.value
            .removeAt(0);
        stows.recentColorsChronological.value.add(newColorString);
        final int removedColorPosition = stows.recentColorsPositioned.value
            .indexOf(removedColorString);
        stows.recentColorsPositioned.value[removedColorPosition] =
            newColorString;
      } else {
        // if not full, add the new color to the end
        stows.recentColorsChronological.value.add(newColorString);
        stows.recentColorsPositioned.value.insert(0, newColorString);
      }
      stows.recentColorsChronological.notifyListeners();
      stows.recentColorsPositioned.notifyListeners();
    }
  }

  /// Prompts the user to pick photos from their device.
  /// Returns the number of photos picked.
  ///
  /// If [photoInfos] is provided, it will be used instead of the file picker.
  Future<int> _pickPhotos([List<_PhotoInfo>? photoInfos]) async {
    if (coreInfo.readOnly) return 0;

    final currentPageIndex = this.currentPageIndex;

    photoInfos ??= await _pickPhotosWithFilePicker();
    if (photoInfos.isEmpty) return 0;

    /// Some Android platforms allow selecting a pdf here.
    /// Tell user to use the Import PDF function instead.
    var triedToPickPdf = false;

    final images = <EditorImage>[];
    for (final _PhotoInfo photoInfo in photoInfos) {
      if (photoInfo.extension.toLowerCase() == '.pdf') {
        triedToPickPdf = true;
        continue;
      } else if (photoInfo.extension.toLowerCase() == '.svg') {
        images.add(
          SvgEditorImage(
            id: coreInfo.nextImageId++,
            svgString: utf8.decode(photoInfo.bytes),
            svgFile: null,
            pageIndex: currentPageIndex,
            pageSize: coreInfo.pages[currentPageIndex].size,
            onMoveImage: onMoveImage,
            onDeleteImage: onDeleteImage,
            onMiscChange: autosaveAfterDelay,
            onLoad: () => setState(() {}),
            assetCache: coreInfo.assetCache,
          ),
        );
      } else {
        images.add(
          PngEditorImage(
            id: coreInfo.nextImageId++,
            extension: photoInfo.extension,
            imageProvider: MemoryImage(photoInfo.bytes),
            pageIndex: currentPageIndex,
            pageSize: coreInfo.pages[currentPageIndex].size,
            onMoveImage: onMoveImage,
            onDeleteImage: onDeleteImage,
            onMiscChange: autosaveAfterDelay,
            onLoad: () => setState(() {}),
            assetCache: coreInfo.assetCache,
          ),
        );
      }
    }

    if (images.isNotEmpty) {
      // use the Select tool so that the user can move the new image
      currentTool = Select.currentSelect;

      history.recordChange(HistoricAdd(strokes: const [], images: images));
      createPage(currentPageIndex);
      coreInfo.pages[currentPageIndex].images.addAll(images);
      autosaveAfterDelay();
    }

    if (triedToPickPdf && mounted) {
      await showDialog(
        context: context,
        builder: (context) => AdaptiveAlertDialog(
          title: Text(t.editor.photoPdfError.title),
          content: Text(t.editor.photoPdfError.message),
          actions: [
            CupertinoDialogAction(
              child: Text(t.common.done),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      );
    }

    return images.length;
  }

  Future<List<_PhotoInfo>> _pickPhotosWithFilePicker() async {
    final List<PlatformFile> files = await FilePicker.pickFiles(
      type: FileType.custom,
      // Taken from
      // https://github.com/brendan-duncan/image/blob/main/doc/formats.md
      // (plus .svg)
      allowedExtensions: [
        'jpg',
        'jpeg',
        'png',
        'gif',
        'tiff',
        'bmp',
        'tga',
        'ico',
        'pvrtc',
        'svg',
        'webp',
        'psd',
        'exr',
      ],
    );
    if (files.isEmpty) return const [];

    return Future.wait([
      for (final file in files)
        () async {
          final extension = p.extension(file.path ?? file.name);
          if (extension.isEmpty) return null;
          final bytes = await file.readAsBytes();
          return _PhotoInfo(bytes, extension);
        }(),
    ]).then((list) => list.nonNulls.toList());
  }

  /// Prompts the user to pick one or more PDFs to import.
  /// Returns whether at least one PDF was imported.
  Future<bool> importPdf() async {
    if (coreInfo.readOnly) return false;
    if (!Editor.canRasterPdf) return false;

    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (files.isEmpty) return false;

    var importedAny = false;
    for (final file in files) {
      final resolved = await StudentBatchImport.resolveLocalPath(
        BatchImportItem(
          name: file.name,
          path: file.path,
          readBytes: file.readAsBytes,
        ),
      );
      if (resolved == null) continue;
      final ok = await importPdfFromFilePath(resolved.path);
      if (ok) importedAny = true;
    }
    return importedAny;
  }

  Future<bool> importPdfFromFilePath(String path) async {
    final pdfDocument = await coreInfo.assetCache.pdfDocumentCache.load(path);
    // Measure all sheets once at import, including mixed page orientations.
    await pdfDocument.loadPagesProgressively<void>();
    if (!mounted) return false;
    if (pdfDocument.pages.isEmpty) {
      return false;
    }

    // insert before the empty page
    _beforePageChange();
    final startPageIndex = coreInfo.pages.length - 1;
    final newPages = <EditorPage>[];

    for (final pdfPage in pdfDocument.pages) {
      assert(pdfPage.pageNumber >= 1, 'pdfrx page numbers start at 1');

      // Resize to a similar size to other pages
      final pageSize = EditorPage.normalizePageSize(
        pdfPage.width,
        pdfPage.height,
      );

      final pageIndex = coreInfo.pages.length - 1;
      final page = EditorPage(
        size: pageSize,
        backgroundImage: PdfEditorImage(
          id: coreInfo.nextImageId++,
          pdfBytes: null,
          pdfFile: File(path),
          pdfPage: pdfPage.pageNumber - 1,
          pageIndex: pageIndex,
          pageSize: pageSize,
          naturalSize: pdfPage.size,
          onMoveImage: onMoveImage,
          onDeleteImage: onDeleteImage,
          onMiscChange: autosaveAfterDelay,
          onLoad: () => setState(() {}),
          assetCache: coreInfo.assetCache,
        ),
      );
      coreInfo.pages.insert(pageIndex, page);
      listenToQuillChanges(page.quill);
      newPages.add(page);
    }

    _afterPageChange();
    history.recordChange(
      HistoricMultiplePageInsert(pageIndex: startPageIndex, pages: newPages),
    );

    if (mounted) setState(() {});

    autosaveAfterDelay();

    return true;
  }

  Future paste() async {
    /// Maps image formats to their file extension.
    const Map<SimpleFileFormat, String> formats = {
      Formats.jpeg: '.jpeg',
      Formats.png: '.png',
      Formats.gif: '.gif',
      Formats.tiff: '.tiff',
      Formats.bmp: '.bmp',
      Formats.ico: '.ico',
      Formats.svg: '.svg',
      Formats.webp: '.webp',
    };

    final reader = await SystemClipboard.instance?.read();
    if (reader == null) return;

    final List<_PhotoInfo> photoInfos = [];
    final List<ReadProgress> progresses = [];

    for (final format in formats.keys) {
      if (!reader.canProvide(format)) continue;
      final progress = reader.getFile(format, (file) async {
        final builder = BytesBuilder(copy: false);
        await for (final chunk in file.getStream()) {
          builder.add(chunk);
        }

        final bytes = builder.takeBytes();
        if (bytes.isEmpty) {
          log.warning('Pasted empty file: $file (${formats[format]})');
          return;
        }

        final String extension;
        if (file.fileName != null) {
          extension = file.fileName!.substring(file.fileName!.lastIndexOf('.'));
        } else {
          extension = formats[format]!;
        }

        photoInfos.add(_PhotoInfo(bytes, extension));
      });
      if (progress != null) progresses.add(progress);
    }

    while (progresses.isNotEmpty) {
      progresses.removeWhere((progress) => progress.fraction.value == 1);
      await Future.delayed(const Duration(milliseconds: 50));
    }

    await _pickPhotos(photoInfos);
  }

  Future<void> _chooseExport() async {
    final format = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 440),
      builder: (ctx) => SafeArea(
        child: ListView(
          padding: const .fromLTRB(12, 0, 12, 16),
          shrinkWrap: true,
          children: [
            for (final item in const [
              ('PDF', Icons.picture_as_pdf_outlined, '整本笔记'),
              ('PNG', Icons.image_outlined, '当前页图片'),
              ('SBA', Icons.edit_note_rounded, '可编辑的笔记副本'),
            ])
              ListTile(
                leading: Icon(item.$2),
                title: Text(item.$3),
                trailing: Text(item.$1),
                onTap: () => Navigator.pop(ctx, item.$1),
              ),
          ],
        ),
      ),
    );
    if (!mounted || format == null || coreInfo.pages.isEmpty) return;
    switch (format) {
      case 'PDF':
        await exportAsPdf(context);
      case 'SBA':
        await exportAsSba(context);
      case 'PNG':
        await exportAsPng(context);
    }
  }

  Future exportAsPdf(BuildContext context) async {
    final pdf = await EditorExporter.generatePdf(coreInfo, context);
    final bytes = await pdf.save();
    if (!context.mounted) return;
    await FileManager.exportFile(
      '${coreInfo.fileName}.pdf',
      bytes,
      context: context,
    );
  }

  /// Exports the current note as an SBA (Saber Archive) file.
  Future exportAsSba(BuildContext context) async {
    final sba = await coreInfo.saveToSba(currentPageIndex: currentPageIndex);
    if (!context.mounted) return;
    await FileManager.exportFile(
      '${coreInfo.fileName}.sba',
      Uint8List.fromList(sba),
      context: context,
    );
  }

  /// Exports the current page as a PNG image file.
  ///
  /// This captures the canvas natively via [EditorExporter.screenshotPage],
  /// which guarantees the correct background color and omits UI elements
  /// like selection bounds or the text cursor. It computes a dynamic [pixelRatio]
  /// to ensure high quality while averting Out-Of-Memory exceptions on large canvases.
  Future exportAsPng(BuildContext context) async {
    final page = coreInfo.pages[currentPageIndex];

    const maxRasterizableSize = 3000.0;
    var targetPixelRatio = maxRasterizableSize / page.size.longestSide;
    if (targetPixelRatio > 1) targetPixelRatio = 1;

    try {
      final image = await EditorExporter.screenshotPage(
        coreInfo: coreInfo,
        pageIndex: currentPageIndex,
        rasterizeAllStrokes: true,
        pixelRatio: targetPixelRatio,
      );
      final pngBytes = await image.toByteData(format: .png);
      image.dispose();

      if (!context.mounted) return;
      await FileManager.exportFile(
        '${coreInfo.fileName}_page_${currentPageIndex + 1}.png',
        pngBytes!.buffer.asUint8List(),
        isImage: true,
        context: context,
      );
    } catch (e, st) {
      log.severe('Failed to export PNG', e, st);
    }
  }

  Future<Uint8List> captureStudyPage(int pageIndex, {double maxDimension = 1600}) =>
      captureStudyPageImage(coreInfo, pageIndex, context, maxDimension: maxDimension);

  /// Read saved notes whose file modification dates fall in the selected range.
  /// The range describes files, not the time individual strokes were written.
  Stream<({String reference, Uint8List image})> captureStudyDateRange(DateTimeRange range) =>
      captureStudyNotesInDateRange(range, context);

  void _openNoteMistakesSheet({bool startOnVocab = false}) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final activePage = currentPageIndex;
    Widget buildDrawer() => _EditorStudySideDrawer(
      notePath: coreInfo.filePath,
      noteName: coreInfo.fileName,
      currentPageIndex: activePage,
      initialVocabTab: startOnVocab,
      onClipCurrentPage: () => unawaited(openStudentReview()),
    );

    if (screenWidth >= 720) {
      showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: '关闭学习侧栏',
        barrierColor: Colors.black.withValues(alpha: 0.25),
        transitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (dialogCtx, _, _) => Align(
          alignment: .centerRight,
          child: Material(
            color: ColorScheme.of(dialogCtx).surface,
            elevation: 8,
            child: SizedBox(
              width: 420,
              height: double.infinity,
              child: buildDrawer(),
            ),
          ),
        ),
        transitionBuilder: (_, anim, _, child) => SlideTransition(
          position: Tween(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
          child: child,
        ),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: ColorScheme.of(context).surface,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.80,
        child: buildDrawer(),
      ),
    );
  }

  Future<void> _switchToDocumentTab(String targetPath) async {
    final normTarget = StudentFolderStyle.normalizeFolderPath(targetPath);
    final normCurrent = StudentFolderStyle.normalizeFolderPath(
      coreInfo.filePath,
    );
    if (normTarget.isEmpty || normTarget == normCurrent) return;
    if (_switching || _exitingAfterSave) return;
    _switching = true;
    try {
      _rememberPage();
      _syncNoteProgressAndTabs();
      await saveToFile();
      if (!mounted) return;
      if (!coreInfo.readOnly && savingState.value != .saved) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('当前笔记未保存，已暂停切换。请重试。')),
        );
        return;
      }
      if (FileManager.existingNoteFile(normTarget) == null) {
        NoteProgressStore.remove(normTarget);
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('找不到这份笔记，已移除失效的标签页')),
        );
        return;
      }
      GoRouter.of(context).pushReplacement(
        RoutePaths.editFilePath(normTarget),
        extra: _reference,
      );
    } finally {
      _switching = false;
    }
  }

  Future<void> openStudentReview() async {
    final pageIndex = currentPageIndex;
    final page = coreInfo.pages[pageIndex];
    final pieces = <String>[];
    final typedText = page.quill.controller.document.toPlainText().trim();
    if (typedText.isNotEmpty) pieces.add(typedText);
    var pdfFailed = false;
    for (final image in [?page.backgroundImage, ...page.images]) {
      if (image is! PdfEditorImage) continue;
      try {
        final document = await coreInfo.assetCache.pdfDocumentCache.load(
          image.pdfFile?.path ?? 'inline_pdf_${image.id}.pdf',
          pdfBytes: image.pdfBytes,
        );
        final pdfPage = await PdfEditorImage.resolvePage(document, image.pdfPage);
        final extracted = await pdfPage.loadText();
        final text = extracted?.fullText.trim() ?? '';
        if (text.isNotEmpty) pieces.add(text);
      } catch (_) {
        pdfFailed = true;
      }
    }
    Uint8List? sourceImage;
    var captureFailed = false;
    try {
      sourceImage = await captureStudyPage(pageIndex, maxDimension: 2400);
    } catch (_) {
      captureFailed = true;
    }
    if (!mounted) return;
    var wholePage = true;
    Rect? sourceRegion;
    if (sourceImage != null) {
      final selected = await showDialog<StudyRegionSelection>(
        context: context, barrierDismissible: false,
        builder: (_) => StudyRegionDialog(png: sourceImage!),
      );
      if (!mounted || selected == null) return;
      sourceImage = selected.bytes;
      wholePage = selected.wholePage;
      if (!wholePage) sourceRegion = selected.pageFraction;
    }
    final warning = '${pdfFailed ? '部分 PDF 文字提取失败。' : ''}'
        '${captureFailed ? '原页截图失败。' : ''}';
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => StudentAiDialog(
        initialText: wholePage ? pieces.join('\n\n') : '',
        sourceImage: sourceImage,
        sourceRegion: sourceRegion,
        sourceReference: '${coreInfo.filePath} · 第 ${pageIndex + 1} 页',
        sourcePageIndex: pageIndex,
        pageCount: coreInfo.pages.length,
        capturePage: (index) => captureStudyPage(index),
        captureDateRange: captureStudyDateRange,
        sourceNotice: wholePage
            ? '$warning已载入整页截图与文字层；可直接离线收入错题本，或调用自配 AI 接口解析。'
            : '已框选区域；可直接离线收入错题本，或调用自配 AI 接口解析。',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final platform = Theme.of(context).platform;
    final width = MediaQuery.sizeOf(context).width;
    final narrow = width < 580;
    final canCompare = widget.customTitle == null && width >= 720;
    final comparing = _reference != null && !_scratchpadOpen;
    final isToolbarVertical =
        stows.editorToolbarAlignment.value == .left ||
        stows.editorToolbarAlignment.value == .right;

    _renderedPage = currentPageIndex;
    final canWrite = widget.customTitle == null && !coreInfo.readOnly;
    final canShowTabs = widget.customTitle == null &&
        coreInfo.filePath != Whiteboard.filePath &&
        stows.openDocumentTabs.value.length >= 2;
    final pageLabel = currentPageIndex >= coreInfo.readablePageCount
        ? '续写页'
        : '${currentPageIndex + 1} / ${coreInfo.readablePageCount}';
    final Widget canvas = CanvasGestureDetector(
      key: _canvasGestureDetectorKey,
      penOnly: _directPen,
      seamless: _seamless,
      penPriority: Platform.isAndroid && !coreInfo.readOnly &&
          currentTool != Tool.textEditing &&
          stows.autoDisableFingerDrawingWhenStylusDetected.value &&
          !stows.hideFingerDrawingToggle.value,
      onPalmRejected: _rejectActivePalm,
      onInverted: _temporaryEraser,
      showHud: !_focusWriting,
      onPressInk: _holdInk,
      onWheelMove: _wheelMove,
      onWheelEnd: _wheelEnd,
      onPenPosition: _trackTip,
      eraserRadius: _screenEraserRadius,
      onDoubleTouch: _openExcerpt,
      filePath: coreInfo.filePath,
      isDrawGesture: isDrawGesture,
      onInteractionEnd: onInteractionEnd,
      onContactCountChanged: onContactCountChanged,
      onDrawStart: onDrawStart,
      onDrawUpdate: onDrawUpdate,
      onDrawEnd: onDrawEnd,
      onHovering: onHovering,
      onHoveringEnd: onHoveringEnd,
      onStylusButtonChanged: onStylusButtonChanged,
      updatePointerData: updatePointerData,
      undo: undo,
      redo: redo,
      pages: coreInfo.pages,
      initialPageIndex: coreInfo.initialPageIndex,
      pageBuilder: pageBuilder,
      isTextEditing: () => currentTool == Tool.textEditing,
      placeholderPageBuilder: (BuildContext context, int pageIndex) {
        return Canvas(
          seamless: _seamless,
          path: coreInfo.filePath,
          page: coreInfo.pages[pageIndex],
          pageIndex: 0,
          textEditing: false,
          coreInfo: EditorCoreInfo.placeholder,
          currentStroke: null,
          currentStrokeDetectedShape: null,
          currentSelection: null,
          placeholder: true,
          setAsBackground: null,
          currentTool: currentTool,
          currentScale: double.minPositive,
        );
      },
      transformationController: _transformationController,
    );

    final readonlyBanner = ReadOnlyBanner(
      coreInfo.readOnlyReason,
      action: coreInfo.readOnlyReason == .versionTooNew
          ? showVersionTooNewDialog
          : coreInfo.readOnlyReason == .corrupted ? _timeline : null,
    );

    final Widget toolbar = Collapsible(
      axis: isToolbarVertical ? .horizontal : .vertical,
      collapsed: DynamicMaterialApp.isFullscreen
          ? !stows.editorToolbarShowInFullscreen.value
          : _toolbarCollapsed,
      maintainState: true,
      child: SafeArea(
        bottom: stows.editorToolbarAlignment.value != .up,
        child: Toolbar(
          readOnly: coreInfo.readOnly,
          setTool: (tool) {
            if (tool is Eraser && currentTool is Eraser) {
              // setTool(Eraser) is a special case to toggle the eraser on/off
              tool = _lastNonEraserTool;
            }

            if (tool != currentTool) {
              Pen.cancelHoldToShape();
            }
            currentTool = tool;

            if (tool is Highlighter) {
              Highlighter.currentHighlighter = tool;
            } else if (tool is Pencil) {
              Pencil.currentPencil = tool;
            } else if (tool is Pen) {
              Pen.currentPen = tool;
            }

            if (mounted) setState(() {});
          },
          currentTool: currentTool,
          duplicateSelection: () {
            final select = currentTool as Select;
            if (!select.doneSelecting) return;

            setState(() {
              final page = coreInfo.pages[select.selectResult.pageIndex];
              final strokes = select.selectResult.strokes;
              final images = select.selectResult.images;

              const duplicationFeedbackOffset = Offset(25, -25);

              final duplicatedStrokes = strokes.map((stroke) {
                return stroke.copy()..shift(duplicationFeedbackOffset);
              }).toList();

              final duplicatedImages = images.map((image) {
                return image.copy()
                  ..id = coreInfo.nextImageId++
                  ..dstRect.shift(duplicationFeedbackOffset);
              }).toList();

              page.strokes.addAll(duplicatedStrokes);
              page.images.addAll(duplicatedImages);

              select.selectResult = select.selectResult.copyWith(
                strokes: duplicatedStrokes,
                images: duplicatedImages,
                path: select.selectResult.path.shift(duplicationFeedbackOffset),
              );

              history.recordChange(
                HistoricAdd(
                  strokes: duplicatedStrokes,
                  images: duplicatedImages,
                ),
              );
              autosaveAfterDelay();
            });
          },
          deleteSelection: () {
            final select = currentTool as Select;
            if (!select.doneSelecting) {
              return;
            }

            setState(() {
              final page = coreInfo.pages[select.selectResult.pageIndex];
              final strokes = select.selectResult.strokes;
              final images = select.selectResult.images;

              for (final stroke in strokes) {
                page.strokes.remove(stroke);
              }
              for (final image in images) {
                page.images.remove(image);
              }

              select.unselect();

              history.recordChange(
                HistoricDelete(strokes: strokes, images: images),
              );
              autosaveAfterDelay();
            });
          },
          scaleSelection: _scaleSelection,
          recognizeSelection: _recognizeSelectedHandwriting,
          setColor: (color) {
            setState(() {
              updateColorBar(color);

              if (currentTool is Highlighter) {
                (currentTool as Highlighter).color = color.withAlpha(
                  MemoryTape.isTapeModeEnabled.value
                      ? MemoryTape.tapeAlpha
                      : Highlighter.alpha,
                );
                InkProfiles.remember(currentTool as Highlighter);
              } else if (currentTool is Pen) {
                (currentTool as Pen).color = color;
                InkProfiles.remember(currentTool as Pen);
              } else if (currentTool is Select) {
                // Changes color of selected strokes
                final select = currentTool as Select;
                if (select.doneSelecting) {
                  final strokes = select.selectResult.strokes;
                  if (strokes.isEmpty) return;

                  final colorChanges = <Stroke, Change<Color>>{};
                  for (final stroke in strokes) {
                    colorChanges[stroke] = Change(
                      previous: stroke.color,
                      current: color,
                    );
                    stroke.color = color;
                  }

                  history.recordChange(
                    HistoricColorChange(
                      pageIndex: strokes.first.pageIndex,
                      colorChanges: colorChanges,
                    ),
                  );
                  autosaveAfterDelay();
                }
              }
            });
          },
          quillFocus: quillFocus,
          textEditing: currentTool == Tool.textEditing,
          toggleTextEditing: () => setState(() {
            if (currentTool == Tool.textEditing) {
              currentTool = Pen.currentPen;
              for (final page in coreInfo.pages) {
                // unselect text, but maintain cursor position
                page.quill.controller.moveCursorToPosition(
                  page.quill.controller.selection.extentOffset,
                );
                page.quill.focusNode.unfocus();
              }
            } else {
              currentTool = Tool.textEditing;
              quillFocus.value = coreInfo.pages[currentPageIndex].quill
                ..focusNode.requestFocus();
            }
          }),
          undo: undo,
          isUndoPossible: history.canUndo,
          redo: redo,
          isRedoPossible: history.canRedo,
          toggleFingerDrawing: () {
            stows.editorFingerDrawing.value = !stows.editorFingerDrawing.value;
            lastSeenPointerCount = 0;
          },
          pickPhoto: _pickPhotos,
          paste: paste,
          exportAsSba: exportAsSba,
          exportAsPdf: exportAsPdf,
          exportAsPng: exportAsPng,
        ),
      ),
    );

    final Widget body;
    if (_focusWriting) {
      body = Stack(
        fit: .expand,
        children: [
          // Reserve a slim dock. No layout shift when the bar fades out.
          Padding(
            padding: InkDock.current.bottom
                ? const .only(bottom: 60) : const .only(top: 60),
            child: canvas,
          ),
          FocusWriting(
            studio: _studioAction,
            onDockChanged: _refreshStudio,
            onPractice: _scratchpadOpen ? _practice : null,
            partial: _partial,
            recording: _sound.recording != null,
            playing: _sound.playing != null,
            writeEnlarged: (event, target) =>
                _canvasGestureDetectorKey.currentState?.writeEnlarged(event, target),
            position: _penPosition,
            tool: currentTool,
            choose: _chooseFocusTool,
            undo: history.canUndo ? undo : null,
            redo: history.canRedo ? redo : null,
            exit: _toggleFocusWriting,
            scratchpad: _toggleScratchpad,
            scratchpadOpen: _scratchpadOpen,
            page: pageLabel,
            pages: _showPages,
          ),
        ],
      );
    } else if (isToolbarVertical) {
      final editorToolbarAlignment = stows.editorToolbarAlignment.value;
      body = Row(
        textDirection: editorToolbarAlignment == .left ? .ltr : .rtl,
        children: [
          toolbar,
          Expanded(
            child: Column(
              children: [
                Expanded(
                  child: SafeArea(
                    left: editorToolbarAlignment != .left,
                    right: editorToolbarAlignment != .right,
                    child: canvas,
                  ),
                ),
                readonlyBanner,
              ],
            ),
          ),
        ],
      );
    } else {
      final editorToolbarAlignment = stows.editorToolbarAlignment.value;
      body = Column(
        verticalDirection: editorToolbarAlignment == .up ? .up : .down,
        children: [
          Expanded(
            child: SafeArea(
              top: editorToolbarAlignment != .up,
              bottom: editorToolbarAlignment != .down,
              child: canvas,
            ),
          ),
          toolbar,
          readonlyBanner,
        ],
      );
    }

    return ValueListenableBuilder(
      valueListenable: savingState,
      builder: (context, savingState, child) {
        // Automatically save and exit cleanly on first back action without
        // blocking the user behind a SnackBar or requiring a second back press.
        return PopScope(
          canPop: !_focusWriting && savingState == .saved,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) {
              _rememberPage();
              _syncNoteProgressAndTabs();
              return;
            }
            if (_desk.gap) {
              setState(() => _desk.gap = false);
              return;
            }
            if (_focusWriting) {
              _toggleFocusWriting();
              return;
            }
            unawaited(saveAndExit());
          },
          child: child!,
        );
      },
      child: Scaffold(
        backgroundColor: Theme.brightnessOf(context) == .dark
            ? SaberTheme.darkCanvas
            : const Color(0xFFEEF1F2),
        appBar: _focusWriting || DynamicMaterialApp.isFullscreen
            ? null
            : AppBar(
                toolbarHeight: narrow ? 54 : 60,
                scrolledUnderElevation: 0,
                elevation: 0,
                backgroundColor: colorScheme.surface,
                iconTheme: IconThemeData(size: 21, color: colorScheme.onSurface),
                actionsIconTheme: IconThemeData(size: 21, color: colorScheme.onSurface),
                titleSpacing: 0,
                centerTitle: false,
                bottom: _showTabs && canShowTabs
                    ? PreferredSize(
                        preferredSize: const Size.fromHeight(42),
                        child: _EditorDocumentTabsBar(
                          currentPath: coreInfo.filePath,
                          onSelectTab: _switchToDocumentTab,
                          onOpenSwitcher: _openQuickNoteSwitcher,
                          onCloseTab: (path) {
                            NoteProgressStore.closeTab(path);
                            setState(() {});
                          },
                        ),
                      )
                    : null,
                title: widget.customTitle != null
                    ? Text(
                        widget.customTitle!,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: .w600,
                        ),
                      )
                    : Form(
                        key: _filenameFormKey,
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        child: TextFormField(
                          decoration: const InputDecoration(
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            isDense: true,
                          ),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: .w600,
                          ),
                          controller: filenameTextEditingController,
                          onChanged: renameFile,
                          autofocus: needsNaming,
                          validator: _validateFilenameTextField,
                        ),
                      ),
                leading: SaveIndicator(
                  savingState: savingState,
                  triggerSave: saveAndExit,
                ),
                actions: [
                  if (coreInfo.pages.isNotEmpty &&
                      currentPageIndex < coreInfo.pages.length &&
                      coreInfo.pages[currentPageIndex].strokes.any(
                        MemoryTape.isTapeStroke,
                      ))
                    ValueListenableBuilder<int>(
                      valueListenable: MemoryTape.revision,
                      builder: (context, _, _) {
                        final pageStrokes =
                            coreInfo.pages[currentPageIndex].strokes;
                        final allRevealed = pageStrokes
                            .where(MemoryTape.isTapeStroke)
                            .every(MemoryTape.isRevealed);
                        void toggleTape() {
                          MemoryTape.setPageRevealed(pageStrokes, !allRevealed);
                          coreInfo.pages[currentPageIndex].redrawStrokes();
                        }
                        if (narrow) {
                          return IconButton(
                            tooltip: allRevealed ? '全部盖上' : '全部揭开',
                            onPressed: toggleTape,
                            icon: Icon(allRevealed ? Icons.visibility_off : Icons.visibility),
                          );
                        }
                        return Padding(
                          padding: const .only(right: 4),
                          child: TextButton.icon(
                            key: const ValueKey('editor-memory-tape-peek-all'),
                            style: TextButton.styleFrom(
                              visualDensity: .compact,
                              padding: const .symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              backgroundColor: colorScheme.primaryContainer
                                  .withValues(alpha: 0.7),
                            ),
                            onPressed: toggleTape,
                            icon: Icon(
                              allRevealed
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 16,
                            ),
                            label: Text(
                              allRevealed ? '全部盖上' : '全部揭开',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        );
                      },
                    ),
                  if (width >= 840 && !coreInfo.readOnly &&
                      (comparing || _toolbarCollapsed || _scratchpadOpen)) ...[
                    IconButton(
                      key: const ValueKey('editor-quick-undo'),
                      tooltip: '撤销',
                      icon: const Icon(Icons.undo_rounded),
                      onPressed: history.canUndo ? undo : null,
                    ),
                    IconButton(
                      key: const ValueKey('editor-quick-redo'),
                      tooltip: '重做',
                      icon: const Icon(Icons.redo_rounded),
                      onPressed: history.canRedo ? redo : null,
                    ),
                    const SizedBox(width: 10),
                  ],
                  if (canWrite && !narrow)
                    Padding(
                      padding: const .symmetric(horizontal: 8),
                      child: TextButton.icon(
                        key: const ValueKey('focus-enter'),
                        onPressed: _toggleFocusWriting,
                        style: TextButton.styleFrom(
                          backgroundColor: colorScheme.primary.withValues(alpha: 0.085),
                          foregroundColor: colorScheme.primary,
                          padding: const .symmetric(horizontal: 14),
                          shape: const RoundedRectangleBorder(
                            borderRadius: .all(.circular(12)),
                          ),
                        ),
                        icon: const Icon(Icons.gesture_rounded, size: 19),
                        label: Text(width >= 840 ? '专注书写' : '专注'),
                      ),
                    ),
                  IconButton(
                    key: const ValueKey('editor-toolbar-toggle'),
                    icon: Icon(
                      _toolbarCollapsed
                          ? Icons.edit_outlined
                          : Icons.keyboard_arrow_up_rounded,
                      color: !_toolbarCollapsed ? colorScheme.primary : null,
                    ),
                    tooltip: _toolbarCollapsed ? '展开笔具工具栏' : '收起笔具工具栏（专注阅读）',
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      setState(() => _toolbarCollapsed = !_toolbarCollapsed);
                    },
                  ),
                  if (!narrow)
                    IconButton(
                      icon: Icon(
                        Icons.note_alt_outlined,
                        color: _scratchpadOpen ? colorScheme.primary : null,
                      ),
                      tooltip: _scratchpadOpen ? '隐藏草稿纸' : '打开草稿纸（分屏/浮窗）',
                      onPressed: _toggleScratchpad,
                    ),
                  if (narrow)
                    IconButton(
                      tooltip: t.editor.pages,
                      onPressed: _showPages,
                      icon: const Icon(Icons.grid_view_outlined),
                    )
                  else
                    TextButton.icon(
                      onPressed: _showPages,
                      style: TextButton.styleFrom(foregroundColor: colorScheme.onSurface),
                      icon: const Icon(Icons.grid_view_outlined, size: 18),
                      label: Text(
                        pageLabel,
                        style: const TextStyle(fontSize: 13, fontWeight: .w500),
                      ),
                    ),
                  PopupMenuButton<String>(
                    key: const ValueKey('editor-more'),
                    tooltip: '笔记工具',
                    icon: const Icon(Icons.more_horiz_rounded),
                    position: .under,
                    color: colorScheme.surface,
                    shape: const RoundedRectangleBorder(borderRadius: .all(.circular(16))),
                    elevation: 4,
                    shadowColor: const Color(0x330E1E20),
                    onSelected: (action) {
                      switch (action) {
                        case 'focus':
                          _toggleFocusWriting();
                        case 'paper':
                          _writingPaper();
                        case 'workshop':
                          _workshop();
                        case 'switch':
                          _openQuickNoteSwitcher();
                        case 'tabs':
                          setState(() => _showTabs = !_showTabs);
                        case 'scratch':
                          _toggleScratchpad();
                        case 'compare':
                          if (comparing) {
                            _setReference(null);
                          } else {
                            _pinReference();
                          }
                        case 'study':
                          _openNoteMistakesSheet();
                        case 'bookmark':
                          _toggleCurrentBookmark();
                        case 'fullscreen':
                          DynamicMaterialApp.setFullscreen(true, updateSystem: true);
                        case 'export':
                          _chooseExport();
                        case 'settings':
                          showModalBottomSheet(
                            context: context,
                            builder: (context) => bottomSheet(context),
                            isScrollControlled: true,
                            showDragHandle: true,
                            backgroundColor: colorScheme.surface,
                            constraints: const BoxConstraints(maxWidth: 500),
                          );
                      }
                    },
                    itemBuilder: (_) {
                      PopupMenuItem<String> action(
                        String value,
                        IconData icon,
                        String label, {
                        String? id,
                        bool enabled = true,
                      }) => PopupMenuItem<String>(
                        key: id == null ? null : ValueKey(id),
                        value: value,
                        enabled: enabled,
                        child: Row(
                          children: [
                            Icon(icon, size: 20),
                            const SizedBox(width: 14),
                            Flexible(child: Text(label, style: const TextStyle(fontSize: 14))),
                          ],
                        ),
                      );
                      return [
                        if (canWrite && narrow)
                          action('focus', Icons.gesture_rounded, '专注书写'),
                        if (widget.customTitle == null)
                          action('bookmark', stows.noteBookmarks.value.contains(_bookmarkKey)
                              ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                              _bookmarkLabel, id: 'editor-page-bookmark',
                              enabled: coreInfo.filePath.isNotEmpty),
                        if (narrow)
                          action('scratch', Icons.note_alt_outlined,
                              _scratchpadOpen ? '隐藏草稿纸' : '打开草稿纸'),
                        if (canCompare)
                          action('compare', Icons.view_column_outlined,
                              comparing ? '收起对照' : '定格对照',
                              id: 'editor-compare',
                              enabled: !_capturing && coreInfo.filePath.isNotEmpty),
                        action('paper', Icons.grid_on_outlined, '书写画布'),
                        if (!coreInfo.readOnly)
                          action('workshop', Icons.architecture_rounded, '学习与纸张工具'),
                        if (widget.customTitle == null) ...[
                          action('study', Icons.auto_stories_outlined, '错题、生词与 AI 整理',
                              id: 'editor-note-mistakes-btn'),
                          const PopupMenuDivider(),
                          action('switch', Icons.swap_horiz_rounded, '切换笔记'),
                          if (canShowTabs)
                            action('tabs', Icons.tab_outlined,
                                _showTabs ? '隐藏标签栏' : '显示标签栏'),
                        ],
                        action('fullscreen', Icons.fullscreen_rounded, '全屏'),
                        action('settings', Icons.tune_rounded, '页面设置与导入'),
                        action('export', Icons.ios_share_rounded, '导出笔记'),
                      ];
                    },
                  ),
                  const SizedBox(width: 6),
                ],
              ),
        body: SafeArea(
          // With the app bar gone, both panes need the system bar insets.
          top: _focusWriting,
          bottom: _focusWriting,
          left: _focusWriting,
          right: _focusWriting,
          child: ReferenceWorkspace(
            reference: comparing ? _reference : null,
            onChange: _setReference,
            onReplace: _capturing ? null : _pinReference,
            editor: Stack(fit: StackFit.expand, children:[
              _wrapBodyWithScratchpad(body),
              if (_desk.gap) Positioned(bottom:20,left:0,right:0,child:Center(
                child:FilledButton.tonalIcon(onPressed:()=>setState(()=>_desk.gap=false),
                  icon:const Icon(Icons.close),
                  label:const Text('从行间向下划开，点此取消')))),
            ]),
          ),
        ),
        floatingActionButton: _focusWriting ? null :
            (DynamicMaterialApp.isFullscreen &&
                !stows.editorToolbarShowInFullscreen.value)
            ? FloatingActionButton(
                shape: platform.isCupertino ? const CircleBorder() : null,
                onPressed: () {
                  DynamicMaterialApp.setFullscreen(false, updateSystem: true);
                },
                child: const Icon(Icons.fullscreen_exit),
              )
            : null,
      ),
    );
  }

  void snackBarNeedsToSaveBeforeExiting() {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(t.editor.needsToSaveBeforeExiting)));
  }

  Widget bottomSheet(BuildContext context) {
    final Brightness brightness = Theme.brightnessOf(context);
    final invert = stows.editorAutoInvert.value && brightness == .dark;
    final int currentPageIndex = this.currentPageIndex;

    return EditorBottomSheet(
      invert: invert,
      coreInfo: coreInfo,
      currentPageIndex: currentPageIndex,
      setBackgroundPattern: (pattern) => setState(() {
        if (coreInfo.readOnly) return;
        final previous = coreInfo.backgroundPattern;
        coreInfo.backgroundPattern = pattern;
        stows.lastBackgroundPattern.value = pattern;
        history.recordChange(
          HistoricBackgroundPatternChange(
            pageIndex: currentPageIndex,
            change: Change(previous: previous, current: pattern),
          ),
        );
        autosaveAfterDelay();
      }),
      setLineHeight: (lineHeight) => setState(() {
        if (coreInfo.readOnly) return;
        coreInfo.lineHeight = lineHeight;
        history.metadataChanged();
        stows.lastLineHeight.value = lineHeight;
        autosaveAfterDelay();
      }),
      setLineThickness: (lineThickness) => setState(() {
        if (coreInfo.readOnly) return;
        coreInfo.lineThickness = lineThickness;
        history.metadataChanged();
        stows.lastLineThickness.value = lineThickness;
        autosaveAfterDelay();
      }),
      removeBackgroundImage: () => setState(() {
        if (coreInfo.readOnly) return;

        final page = coreInfo.pages[currentPageIndex];
        if (page.backgroundImage == null) return;
        page.images.add(page.backgroundImage!);
        page.backgroundImage = null;
        history.metadataChanged();
        autosaveAfterDelay();
      }),
      redrawImage: () => setState(() {}),
      clearPage: () {
        clearPage(currentPageIndex);
      },
      clearAllPages: clearAllPages,
      redrawAndSave: () => setState(() {
        if (coreInfo.readOnly) return;
        history.metadataChanged();
        autosaveAfterDelay();
      }),
      pickPhotos: _pickPhotos,
      importPdf: importPdf,
      canRasterPdf: Editor.canRasterPdf,
      getIsWatchingServer: () => _watchServerTimer?.isActive ?? false,
      setIsWatchingServer: (bool watch) {
        if (watch) {
          _watchServerTimer ??= Timer.periodic(
            const Duration(seconds: 5),
            (_) => _refreshCurrentNote(),
          );
          if (coreInfo.readOnlyReason != .watchingServer) {
            assert(coreInfo.readOnlyReason == null);
            coreInfo.readOnlyReason = .watchingServer;
            if (mounted) setState(() {});
          }
        } else {
          _watchServerTimer?.cancel();
          _watchServerTimer = null;
          if (coreInfo.readOnlyReason == .watchingServer) {
            coreInfo.readOnlyReason = null;
            if (mounted) setState(() {});
          }
        }
      },
    );
  }

  Widget pageBuilder(BuildContext context, int pageIndex) {
    final page = coreInfo.pages[pageIndex];
    final currentStroke = Pen.currentStroke?.pageIndex == pageIndex
        ? Pen.currentStroke
        : null;
    return Canvas(
      path: coreInfo.filePath,
      seamless: _seamless,
      page: page,
      pageIndex: pageIndex,
      textEditing: currentTool == Tool.textEditing,
      coreInfo: coreInfo,
      currentStroke: currentStroke,
      currentStrokeDetectedShape: currentStroke == null
          ? null
          : (currentTool is ShapePen
                ? ShapePen.detectedShape
                : Pen.holdDetectedShape),
      currentSelection: () {
        if (currentTool is! Select) return null;
        final selectResult = (currentTool as Select).selectResult;
        if (selectResult.pageIndex != pageIndex) return null;
        return selectResult;
      }(),
      setAsBackground: (EditorImage image) {
        if (page.backgroundImage != null) {
          // restore previous background image as normal image
          page.images.add(page.backgroundImage!);
        }
        page.images.remove(image);
        page.backgroundImage = image;

        CanvasImage.activeListener
            .notifyListenersPlease(); // un-select active image

        autosaveAfterDelay();
        setState(() {});
      },
      currentTool: currentTool,
      currentScale: _transformationController.value.approxScale,
    );
  }

  String get _bookmarkKey => '${coreInfo.filePath}|$currentPageIndex';
  String get _bookmarkLabel => stows.noteBookmarks.value.contains(_bookmarkKey)
      ? '取消第 ${currentPageIndex + 1} 页书签'
      : '收藏第 ${currentPageIndex + 1} 页';

  void _toggleCurrentBookmark() {
    if (coreInfo.filePath.isEmpty || coreInfo.pages.isEmpty) return;
    final key = _bookmarkKey;
    final bookmarks = stows.noteBookmarks.value.toSet();
    if (!bookmarks.remove(key)) bookmarks.add(key);
    stows.noteBookmarks.value = bookmarks.toList();
    HapticFeedback.selectionClick();
  }

  Widget pageManager(
    BuildContext context, {
    VoidCallback? onNavigateDone,
  }) {
    return EditorPageManager(
      coreInfo: coreInfo,
      currentPageIndex: currentPageIndex,
      onNavigateDone: onNavigateDone,
      redrawAndSave: () => setState(() {
        if (coreInfo.readOnly) return;
        autosaveAfterDelay();
      }),
      seamless: _seamless,
      canvasWidth: _canvasGestureDetectorKey.currentState?.containerBounds.maxWidth,
      onMovePage: movePage,
      insertPageAfter: insertPageAfter,
      duplicatePage: (int pageIndex) => setState(() {
        if (coreInfo.readOnly) return;
        final page = coreInfo.pages[pageIndex];
        final newPage = page.copyWith(
          strokes: page.strokes
              .map((stroke) => stroke.copy()..pageIndex += 1)
              .toList(),
          images: page.images
              .map((image) => image.copy()..pageIndex += 1)
              .toList(),
          quill: QuillStruct(
            controller: flutter_quill.QuillController(
              document: flutter_quill.Document.fromDelta(
                page.quill.controller.document.toDelta(),
              ),
              selection: const TextSelection.collapsed(offset: 0),
            ),
            focusNode: FocusNode(debugLabel: 'Quill Focus Node'),
          ),
          backgroundImage: page.backgroundImage?.copy()?..pageIndex += 1,
        );
        newPage.studio = PageStudio.decode(page.studio.encode())
          ..anchor = null
          ..links.clear()
          ..recordings.clear();
        for (final stroke in newPage.strokes) {
          stroke.audioId = null;
        }
        _beforePageChange();
        coreInfo.pages.insert(pageIndex + 1, newPage);
        _afterPageChange();
        listenToQuillChanges(newPage.quill);
        history.recordChange(
          HistoricPageInsert(pageIndex: pageIndex + 1, page: newPage),
        );
        autosaveAfterDelay();
      }),
      clearPage: clearPage,
      deletePage: (int pageIndex) => setState(() {
        if (coreInfo.readOnly) return;
        _beforePageChange();
        final page = coreInfo.pages.removeAt(pageIndex);
        _afterPageChange();
        createPage(pageIndex - 1);
        history.recordChange(
          HistoricPageDelete(pageIndex: pageIndex, page: page),
        );
        autosaveAfterDelay();
      }),
      transformationController: _transformationController,
    );
  }

  void insertPageAfter(int pageIndex) => setState(() {
    if (coreInfo.readOnly) return;
    final page = EditorPage();
    _beforePageChange();
    coreInfo.pages.insert(pageIndex + 1, page);
    _afterPageChange();
    listenToQuillChanges(page.quill);
    history.recordChange(
      HistoricPageInsert(pageIndex: pageIndex + 1, page: page),
    );
    autosaveAfterDelay();
  });

  void clearPage(int pageIndex) {
    if (coreInfo.readOnly) return;
    final page = coreInfo.pages[pageIndex];
    setState(() {
      final removedStrokes = page.strokes.toList();
      final removedImages = page.images.toList();
      page.strokes.clear();
      page.images.clear();
      removeExcessPages();
      history.recordChange(
        HistoricDelete(strokes: removedStrokes, images: removedImages),
      );
      autosaveAfterDelay();
    });
  }

  void clearAllPages() {
    if (coreInfo.readOnly) return;
    setState(() {
      final removedStrokes = <Stroke>[];
      final removedImages = <EditorImage>[];
      for (final page in coreInfo.pages) {
        removedStrokes.addAll(page.strokes);
        removedImages.addAll(page.images);
        page.strokes.clear();
        page.images.clear();
      }
      removeExcessPages();
      history.recordChange(
        HistoricDelete(strokes: removedStrokes, images: removedImages),
      );
    });
    autosaveAfterDelay();
  }

  Future<void> showVersionTooNewDialog() async {
    final disableReadOnly =
        await showDialog(
          context: context,
          builder: (context) => AdaptiveAlertDialog(
            title: Text(t.editor.versionTooNew.title),
            content: Text(t.editor.versionTooNew.subtitle),
            actions: [
              CupertinoDialogAction(
                child: Text(t.common.cancel),
                onPressed: () => Navigator.pop(context, false),
              ),
              CupertinoDialogAction(
                child: Text(t.editor.versionTooNew.allowEditing),
                onPressed: () => Navigator.pop(context, true),
              ),
            ],
          ),
        ) ??
        false;

    if (!mounted) return;
    if (!disableReadOnly) return;

    if (coreInfo.readOnlyReason == .versionTooNew) {
      coreInfo.readOnlyReason = null;
      if (mounted) setState(() {});
    }
  }

  late int _lastCurrentPageIndex = coreInfo.initialPageIndex ?? 0;

  /// Page at the reading edge of the viewport.
  int get currentPageIndex {
    if (!mounted) return _lastCurrentPageIndex;
    if (coreInfo.pages.isEmpty) return 0;

    final bounds = _canvasGestureDetectorKey.currentState?.containerBounds;
    final width = bounds != null && bounds.hasBoundedWidth
        ? bounds.maxWidth
        : MediaQuery.sizeOf(context).width;
    final transform = _transformationController.value;
    // Sample just inside the visible page, allowing for the two leading gaps.
    final offset = -transform.getTranslation().y / transform.approxScale;
    return _lastCurrentPageIndex = getPageIndexFromScrollPosition(
      scrollY: offset + CanvasGestureDetector.gap(_seamless),
      seamless: _seamless,
      screenWidth: width,
      pages: coreInfo.pages,
    );
  }

  @visibleForTesting
  static int getPageIndexFromScrollPosition({
    bool seamless = false,
    required double scrollY,
    required double screenWidth,
    required List<EditorPage> pages,
  }) => CanvasGestureDetector.getPageIndex(
    seamless: seamless,
    scrollY: scrollY,
    screenWidth: screenWidth,
    pages: pages,
  );

  @override
  void dispose() {
    _positionTimer?.cancel();
    _wheelEnd(true);
    _nativePen(false);
    _penCursor(false);
    _syncSystemBars(leaving: true);
    _stopLift();
    _lift.dispose();
    _sound.dispose();
    _penPosition.dispose();
    _lifecycle.dispose();
    _transformationController.removeListener(_onViewportChanged);
    unawaited(_cleanUpAsync());

    DynamicMaterialApp.removeFullscreenListener(_setState);
    if (identical(Pen.onHoldShapeChanged, _onHoldShapeChanged)) {
      Pen.onHoldShapeChanged = null;
    }
    Pen.cancelHoldToShape();

    _delayedSaveTimer?.cancel();
    _watchServerTimer?.cancel();
    _lastSeenPointerCountTimer?.cancel();

    _removeKeybindings();

    // manually save pen properties since the listeners don't fire if a property is changed
    stows.lastFountainPenOptions.notifyListeners();
    stows.lastBallpointPenOptions.notifyListeners();
    stows.lastHighlighterOptions.notifyListeners();
    stows.lastPencilOptions.notifyListeners();
    stows.lastShapePenOptions.notifyListeners();

    super.dispose();
  }

  Future<void> _cleanUpAsync() async {
    try {
      if (_renameTimer?.isActive ?? false) {
        _renameTimer!.cancel();
        await _inFlightSave;
        await _renameFileNow();
      }
      await saveToFile();
    } finally {
      filenameTextEditingController.dispose();
      if (!identical(coreInfo, EditorCoreInfo.placeholder)) coreInfo.dispose();
    }
  }
}

/// Single-row document tabs bar allowing 1-tap switching across 2–5 active
/// lecture PDFs and exercise notebooks without opening a modal picker.
class _EditorDocumentTabsBar extends StatelessWidget {
  const new({
    required this.currentPath,
    required this.onSelectTab,
    required this.onOpenSwitcher,
    required this.onCloseTab,
  });

  final String currentPath;
  final ValueChanged<String> onSelectTab;
  final VoidCallback onOpenSwitcher;
  final ValueChanged<String> onCloseTab;

  @override
  Widget build(BuildContext context) {
    final cs = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;
    final normCurrent = StudentFolderStyle.normalizeFolderPath(currentPath);

    return ValueListenableBuilder<List<String>>(
      valueListenable: stows.openDocumentTabs,
      builder: (context, rawTabs, _) {
        final tabs = <String>[
          for (final t in rawTabs)
            if (StudentFolderStyle.normalizeFolderPath(t).isNotEmpty)
              StudentFolderStyle.normalizeFolderPath(t),
        ];
        if (normCurrent.isNotEmpty && !tabs.contains(normCurrent)) {
          tabs.add(normCurrent);
        }

        return DecoratedBox(
          decoration: BoxDecoration(
            color: isDark ? SaberTheme.darkRail : SaberTheme.lightRail,
            border: Border(
              top: BorderSide(
                color: cs.outlineVariant.withValues(alpha: 0.55),
                width: 0.6,
              ),
              bottom: BorderSide(
                color: cs.outlineVariant.withValues(alpha: 0.55),
                width: 0.6,
              ),
            ),
          ),
          child: SizedBox(
            height: 42,
            child: Row(
              children: [
                Expanded(
                  child: ListView.separated(
                    key: const ValueKey('editor-document-tabs'),
                    scrollDirection: .horizontal,
                    padding: const .symmetric(horizontal: 10, vertical: 4),
                    itemCount: tabs.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, i) {
                      final tabPath = tabs[i];
                      final active = tabPath == normCurrent;
                      final slash = tabPath.lastIndexOf('/');
                      final label = slash >= 0
                          ? tabPath.substring(slash + 1)
                          : tabPath;
                      return Material(
                        color: active
                            ? cs.surface
                            : cs.surface.withValues(alpha: isDark ? 0.35 : 0.5),
                        borderRadius: const .all(.circular(8)),
                        child: InkWell(
                          onTap: active ? null : () => onSelectTab(tabPath),
                          borderRadius: const .all(.circular(8)),
                          child: Padding(
                            padding: const .only(left: 9, right: 5),
                            child: Row(
                              mainAxisSize: .min,
                              children: [
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 148,
                                  ),
                                  child: Text(
                                    label,
                                    maxLines: 1,
                                    overflow: .ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: active ? .w600 : .w500,
                                      color: active
                                          ? cs.onSurface
                                          : cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                if (!active) ...[
                                  const SizedBox(width: 3),
                                  InkWell(
                                    borderRadius: const .all(.circular(6)),
                                    onTap: () => onCloseTab(tabPath),
                                    child: Padding(
                                      padding: const .all(6),
                                      child: Icon(
                                        Icons.close_rounded,
                                        size: 15,
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ] else
                                  const SizedBox(width: 4),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                IconButton(
                  tooltip: '快速切换最近笔记',
                  visualDensity: .compact,
                  padding: const .symmetric(horizontal: 8),
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 30,
                  ),
                  icon: Icon(
                    Icons.swap_horiz_outlined,
                    size: 17,
                    color: cs.onSurfaceVariant,
                  ),
                  onPressed: onOpenSwitcher,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Unified Editor study side-drawer consolidating Related Mistakes, English
/// Vocabulary Quick Drawer, and 1-tap Page Clipping into one clean panel.
class _EditorStudySideDrawer extends StatefulWidget {
  const new({
    required this.notePath,
    required this.noteName,
    required this.currentPageIndex,
    required this.onClipCurrentPage,
    this.initialVocabTab = false,
  });

  final String notePath;
  final String noteName;
  final int currentPageIndex;
  final VoidCallback onClipCurrentPage;
  final bool initialVocabTab;

  @override
  State<_EditorStudySideDrawer> createState() => _EditorStudySideDrawerState();
}

class _EditorStudySideDrawerState extends State<_EditorStudySideDrawer> {
  late var _showVocab = widget.initialVocabTab;

  @override
  Widget build(BuildContext context) {
    final cs = ColorScheme.of(context);
    return Column(
      children: [
        Padding(
          padding: const .fromLTRB(14, 10, 14, 6),
          child: Row(
            children: [
              SegmentedButton<bool>(
                key: const ValueKey('editor-study-drawer-tabs'),
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: .compact,
                  tapTargetSize: .shrinkWrap,
                ),
                segments: const [
                  ButtonSegment(
                    value: false,
                    icon: Icon(Icons.auto_stories_outlined, size: 15),
                    label: Text('关联错题', style: TextStyle(fontSize: 12.5)),
                  ),
                  ButtonSegment(
                    value: true,
                    icon: Icon(Icons.translate_rounded, size: 15),
                    label: Text('生词速记', style: TextStyle(fontSize: 12.5)),
                  ),
                ],
                selected: {_showVocab},
                onSelectionChanged: (s) {
                  if (s.isEmpty) return;
                  setState(() => _showVocab = s.first);
                },
              ),
              const Spacer(),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: .compact,
                  padding: const .symmetric(horizontal: 8, vertical: 4),
                ),
                onPressed: () {
                  Navigator.of(context).maybePop();
                  widget.onClipCurrentPage();
                },
                icon: const Icon(Icons.auto_awesome_outlined, size: 15),
                label: const Text('整理本页', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: cs.outlineVariant),
        Expanded(
          child: _showVocab
              ? VocabQuickDrawer(
                  notePath: widget.notePath,
                  currentPageIndex: widget.currentPageIndex,
                )
              : EditorNoteMistakesSheet(
                  notePath: widget.notePath,
                  noteName: widget.noteName,
                  onClipCurrentPage: widget.onClipCurrentPage,
                ),
        ),
      ],
    );
  }
}
