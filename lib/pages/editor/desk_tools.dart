part of 'editor.dart';

extension _DeskTools on EditorState {
  bool _holdInk(Offset at) {
    if (!mounted ||
        coreInfo.readOnly ||
        currentTool is! Pen ||
        _desk.gap ||
        dragPageIndex == null ||
        Pen.currentStroke == null)
      return false;
    final page = coreInfo.pages[dragPageIndex!];
    final point = page.renderBox?.globalToLocal(at);
    if (point == null) return false;
    final ink = stows.pressInk.value
        ? page.editableInk.reversed
              .where(
                (s) =>
                    s.lowQualityPath.getBounds().inflate(5).contains(point) &&
                    (s.lowQualityPath.contains(point) ||
                        s.pointVectors.any(
                          (p) => (point - Offset(p.x, p.y)).distance < 7,
                        )),
              )
              .firstOrNull
        : null;
    if (ink == null && !stows.quickWheel.value) return false;
    Pen.cancelHoldToShape();
    Pen.currentStroke = null;
    history.canRedo = _redoWasPossibleBeforeTouch;
    page.liveInk.value++;
    if (ink != null) {
      final select = Select.currentSelect;
      select.selectResult = SelectResult(
        pageIndex: dragPageIndex!,
        pageIndexStart: dragPageIndex!,
        path: Path()..addRect(ink.lowQualityPath.getBounds().inflate(10)),
        strokes: [ink],
        images: [],
      );
      select.doneSelecting = true;
      currentTool = select;
      _notice('已选中笔迹，拖动可移动。点书写笔继续写。');
    } else {
      _showWheel(at);
    }
    _refreshStudio();
    return true;
  }

  static const _wheelItems = [
    (Icons.edit_outlined, '书写'),
    (Icons.border_color_rounded, '荧光'),
    (Icons.auto_fix_normal_rounded, '橡皮'),
    (Icons.gesture_rounded, '套索'),
    (Icons.undo_rounded, '撤销'),
    (Icons.content_cut_rounded, '摘录'),
    (Icons.color_lens_outlined, '换色'),
    (Icons.unfold_more_rounded, '留白'),
  ];

