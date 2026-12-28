part of 'editor.dart';

class _Desk {
  OrderedAssetCache? assets;
  DateTime? sideTime;
  DateTime? lastArchive;
  var archiving = false;
  var restoring = false;
  OverlayEntry? wheel;
  Offset wheelCenter = Offset.zero;
  var wheelActive = -1;
  final wheelPoints = <Offset>[];
  var gap = false;
  Offset? gapStart;
  Offset? gapEnd;
  int? gapPage;

  Map<String, dynamic> sessions() {
    try {
      return jsonDecode(stows.deskSessions.value) as Map<String, dynamic>;
    } on Object {
      return {};
    }
  }
}

extension _DeskActions on EditorState {
  void _penCursor(bool hide) {
    if (Platform.isAndroid) {
      unawaited(tabletChannel.invokeMethod<void>('penCursor', hide).catchError((_) {}));
    }
  }

  void _nativePen(bool enabled) {
    if (Platform.isAndroid) {
      unawaited(
        tabletChannel.invokeMethod<void>('ink', enabled).catchError((_) {}),
      );
    }
  }

  void _checkpointOnPause() {
    _rememberPage();
    if (mounted &&
        stows.autosaveDelay.value >= 0 &&
        !coreInfo.readOnly &&
        Pen.currentStroke == null &&
        savingState.value != .saved) {
      unawaited(saveToFile());
    }
  }

  void _storeDesk(int page) {
    if (_desk.restoring ||
        coreInfo.readOnly ||
        coreInfo.pages.isEmpty ||
        page >= coreInfo.pages.length)
      return;
    final width =
        _canvasGestureDetectorKey.currentState?.containerBounds.maxWidth;
    if (width == null || !width.isFinite || width <= 0) return;
    final m = _transformationController.value;
    final z = m.approxScale;
    final t = m.getTranslation();
    final top = CanvasGestureDetector.getTopOfPage(
      pageIndex: page,
      pages: coreInfo.pages,
      screenWidth: width,
      seamless: _seamless,
    );
    final scale = CanvasGestureDetector.fittedWidth(width, _seamless);
    final sessions = _desk.sessions();
    final tool = currentTool is Pen ? currentTool as Pen : Pen.currentPen;
    final ref = _reference;
    sessions.remove(coreInfo.filePath);
    sessions[coreInfo.filePath] = {
      'p': page,
      'x': t.x / width,
      'y': (-t.y / z - top) / scale,
      'zoom': z,
      'focus': _focusWriting,
      'edge': _seamless,
      'pad': _scratchpadOpen,
      'min': _scratchpadMinimized,
      'dock': _scratchpadDockOverride?.name,
      'split': _scratchpadSplitRatio,
      'pen': InkProfiles.active(tool),
      'bar': stows.inkDock.value,
      if (ref != null && ref.name == coreInfo.fileName) ...{
        'pin': ref.page - 1,
        'right': ref.right,
        'ratio': ref.fraction,
      },
    };
    while (sessions.length > 60) {
      sessions.remove(sessions.keys.first);
    }
    stows.deskSessions.value = jsonEncode(sessions);
  }

