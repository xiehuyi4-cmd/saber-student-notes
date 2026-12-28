part of 'editor.dart';

class _Lecture {
  static const channel = MethodChannel('org.saberstudent.notes/lecture');
  final watch = Stopwatch();
  String? recording;
  String? playing;
  var penTime = 0;
  Timer? timer;
  EditorPage? highlighted;
  var busy = false;
  var generation = 0;

  void clearHighlight() {
    final page = highlighted;
    highlighted = null;
    if (page == null) return;
    page.playbackStroke = null;
    if (page.isRendered) page.redrawStrokes();
  }

  void dispose() {
    generation++;
    timer?.cancel();
    watch.stop();
    clearHighlight();
    if (recording != null || playing != null) {
      unawaited(channel.invokeMethod<void>('stop').catchError((_) {}));
    }
  }
}

extension _StudioActions on EditorState {
  Future<void> _openExcerpt(Offset global) async {
    if (!mounted || _switching || _penPosition.value != null) return;
    final index = onWhichPageIsFocalPoint(global);
    if (index == null) return;
    final page = coreInfo.pages[index];
    final local = page.renderBox!.globalToLocal(global);
    final source = StudyReviewStore.sourcePage(page.studio.excerpt);
    if (source == null || source.path == coreInfo.filePath ||
        !page.images.any((image) => image.id == page.studio.excerptImage &&
            image.dstRect.contains(local))) return;
    if (FileManager.existingNoteFile(source.path) == null) {
      _notice('原笔记可能已移动，摘录仍保留在本页');
      return;
    }
    _switching = true;
    try {
      await _stopLecture();
      await saveToFile();
      if (!mounted || !history.isCurrentStateSaved) return;
      final region = page.studio.region;
      final suffix = region == null ? '' : '&region=${Uri.encodeQueryComponent(region)}';
      await GoRouter.of(context).push('${RoutePaths.editFilePath(source.path)}&page=${source.index}$suffix');
    } finally {
      _switching = false;
    }
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 2)));
  }

  void _changed(EditorPage page) {
    if (!mounted || coreInfo.readOnly) return;
    final index = coreInfo.pages.indexOf(page);
    if (index < 0) return;
    createPage(index);
    history.metadataChanged();
    page.redrawStrokes();
    autosaveAfterDelay();
    _refreshStudio();
  }

  void _saveMargin(EditorPage page, ScratchpadData draft) {
    page.studio.margin = draft;
    _changed(page);
  }

  void _cutInk(EditorPage page, Offset at) {
    final from = _lastCut ?? at;
    _lastCut = at;
    final n = ((at - from).distance / 6).ceil().clamp(1, 120);
    for (var i = 1; i <= n; i++) {
      final hit = Offset.lerp(from, at, i / n)!;
      for (var j = page.strokes.length - 1; j >= 0; j--) {
        final s = page.strokes[j];
        if (!page.visible(s) || page.studio.layer(s.layerIndex).locked ||
            MemoryTape.isTapeStroke(s)) continue;
        final pieces = Eraser.cut(s, hit, 9);
        if (pieces != null) page.strokes.replaceRange(j, j + 1, pieces);
      }
    }
    page.redrawStrokes();
  }

  void _revealRegion({int? pageIndex, String? region}) {
    if (!mounted) return;
    final index = pageIndex ?? widget.startPage!;
    final coords = (region ?? widget.startRegion!).split(',').map(double.tryParse).whereType<double>().toList();
    if (index < 0 || index >= coreInfo.pages.length || coords.length != 4 ||
        coords.any((v) => !v.isFinite || v < 0 || v > 1)) return;
    final rect = Rect.fromLTRB(coords[0], coords[1], coords[2], coords[3]);
    if (rect.isEmpty) return;
    final bounds = _canvasGestureDetectorKey.currentState?.containerBounds;
    if (bounds == null || !bounds.hasBoundedWidth) return;
    final w = bounds.maxWidth;
    final h = bounds.maxHeight;
    final page = coreInfo.pages[index];
    final pw = CanvasGestureDetector.fittedWidth(w, _seamless);
    final ph = pw * page.size.height / page.size.width;
    final scale = math.min(w / (pw * rect.width), h / (ph * rect.height)) * 0.86;
    final z = scale.clamp(1.0, 4.0);
    final top = CanvasGestureDetector.getTopOfPage(pageIndex: index, pages: coreInfo.pages, screenWidth: w, seamless: _seamless);
    final x = (w - pw) / 2 + rect.center.dx * pw;
    final y = top + 2 * CanvasGestureDetector.gap(_seamless) + rect.center.dy * ph;
    final dx = (w / 2 - x * z).clamp(w - w * z, 0.0);
    final dy = math.min(0.0, h / 2 - y * z);
    _transformationController.value = Matrix4.translationValues(dx, dy, 0)
      ..scaleByDouble(z, z, z, 1);
  }

  void _jump(int index) {
    final bounds = _canvasGestureDetectorKey.currentState?.containerBounds;
    if (index < 0 || index >= coreInfo.pages.length || bounds == null) return;
    CanvasGestureDetector.scrollToPage(pageIndex: index, pages: coreInfo.pages,
      screenWidth: bounds.maxWidth, seamless: _seamless, transformationController: _transformationController);
    _canvasGestureDetectorKey.currentState?.syncLockedZoom();
    _refreshStudio();
  }

  Future<void> _studioAction(String action) async {
    if (_penPosition.value != null || coreInfo.pages.isEmpty) return;
    final page = coreInfo.pages[currentPageIndex];
    switch (action) {
      case 'paper':
        await _writingPaper();
      case 'gesture':
        await _gestures();
      case 'workshop':
        await _workshop();
      case 'erase':
        _partial = !_partial;
        stows.segmentCut.value = _partial;
        _chooseFocusTool(Eraser());
        _notice(_partial ? '局部擦除 · 适用于手写笔迹' : '整笔擦除');
      case 'clip':
        await openStudentReview();
      case 'links':
        await _links(page);
      case 'layers':
        await _layers(page);
      case 'audio':
        await _audioMenu(page);
      case 'stop':
        await _stopLecture();
    }
  }

  Future<void> _layers(EditorPage page) async {
    final studio = page.studio;
    await showDialog<void>(context: context, builder: (ctx) => StatefulBuilder(
      builder: (context, refresh) {
        void update(VoidCallback change) {
          refresh(change);
          _changed(page);
        }
        return AlertDialog(
          title: const Text('手写图层'),
          scrollable: true,
          content: SizedBox(width: 380, child: Column(mainAxisSize: .min, children: [
            const Text('点名称切换书写层，长按改名。锁定可保护笔迹，隐藏的层不参与导出。'),
            const SizedBox(height: 10),
            for (var i = studio.layers.length - 1; i >= 0; i--)
              ListTile(
                contentPadding: .zero,
                selected: studio.active == i,
                leading: Icon(studio.active == i ? Icons.edit_rounded : Icons.layers_outlined),
                title: Text(studio.layers[i].name, maxLines: 1, overflow: .ellipsis),
                onTap: () => update(() => studio.active = i),
                onLongPress: () async {
                  var value = studio.layers[i].name;
                  final name = await showDialog<String>(context: ctx, builder: (inner) =>
                    AlertDialog(title: const Text('图层名称'),
                      content: TextFormField(initialValue: value, maxLength: 24,
                        onChanged: (v) => value = v, autofocus: true),
                      actions: [TextButton(onPressed: () => Navigator.pop(inner, value.trim()),
                        child: const Text('保存'))]));
                  if (ctx.mounted && name != null && name.isNotEmpty) {
                    update(() => studio.layers[i].name = name);
                  }
                },
                trailing: Row(mainAxisSize: .min, children: [
                  IconButton(
                    tooltip: studio.layers[i].locked ? '解锁' : '锁定',
                    icon: Icon(studio.layers[i].locked ? Icons.lock_outline : Icons.lock_open_outlined),
                    onPressed: () => update(() => studio.layers[i].locked = !studio.layers[i].locked),
                  ),
                  IconButton(
                    tooltip: studio.layers[i].visible ? '隐藏' : '显示',
                    icon: Icon(studio.layers[i].visible ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    onPressed: () => update(() => studio.layers[i].visible = !studio.layers[i].visible),
                  ),
                ]),
              ),
          ])),
          actions: [
            TextButton.icon(icon: const Icon(Icons.add), label: const Text('新建图层'),
              onPressed: studio.layers.length >= 16 ? null : () => update(() {
                studio.layers.add(InkLayer('图层 ${studio.layers.length + 1}'));
                studio.active = studio.layers.length - 1;
              })),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('完成')),
          ],
        );
      },
    ));
  }

  Future<void> _links(EditorPage page) async {
    final here = coreInfo.pages.indexOf(page);
    final pages = coreInfo.pages;
    final selected = await showDialog<int>(context: context, builder: (ctx) =>
      StatefulBuilder(builder: (context, refresh) {
        final count = coreInfo.readablePageCount;
        final other = [for (var i = 0; i < count; i++) if (i != here) i];
        bool linked(int i) => page.studio.links.contains(pages[i].studio.anchor);
        other.sort((a, b) => linked(a) == linked(b) ? a.compareTo(b) : linked(a) ? -1 : 1);
        return AlertDialog(
          title: Text('第 ${here + 1} 页 · 跨页关联'),
          content: SizedBox(width: 380, height: 300, child: other.isEmpty
              ? const Center(child: Text('再写一页后，就可以把题目和推导相互关联。'))
              : ListView.builder(itemCount: other.length, itemBuilder: (_, j) {
                  final i = other[j];
                  final target = pages[i].studio;
                  return ListTile(
                    leading: Icon(linked(i) ? Icons.link : Icons.description_outlined),
                    title: Text('第 ${i + 1} 页'),
                    subtitle: Text(linked(i) ? '已双向关联 · 点按跳转' : '点按跳转'),
                    onTap: () => Navigator.pop(ctx, i),
                    trailing: IconButton(
                      tooltip: linked(i) ? '解除关联' : '关联此页',
                      icon: Icon(linked(i) ? Icons.link_off : Icons.add_link),
                      onPressed: () {
                        refresh(() {
                          if (linked(i)) {
                            page.studio.links.remove(target.anchor);
                            target.links.remove(page.studio.anchor);
                          } else {
                            page.studio.links.add(target.ensureAnchor());
                            target.links.add(page.studio.ensureAnchor());
                          }
                        });
                        _changed(page);
                      },
                    ),
                  );
                })),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('完成'))],
        );
      }));
    if (mounted && selected != null) _jump(selected);
  }

  Future<void> _audioMenu(EditorPage page) async {
    if (!Platform.isAndroid) {
      _notice('课堂录音仅支持 Android');
      return;
    }
    if (_sound.recording != null || _sound.playing != null) return _stopLecture();
    final clips = <String, String>{
      for (final p in coreInfo.pages) ...p.studio.recordings,
    };
    final action = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('课堂录音'),
      scrollable: true,
      content: SizedBox(width: 390, child: Column(mainAxisSize: .min, children: [
        const Text('请先征得在场人的同意。录音仅保存在本机，退出专注或切到后台会停止。回放时，用笔点选当时的笔迹可跳转。'),
        for (final clip in clips.entries)
          ListTile(
            contentPadding: .zero,
            leading: const Icon(Icons.play_circle_outline),
            title: Text(clip.value),
            onTap: () => Navigator.pop(ctx, clip.key),
            trailing: IconButton(icon: const Icon(Icons.delete_outline), tooltip: '删除本机录音',
              onPressed: () => Navigator.pop(ctx, 'delete:${clip.key}')),
          ),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
        FilledButton.icon(onPressed: () => Navigator.pop(ctx, 'record'),
          icon: const Icon(Icons.mic_none), label: const Text('开始录音')),
      ],
    ));
    if (!mounted || action == null || _sound.busy) return;
    if (action.startsWith('delete:')) {
      final id = action.substring(7);
      final confirmed = await showDialog<bool>(context: context, builder: (ctx) =>
        AlertDialog(title: const Text('永久删除这段本机录音？'), content: const Text('笔记中的手写内容将保留。'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('删除')),
          ]));
      if (!mounted || confirmed != true) return;
      try {
        if (await _Lecture.channel.invokeMethod<bool>('delete', {'id': id}) != true) {
          _notice('无法删除录音');
          return;
        }
        if (!mounted) return;
        for (final p in coreInfo.pages) {
          p.studio.recordings.remove(id);
          for (final s in p.strokes) {
            if (s.audioId == id) s.audioId = null;
          }
        }
        _changed(page);
      } on PlatformException {
        _notice('无法删除录音');
      }
      return;
    }
    if (action != 'record') return _playClip(action, 0);
    _sound.busy = true;
    final token = ++_sound.generation;
    try {
      if (!(await Permission.microphone.request()).isGranted) {
        _notice('未授予麦克风权限，未开始录音');
        return;
      }
      if (!mounted || !_focusWriting || _sound.generation != token) return;
      final id = PageStudio.id();
      await _Lecture.channel.invokeMethod<bool>('record', {'id': id});
      if (!mounted || !_focusWriting || _sound.generation != token) {
        await _Lecture.channel.invokeMethod<bool>('stop');
        return;
      }
      _sound.recording = id;
      _sound.watch..reset()..start();
      final date = DateTime.now().toString().substring(0, 16);
      page.studio.recordings[id] = '$date · 第 ${currentPageIndex + 1} 页';
      _changed(page);
    } on Object {
      _notice('无法启动麦克风，请检查录音权限和设备');
    } finally {
      _sound.busy = false;
    }
  }

  Future<void> _stopLecture() async {
    _sound.generation++;
    final id = _sound.recording;
    if (id == null && _sound.playing == null) return;
    _sound.timer?.cancel();
    _sound.watch.stop();
    _sound.clearHighlight();
    _sound.recording = null;
    _sound.playing = null;
    _refreshStudio();
    try {
      final ok = await _Lecture.channel.invokeMethod<bool>('stop');
      if (id != null && mounted) {
        if (ok == false) {
          for (final page in coreInfo.pages) {
            page.studio.recordings.remove(id);
          }
          history.metadataChanged();
          autosaveAfterDelay();
        }
        _notice(ok == true ? '录音已保存在本机' : '录音过短，未能保存');
      }
    } on Object {
      _notice('录音设备不可用');
    }
  }

  Future<void> _playClip(String id, int offset) async {
    if (_sound.busy || _sound.recording != null) return;
    _sound.busy = true;
    final token = ++_sound.generation;
    _sound.timer?.cancel();
    _sound.clearHighlight();
    try {
      await _Lecture.channel.invokeMethod<int>('play', {'id': id, 'offset': offset});
      if (!mounted || !_focusWriting || token != _sound.generation) {
        await _Lecture.channel.invokeMethod<bool>('stop');
        return;
      }
      _sound.playing = id;
      _refreshStudio();
      final timeline = [for (final p in coreInfo.pages)
        for (final s in p.strokes) if (s.audioId == id && p.visible(s)) (p, s)]
          ..sort((a, b) => a.$2.audioMs.compareTo(b.$2.audioMs));
      var idx = 0;
      var polling = false;
      _sound.timer = Timer.periodic(const Duration(milliseconds: 120), (timer) async {
        if (polling || !mounted || token != _sound.generation) return;
        polling = true;
        try {
          final ms = await _Lecture.channel.invokeMethod<int>('position') ?? -1;
          if (!mounted || token != _sound.generation) return;
          if (ms < 0) {
            await _stopLecture();
            return;
          }
          final start = idx;
          while (idx < timeline.length && timeline[idx].$2.audioMs <= ms) {
            idx++;
          }
          if (idx == start) return;
          final (p, stroke) = timeline[idx - 1];
          _sound.clearHighlight();
          if (!coreInfo.pages.contains(p)) return;
          if (currentPageIndex != stroke.pageIndex) _jump(stroke.pageIndex);
          p.playbackStroke = stroke;
          _sound.highlighted = p;
          p.redrawStrokes();
        } on Object {
          if (token == _sound.generation) await _stopLecture();
        } finally {
          polling = false;
        }
      });
    } on Object {
      _sound.playing = null;
      _refreshStudio();
      _notice('这台设备上没有可播放的录音');
    } finally {
      _sound.busy = false;
    }
  }

  void _seekInk(EditorPage page, Offset global) {
    final local = page.renderBox!.globalToLocal(global);
    for (final stroke in page.strokes.reversed) {
      if (stroke.audioId == null || !page.visible(stroke)) continue;
      final path = stroke.lowQualityPath;
      if (!path.getBounds().inflate(10).contains(local)) continue;
      if (path.contains(local) || stroke.pointVectors.any((p) =>
          (local - Offset(p.x, p.y)).distance < 12)) {
        unawaited(_playClip(stroke.audioId!, stroke.audioMs));
        return;
      }
    }
  }
}