  void _showWheel(Offset global) {
    final overlay = Overlay.of(context);
    final box = overlay.context.findRenderObject()! as RenderBox;
    final center = box.globalToLocal(global);
    final size = box.size;
    const radius = 101.0;
    final vertical = center.dy > size.height / 2 ? -1 : 1;
    final horizontal = center.dx < 136
        ? 1
        : center.dx > size.width - 136
        ? -1
        : 0;
    final shift = horizontal == 0 ? 0.0 : horizontal * vertical * math.pi / 4;
    _desk.wheelCenter = global;
    _desk.wheelActive = -1;
    _desk.wheelPoints.clear();
    for (var i = 0; i < _wheelItems.length; i++) {
      final normal = horizontal == 0;
      final angle =
          vertical * math.pi / 2 - shift + (i - 3.5) * (normal ? .54 : .33);
      final r = normal ? radius : (i.isEven ? 84.0 : 144.0);
      final offset = Offset(math.cos(angle), math.sin(angle)) * r;
      _desk.wheelPoints.add(
        Offset(
          (center.dx + offset.dx).clamp(29.0, math.max(29.0, size.width - 29)) -
              center.dx,
          (center.dy + offset.dy).clamp(
                31.0,
                math.max(31.0, size.height - 31),
              ) -
              center.dy,
        ),
      );
    }
    _desk.wheel = OverlayEntry(
      builder: (ctx) {
        final cs = ColorScheme.of(ctx);
        return IgnorePointer(
          child: Stack(
            children: [
              for (final (i, option) in _wheelItems.indexed)
                Positioned(
                  left: center.dx + _desk.wheelPoints[i].dx - 24,
                  top: center.dy + _desk.wheelPoints[i].dy - 25,
                  child: Material(
                    color: i == _desk.wheelActive ? cs.primary : cs.surface,
                    elevation: 4,
                    borderRadius: BorderRadius.circular(15),
                    child: SizedBox(
                      width: 48,
                      height: 50,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            option.$1,
                            size: 20,
                            color: i == _desk.wheelActive
                                ? cs.onPrimary
                                : cs.onSurface,
                          ),
                          Text(
                            option.$2,
                            style: TextStyle(
                              fontSize: 11,
                              color: i == _desk.wheelActive
                                  ? cs.onPrimary
                                  : cs.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: center.dx - 10,
                top: center.dy - 10,
                child: CircleAvatar(
                  radius: 10,
                  backgroundColor: cs.primaryContainer,
                  child: const Icon(Icons.close, size: 14),
                ),
              ),
            ],
          ),
        );
      },
    );
    overlay.insert(_desk.wheel!);
  }

  void _wheelMove(Offset pos) {
    if (_desk.wheel == null) return;
    final delta = pos - _desk.wheelCenter;
    var index = -1;
    var distance = 37.0;
    for (final (i, point) in _desk.wheelPoints.indexed) {
      final d = (delta - point).distance;
      if (d < distance) {
        distance = d;
        index = i;
      }
    }
    if (index != _desk.wheelActive) {
      _desk.wheelActive = index;
      _desk.wheel?.markNeedsBuild();
    }
  }

  void _wheelEnd(bool cancelled) {
    final wheel = _desk.wheel;
    if (wheel == null) return;
    wheel.remove();
    wheel.dispose();
    _desk.wheel = null;
    if (cancelled || !mounted) return;
    switch (_desk.wheelActive) {
      case 0:
        _chooseFocusTool(Pen.currentPen);
      case 1:
        _chooseFocusTool(Highlighter.currentHighlighter);
      case 2:
        _chooseFocusTool(Eraser());
      case 3:
        _chooseFocusTool(Select.currentSelect);
      case 4:
        undo();
      case 5:
        unawaited(openStudentReview());
      case 6:
        final pen = currentTool is Pen ? currentTool as Pen : Pen.currentPen;
        final palette = pen is Highlighter
            ? const [Color(0xfff4d547), Color(0xff52c897), Color(0xffc3a1f1)]
            : const [Colors.black, Color(0xff1967c9), Color(0xffc8473d)];
        final selected = palette.indexWhere(
          (c) => c == pen.color.withAlpha(255),
        );
        InkProfiles.setColor(pen, palette[(selected + 1) % palette.length]);
        _chooseFocusTool(pen);
      case 7:
        _armSpace();
    }
  }

  void _armSpace() {
    _desk.gap = true;
    _desk.gapPage = null;
    _desk.gapStart = null;
    if (currentTool is! Pen) _chooseFocusTool(Pen.currentPen);
    _refreshStudio();
  }

  void _finishSpace(EditorPage page) {
    _desk.gap = false;
    _refreshStudio();
    final start = _desk.gapStart;
    final end = _desk.gapEnd;
    if (start == null ||
        end == null ||
        _desk.gapPage != dragPageIndex ||
        lastSeenPointerCount > 1)
      return;
    final cut = start.dy;
    final ink = page.editableInk
        .where((s) => s.lowQualityPath.getBounds().top >= cut)
        .toList();
    final figures = page.images.where((s) => s.dstRect.top >= cut).toList();
    if (ink.isEmpty && figures.isEmpty) {
      _notice('下方没有可移动的笔迹或插图。PDF 原文与锁定图层会留在原处。');
      return;
    }
    var room = page.size.height - 6;
    for (final s in ink) {
      room = math.min(
        room,
        page.size.height - 6 - s.lowQualityPath.getBounds().bottom,
      );
    }
    for (final image in figures) {
      room = math.min(room, page.size.height - 6 - image.dstRect.bottom);
    }
    final distance = math.min(end.dy - cut, room);
    if (distance < 5) {
      _notice(room < 5 ? '页底没有足够空间，内容保持原位' : '请从两行之间向下划');
      return;
    }
    final offset = Offset(0, distance);
    for (final s in ink) {
      s.shift(offset);
    }
    for (final image in figures) {
      image.dstRect = image.dstRect.shift(offset);
    }
    Select.currentSelect.unselect();
    history.recordChange(
      HistoricMove(
        pageIndex: dragPageIndex!,
        prevPageIndex: dragPageIndex!,
        strokes: ink,
        images: figures,
        offset: Rect.fromLTRB(0, distance, 0, distance),
      ),
    );
    page.redrawStrokes();
    autosaveAfterDelay();
    _notice('已留出空白。仅移动本页可编辑手写和插图，可撤销。');
  }

  Future<void> _practice() async {
    if (!mounted || coreInfo.readOnly || coreInfo.pages.isEmpty) return;
    final index = currentPageIndex;
    final page = coreInfo.pages[index];
    final Uint8List question;
    try {
      question = await captureStudyPage(index, maxDimension: 1900);
    } on Object {
      _notice('无法读取原题，请等本页加载后再试');
      return;
    }
    if (!mounted || !coreInfo.pages.contains(page)) return;
    final original = page.studio.margin;
    var compare = false;
    var recording = false;
    final draft = page.studio.practice ?? ScratchpadData(pages: [[]]);
    await showDialog<void>(
      context: context,
      useSafeArea: false,
      builder: (ctx) => Dialog.fullscreen(
        child: SafeArea(
          child: StatefulBuilder(
            builder: (ctx, refresh) {
              final reference = compare && original != null
                  ? StudentScratchpadPanel(
                      key: const ValueKey('old-derivation'),
                      title: '上次推导 · 临时批注',
                      embedded: true,
                      draft: ScratchpadData.fromJson(original.toJson()),
                      onDraftChanged: (_) {},
                      dockMode: .side,
                      onDockModeChanged: (_) {},
                      onMinimize: () {},
                      onClose: () {},
                    )
                  : InteractiveViewer(
                      maxScale: 8,
                      child: Center(
                        child: Image.memory(question, fit: BoxFit.contain),
                      ),
                    );
              final answer = StudentScratchpadPanel(
                key: const ValueKey('practice-ink'),
                title: '本次重做',
                embedded: true,
                draft: draft,
                onDraftChanged: (value) {
                  page.studio.practice = value;
                  _changed(page);
                },
                dockMode: .side,
                penOnly: _focusWriting || _directPen,
                onDockModeChanged: (_) {},
                onMinimize: () {},
                onClose: () {},
              );
              return Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: '返回原页',
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded),
                      ),
                      Expanded(
                        child: Text(
                          '第 ${index + 1} 页 · 遮住重做',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(ctx).textTheme.titleMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: '记录错因并安排复习',
                        icon: const Icon(Icons.event_available_outlined),
                        onPressed: recording ? null : () async {
                          final result = await chooseReviewGrade(ctx);
                          if (result == null || !mounted || !ctx.mounted) return;
                          refresh(() => recording = true);
                          try {
                            await StudyReviewStore.recordPagePractice(
                              source: '${coreInfo.filePath} · 第 ${index + 1} 页',
                              image: question,
                              draft: page.studio.practice ?? draft,
                              grade: result.$1,
                              cause: result.$2,
                            );
                            if (!ctx.mounted) return;
                            Navigator.pop(ctx);
                            _notice('已收入错题本，下次复习 · ${result.$1.interval}');
                          } on Object {
                            if (!ctx.mounted) return;
                            refresh(() => recording = false);
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(content: Text('复习计划未保存，请检查可用空间后重试')),
                            );
                          }
                        },
                      ),
                      if (original != null)
                        FilledButton.tonalIcon(
                          onPressed: () => refresh(() => compare = !compare),
                          icon: const Icon(Icons.compare_rounded),
                          label: Text(compare ? '查看原题' : '对照原解'),
                        ),
                      const SizedBox(width: 8),
                    ],
                  ),
                  if (original == null)
                    const Text(
                      '本页还没有页边推导，当前练习会单独保存。',
                      style: TextStyle(fontSize: 12),
                    ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (ctx, b) => Flex(
                        direction: b.maxWidth < 690
                            ? Axis.vertical
                            : Axis.horizontal,
                        children: [
                          Expanded(child: reference),
                          const SizedBox(width: 8, height: 8),
                          Expanded(child: answer),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _archive(int count, bool manual) async {
    final last = _desk.lastArchive;
    if (_desk.archiving ||
        (!manual &&
            last != null &&
            DateTime.now().difference(last).inSeconds < 120))
      return;
    _desk.archiving = true;
    try {
      final saved = await FolioArchive.snapshot(
        coreInfo.filePath,
        count,
        coreInfo.initialPageIndex ?? 0,
        force: manual,
      );
      _desk.lastArchive = DateTime.now();
      if (manual) _notice(saved ? '已保留本机版本' : '最近一个版本与当前内容相同');
    } on Object catch (e, stack) {
      _desk.lastArchive = DateTime.now();
      log.warning('Version storage failed', e, stack);
      if (mounted) _notice('笔记已保存，本机版本未能写入。请检查剩余空间。');
    } finally {
      _desk.archiving = false;
    }
  }

  Future<void> _timeline() async {
    if (!mounted || coreInfo.readOnly && coreInfo.readOnlyReason != .corrupted) return;
    try {
      await saveToFile();
      if (!mounted || !history.isCurrentStateSaved) return;
      final path = coreInfo.filePath;
      final versions = await FolioArchive.list(await FolioArchive.folder(path));
      if (!mounted) return;
      final index = currentPageIndex;
      final choice = await showDialog<(int, FolioRevision?)>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('本机版本历史'),
          scrollable: true,
          content: SizedBox(
            width: 485,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '最多保留 12 份。本页恢复按页码把历史笔迹追加为新图层，整册恢复会另存副本。录音文件不在版本内。当前第 ${index + 1} 页。',
                ),
                const SizedBox(height: 12),
                if (versions.isEmpty) const Text('暂无版本，请先保存一次。'),
                for (final v in versions)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(v.time.toString().substring(0, 19)),
                    subtitle: Text('当时停在第 ${v.page + 1} 页'),
                    trailing: Wrap(
                      children: [
                        if (!coreInfo.readOnly) IconButton(
                          tooltip: '取回本页笔迹',
                          icon: const Icon(Icons.layers_outlined),
                          onPressed: () => Navigator.pop(ctx, (1, v)),
                        ),
                        IconButton(
                          tooltip: '还原为整册副本',
                          icon: const Icon(Icons.copy_rounded),
                          onPressed: () => Navigator.pop(ctx, (2, v)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('关闭'),
            ),
            if (!coreInfo.readOnly) FilledButton(
              onPressed: () =>
                  Navigator.of(ctx).pop<(int, FolioRevision?)>((0, null)),
              child: const Text('保留当前版本'),
            ),
          ],
        ),
      );
      if (!mounted || choice == null || coreInfo.filePath != path) return;
      if (choice.$1 == 0) {
        if (FileManager.existingNoteFile(path) == null) {
          _notice('写下内容后再保留版本');
          return;
        }
        final assets = _desk.assets ??= OrderedAssetCache.forDocument(
          FileManager.getFile(path + Editor.extension),
        );
        await _archive(assets.length, true);
        return;
      }
      final v = choice.$2!;
      if (choice.$1 == 2) {
        final copy = await v.restoreCopy(path);
        if (mounted) await _switchToDocumentTab(copy);
        return;
      }
      final stored = await v.readPage(index);
      if (!mounted || index >= coreInfo.pages.length) return;
      final page = coreInfo.pages[index];
      if (page.studio.layers.length >= 16) {
        _notice('已达到图层上限，可改用整册副本');
        return;
      }
      if (stored['w'] != page.size.width || stored['h'] != page.size.height) {
        _notice('历史页面尺寸不同，请使用整册副本');
        return;
      }
      final previous = PageStudio.decode(stored['studio']);
      if (previous.anchor != null && previous.anchor != page.studio.anchor) {
        _notice('页序已变化，请还原为整册副本后检查原页');
        return;
      }
      final strokes = EditorPage.parseStrokesJson(
        stored['s'] as List?,
        page: page,
        onlyFirstPage: false,
        fileVersion: EditorCoreInfo.sbnVersion,
      ).where((s) => previous.layer(s.layerIndex).visible).toList();
      if (strokes.isEmpty) {
        _notice('这个版本的本页没有可见笔迹');
        return;
      }
      final layer = page.studio.layers.length;
      for (final s in strokes) {
        s.pageIndex = index;
        s.layerIndex = layer;
        s.audioId = null;
      }
      // Keep the layer as a durable identity for redo and later strokes.
      page.studio.layers.add(
        InkLayer('取回 ${v.time.toString().substring(11, 16)}'),
      );
      page.strokes.addAll(strokes);
      page.sortStrokes();
      history.recordChange(HistoricAdd(strokes: strokes, images: []));
      _changed(page);
      _notice('已取回 ${strokes.length} 笔。可撤销或在图层中隐藏。');
    } on Object catch (e, stack) {
      log.warning('Could not open local history', e, stack);
      _notice('无法读取这个版本，原笔记已保留');
    }
  }
}