  void _resumeDesk() {
    final data = _desk.sessions()[coreInfo.filePath];
    if (data is! Map || data['p'] != coreInfo.initialPageIndex) return;
    final index = coreInfo.initialPageIndex;
    if (index == null || index >= coreInfo.pages.length) return;
    final id = data['pen'];
    if (id is String &&
        (InkProfiles.tools.any((t) => t.id == id) ||
            InkProfiles.presets.any((t) => t.id == id))) {
      currentTool = InkProfiles.activate(id);
    }
    if (data['bar'] is String) stows.inkDock.value = data['bar'];
    _focusWriting = data['focus'] == true;
    _syncSystemBars();
    _seamless = data['edge'] == true;
    _scratchpadOpen = widget.reference == null && data['pad'] == true;
    _scratchpadMinimized = data['min'] == true;
    _scratchpadDockOverride = ScratchpadDockMode.values
        .where((d) => d.name == data['dock'])
        .firstOrNull;
    _scratchpadSplitRatio = ((data['split'] as num?)?.toDouble() ?? 0.42).clamp(
      .24,
      .62,
    );
    _desk.restoring = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _desk.restoring = false;
      if (!mounted || index >= coreInfo.pages.length) return;
      final width =
          _canvasGestureDetectorKey.currentState?.containerBounds.maxWidth;
      if (width == null || width <= 0 || !width.isFinite) return;
      final top = CanvasGestureDetector.getTopOfPage(
        pageIndex: index,
        pages: coreInfo.pages,
        screenWidth: width,
        seamless: _seamless,
      );
      final scale = CanvasGestureDetector.fittedWidth(width, _seamless);
      final x = (data['x'] as num?)?.toDouble() ?? 0;
      final y = (data['y'] as num?)?.toDouble() ?? 0;
      final z = ((data['zoom'] as num?)?.toDouble() ?? 1.0).clamp(
        CanvasGestureDetector.kMinScale,
        CanvasGestureDetector.kMaxScale,
      );
      _transformationController.value = Matrix4.translationValues(
        x * width,
        -(top + y * scale) * z,
        0,
      )..scaleByDouble(z, z, z, 1);
      _canvasGestureDetectorKey.currentState?.syncLockedZoom();
      // Layout established the viewport after the first toolbar build. The
      // stored page can already match even when the label was built at page 1.
      if (_renderedPage != currentPageIndex) {
        _refreshStudio();
      }
      final pin = data['pin'];
      if (_reference == null &&
          !_scratchpadOpen &&
          pin is int &&
          pin >= 0 &&
          pin < coreInfo.readablePageCount) {
        final request = ++_captureId;
        try {
          final bytes = await captureStudyPage(pin, maxDimension: 2048);
          if (mounted && request == _captureId && !_scratchpadOpen) {
            _setReference(
              PageReference(
                bytes: bytes,
                name: coreInfo.fileName,
                page: pin + 1,
                right: data['right'] == true,
                fraction: (data['ratio'] as num?)?.toDouble() ?? .4,
              ),
            );
          }
        } on Object {
          _notice('对照页未能恢复，可以重新定格');
        }
      }
    });
  }

  Future<void> _workshop() async {
    if (!mounted ||
        coreInfo.readOnly ||
        coreInfo.pages.isEmpty ||
        _penPosition.value != null)
      return;
    const options = [
      ('practice', Icons.auto_stories_outlined, '遮住重做'),
      ('engineering', Icons.architecture_rounded, '工程工具箱'),
      ('space', Icons.unfold_more_rounded, '插入空白'),
      ('find', Icons.search_rounded, '查找手写'),
      ('history', Icons.history_rounded, '版本历史'),
      ('paper', Icons.palette_outlined, '纸张与配色'),
      ('gesture', Icons.gesture_rounded, '手写与手势'),
      ('clip', Icons.content_cut_rounded, '摘录与核对'),
      ('exit', Icons.bookmark_added_outlined, '保存并返回'),
    ];
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 660),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 0, 12),
                child: Text(
                  '学习与纸张工具',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
              ),
              LayoutBuilder(
                builder: (context, b) {
                  final cols = b.maxWidth >= 520
                      ? 3
                      : b.maxWidth >= 312
                      ? 2
                      : 1;
                  return Wrap(
                    runSpacing: 4,
                    children: [
                      for (final item in options)
                        SizedBox(
                          width: b.maxWidth / cols,
                          child: ListTile(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                            ),
                            horizontalTitleGap: 8,
                            minLeadingWidth: 22,
                            leading: Icon(
                              item.$2,
                              size: 21,
                              color: ColorScheme.of(context).primary,
                            ),
                            title: Text(item.$3, style: const TextStyle(fontSize: 14)),
                            onTap: () => Navigator.pop(ctx, item.$1),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'practice':
        await _practice();
      case 'engineering':
        final png = await showEngineeringTools(context);
        if (png != null && mounted) await _insertScratchpadPng(png);
      case 'space':
        _armSpace();
      case 'history':
        await _timeline();
      case 'find':
        await _findWriting();
      case 'paper':
        await _paper();
      case 'gesture':
        await _gestures();
      case 'clip':
        await openStudentReview();
      case 'exit':
        await saveAndExit();
    }
  }

  Future<void> _paper() async {
    const shades = [
      ('自然白', 0xFFFFFEFA),
      ('米白', 0xFFFFF4DD),
      ('浅绿', 0xFFECF4E8),
      ('冷灰', 0xFFF1F4F5),
      ('深色', 0xFF232C30),
    ];
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          scrollable: true,
          title: const Text('纸张与配色'),
          content: SizedBox(
            width: 415,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('本册纸色　·　不会覆盖 PDF 原页'),
                Wrap(
                  spacing: 4,
                  children: [
                    for (final shade in shades)
                      TextButton.icon(
                        icon: CircleAvatar(
                          radius: 12,
                          backgroundColor: Color(shade.$2),
                        ),
                        label: Text(shade.$1),
                        onPressed: () {
                          final old = coreInfo.backgroundColor;
                          final next = Color(shade.$2);
                          void setPaper(Color? c) {
                            coreInfo.backgroundColor = c;
                            _refreshStudio();
                          }

                          history.recordChange(
                            HistoricEdit(
                              () => setPaper(old),
                              () => setPaper(next),
                            ),
                          );
                          setPaper(next);
                          autosaveAfterDelay();
                          Navigator.pop(ctx);
                          if (shade.$2 == 0xFF232C30)
                            _notice('深色纸可搭配浅色笔。原笔迹颜色保留。');
                        },
                      ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('深色模式自动反色'),
                  subtitle: const Text('手动选深色纸时可关闭'),
                  value: stows.editorAutoInvert.value,
                  onChanged: (v) {
                    refresh(() => stows.editorAutoInvert.value = v);
                    _refreshStudio();
                  },
                ),
                const Text('界面强调色'),
                Wrap(
                  children: [
                    for (final color in const [
                      0xFF14675C,
                      0xFF2563EB,
                      0xFF1A1A1A,
                      0xFF814846,
                    ])
                      IconButton(
                        tooltip: '选择强调色',
                        icon: Icon(Icons.circle, color: Color(color)),
                        onPressed: () {
                          stows.accentColor.value = Color(color);
                          Navigator.pop(ctx);
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('完成'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _gestures() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          Widget toggle(
            String label,
            bool value,
            ValueChanged<bool> set, {
            String? hint,
          }) => SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(label),
            subtitle: hint == null ? null : Text(hint),
            value: value,
            onChanged: (v) {
              refresh(() => set(v));
              _refreshStudio();
            },
          );
          return AlertDialog(
            scrollable: true,
            title: const Text('手写与手势'),
            content: SizedBox(
              width: 445,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  toggle(
                    '普通编辑也仅用笔书写',
                    stows.alwaysPen.value,
                    (v) => stows.alwaysPen.value = v,
                    hint: '笔尖写字，单指滚动，双指缩放。专注模式始终用笔书写。',
                  ),
                  toggle(
                    '单指滑动纸张',
                    !stows.lastSingleFingerPanLock.value,
                    (v) {
                      stows.lastSingleFingerPanLock.value = !v;
                      _canvasGestureDetectorKey.currentState?.singleFingerPanLock = !v;
                    },
                    hint: '关闭后用双指移动，适合手掌经常拖动画布时使用。',
                  ),
                  toggle(
                    '手掌防误触',
                    stows.palmGuard.value,
                    (v) => stows.palmGuard.value = v,
                    hint: '在设备提供接触面积时过滤大面积触点。落笔时始终暂停移动。',
                  ),
                  toggle(
                    '自动上移纸张',
                    stows.liftPaper.value,
                    (v) => stows.liftPaper.value = v,
                    hint: '写到屏幕底部，停笔片刻后留出下一行。再次触屏立即停止。',
                  ),
                  if (Platform.isAndroid) toggle(
                    '专注时隐藏系统栏',
                    stows.immersiveInk.value,
                    (v) {
                      stows.immersiveInk.value = v;
                      _syncSystemBars();
                    },
                  ),
                  toggle(
                    '安卓低延迟输入',
                    stows.nativeInk.value,
                    (v) {
                      stows.nativeInk.value = v;
                      _nativePen(v);
                    },
                    hint: '落笔时请求高刷新率，实际效果取决于设备和省电模式',
                  ),
                  toggle(
                    '斜握补偿',
                    stows.tiltInk.value,
                    (v) => stows.tiltInk.value = v,
                    hint: '笔倾斜时略微增加中段笔压。需要设备上报倾角。',
                  ),
                  toggle(
                    '笔尖悬停预览（小点）',
                    stows.hoverTip.value,
                    (v) => stows.hoverTip.value = v,
                  ),
                  toggle(
                    '双击笔侧键切换橡皮',
                    stows.sideDouble.value,
                    (v) => stows.sideDouble.value = v,
                    hint: '仅对上报侧键事件的笔生效，开启后代替按住擦除',
                  ),
                  toggle(
                    '长按空白呼出快捷笔盘',
                    stows.quickWheel.value,
                    (v) => stows.quickWheel.value = v,
                    hint: '在专注或仅用笔模式下用笔尖停留半秒',
                  ),
                  toggle(
                    '长按笔迹快速选择',
                    stows.pressInk.value,
                    (v) => stows.pressInk.value = v,
                  ),
                  toggle(
                    '用笔画圈选中内容',
                    stows.loopSelect.value,
                    (v) => stows.loopSelect.value = v,
                    hint: '大圈合拢并立即抬笔可套索选择。画圈后停顿则保留图形。',
                  ),
                  toggle(
                    '选中内容可拖到相邻页',
                    stows.moveAcross.value,
                    (v) => stows.moveAcross.value = v,
                  ),
                  toggle(
                    '双指轻点撤销',
                    stows.reviewGestures.value,
                    (v) => stows.reviewGestures.value = v,
                  ),
                  toggle(
                    '三指轻点重做',
                    stows.redoGesture.value,
                    (v) => stows.redoGesture.value = v,
                  ),
                  toggle(
                    '涂划擦除',
                    stows.scribbleToErase.value,
                    (v) => stows.scribbleToErase.value = v,
                  ),
                  toggle(
                    '画完停顿修正图形',
                    stows.holdToShape.value,
                    (v) => stows.holdToShape.value = v,
                  ),
                  toggle(
                    '笔迹预测',
                    stows.focusPrediction.value,
                    (v) => stows.focusPrediction.value = v,
                  ),
                  toggle(
                    '定期保留本机版本',
                    stows.keepVersions.value,
                    (v) => stows.keepVersions.value = v,
                    hint: '保存时至少间隔两分钟，单册保留最近 12 个版本，另占本机空间',
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('完成'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _findWriting() async {
    final count = coreInfo.readablePageCount;
    if (count < 1) return;
    final match = await showDialog<InkMatch>(
      context: context,
      builder: (ctx) => InkSearch(
        path: coreInfo.filePath,
        page: currentPageIndex.clamp(0, count - 1),
        count: count,
        capture: (i) => captureStudyPage(i, maxDimension: 1800),
      ),
    );
    if (match == null || !mounted) return;
    if (match.note == coreInfo.filePath) {
      _revealRegion(pageIndex: match.page, region: match.coords);
    } else if (FileManager.existingNoteFile(match.note) != null) {
      _rememberPage();
      await _stopLecture();
      await saveToFile();
      if (!mounted || !history.isCurrentStateSaved) return;
      await GoRouter.of(context).push(
        '${RoutePaths.editFilePath(match.note)}&page=${match.page}&region=${Uri.encodeQueryComponent(match.coords)}',
      );
    }
  }
}
