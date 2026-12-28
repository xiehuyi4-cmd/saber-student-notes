import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/components/canvas/canvas_gesture_detector.dart';
import 'package:saber/components/canvas/canvas_preview.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/theming/adaptive_icon.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/i18n/strings.g.dart';

class _OutlineEntry {
  const new({
    required this.title,
    required this.depth,
    required this.pdfPageIndex,
  });

  final String title;
  final int depth;
  final int? pdfPageIndex;
}

class EditorPageManager extends StatefulWidget {
  const new({
    super.key,
    required this.coreInfo,
    required this.currentPageIndex,
    required this.redrawAndSave,
    required this.insertPageAfter,
    required this.duplicatePage,
    required this.clearPage,
    required this.deletePage,
    required this.transformationController,
    this.onNavigateDone,
    this.onMovePage,
    this.canvasWidth,
    this.seamless = false,
  });

  final EditorCoreInfo coreInfo;
  final int? currentPageIndex;
  final VoidCallback redrawAndSave;

  final void Function(int) insertPageAfter;
  final void Function(int) duplicatePage;
  final void Function(int) clearPage;
  final void Function(int) deletePage;

  final TransformationController transformationController;
  final VoidCallback? onNavigateDone;
  final void Function(int, int)? onMovePage;
  final double? canvasWidth;
  final bool seamless;

  @override
  State<EditorPageManager> createState() => _EditorPageManagerState();
}

class _EditorPageManagerState extends State<EditorPageManager> {
  final jumpController = TextEditingController();
  late double sliderPage =
      ((widget.currentPageIndex ?? 0) + 1).toDouble().clamp(
        1,
        widget.coreInfo.pages.isEmpty ? 1 : widget.coreInfo.pages.length.toDouble(),
      );

  late final Future<List<_OutlineEntry>> outlineFuture = _loadPdfOutline();

  @override
  void dispose() {
    jumpController.dispose();
    super.dispose();
  }

  void scrollToPage(int pageIndex, {bool closeAfter = false}) {
    if (widget.coreInfo.pages.isEmpty) return;
    final clamped = pageIndex.clamp(0, widget.coreInfo.pages.length - 1);
    if (sliderPage != clamped + 1) {
      setState(() => sliderPage = (clamped + 1).toDouble());
    }
    CanvasGestureDetector.scrollToPage(
      pageIndex: clamped,
      pages: widget.coreInfo.pages,
      seamless: widget.seamless,
      screenWidth: widget.canvasWidth ?? MediaQuery.sizeOf(context).width,
      transformationController: widget.transformationController,
    );
    if (closeAfter) {
      widget.onNavigateDone?.call();
    }
  }

  void _jumpFromInput() {
    final parsed = int.tryParse(jumpController.text.trim());
    if (parsed == null) return;
    scrollToPage(
      parsed.clamp(1, widget.coreInfo.readablePageCount) - 1,
      closeAfter: true,
    );
  }

  String _bookmarkKey(int pageIndex) => '${widget.coreInfo.filePath}|$pageIndex';

  bool _isBookmarked(List<String> bookmarks, int pageIndex) =>
      bookmarks.contains(_bookmarkKey(pageIndex));

  void _toggleBookmark(int pageIndex) {
    final key = _bookmarkKey(pageIndex);
    final updated = List<String>.from(stows.noteBookmarks.value);
    if (updated.contains(key)) {
      updated.remove(key);
    } else {
      updated.add(key);
    }
    stows.noteBookmarks.value = updated;
  }

  List<int> _bookmarkedPagesForCurrentNote(List<String> bookmarks) {
    final prefix = '${widget.coreInfo.filePath}|';
    final pages = <int>[];
    for (final entry in bookmarks) {
      if (!entry.startsWith(prefix)) continue;
      final idx = int.tryParse(entry.substring(prefix.length));
      if (idx != null && idx >= 0 && idx < widget.coreInfo.pages.length) {
        pages.add(idx);
      }
    }
    pages.sort();
    return pages;
  }

  Future<List<_OutlineEntry>> _loadPdfOutline() async {
    PdfEditorImage? firstPdf;
    for (final page in widget.coreInfo.pages) {
      final bg = page.backgroundImage;
      if (bg is PdfEditorImage) {
        firstPdf = bg;
        break;
      }
    }
    if (firstPdf == null) return const [];
    try {
      final doc = await widget.coreInfo.assetCache.pdfDocumentCache.load(
        firstPdf.pdfFile?.path ?? 'inline_pdf_${firstPdf.id}.pdf',
        pdfBytes: firstPdf.pdfBytes,
      );
      final nodes = await doc.loadOutline();
      final flattened = <_OutlineEntry>[];
      void visit(List<PdfOutlineNode> items, int depth) {
        for (final node in items) {
          final pageNum = node.dest?.pageNumber;
          flattened.add(
            _OutlineEntry(
              title: node.title.trim().isEmpty ? '未命名章节' : node.title.trim(),
              depth: depth,
              pdfPageIndex: pageNum != null && pageNum >= 1 ? pageNum - 1 : null,
            ),
          );
          if (node.children.isNotEmpty) {
            visit(node.children, depth + 1);
          }
        }
      }
      visit(nodes, 0);
      return flattened;
    } catch (_) {
      return const [];
    }
  }

  int _resolveEditorPageForPdfPage(int pdfPageIndex) {
    for (var i = 0; i < widget.coreInfo.pages.length; i++) {
      final bg = widget.coreInfo.pages[i].backgroundImage;
      if (bg is PdfEditorImage && bg.pdfPage == pdfPageIndex) {
        return i;
      }
    }
    return pdfPageIndex.clamp(0, widget.coreInfo.pages.length - 1);
  }

  Widget _buildPagesTab(bool cupertino) {
    final colorScheme = ColorScheme.of(context);
    return ValueListenableBuilder(
      valueListenable: stows.noteBookmarks,
      builder: (context, bookmarks, _) {
        return ReorderableListView.builder(
          buildDefaultDragHandles: false,
          itemCount: widget.coreInfo.pages.length,
          itemBuilder: (context, pageIndex) {
            final isEmptyLastPage =
                pageIndex == widget.coreInfo.pages.length - 1 &&
                widget.coreInfo.pages[pageIndex].isEmpty;
            final isCurrent = sliderPage.round() == pageIndex + 1;
            final spare = pageIndex >= widget.coreInfo.readablePageCount;
            final bookmarked = _isBookmarked(bookmarks, pageIndex);
            return InkWell(
              key: ValueKey(pageIndex),
              onTap: () => scrollToPage(pageIndex, closeAfter: true),
              child: Container(
                margin: const .symmetric(vertical: 4),
                padding: const .all(8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isCurrent
                        ? colorScheme.primary
                        : colorScheme.outlineVariant.withValues(alpha: 0.4),
                    width: isCurrent ? 1.8 : 1,
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: .spaceAround,
                      children: [
                        Column(
                          children: [
                            Text(
                              spare ? '续写页' : '${pageIndex + 1} / ${widget.coreInfo.readablePageCount}',
                              style: TextStyle(
                                fontWeight: isCurrent ? .bold : .normal,
                              ),
                            ),
                            IconButton(
                              tooltip: bookmarked ? '取消书签' : '加入书签',
                              icon: Icon(
                                bookmarked
                                    ? Icons.bookmark
                                    : Icons.bookmark_border,
                                size: 18,
                                color: bookmarked
                                    ? colorScheme.primary
                                    : colorScheme.onSurfaceVariant,
                              ),
                              onPressed: () => _toggleBookmark(pageIndex),
                            ),
                          ],
                        ),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: cupertino ? 100 : 150,
                            maxHeight: 220,
                          ),
                          child: FittedBox(
                            child: CanvasPreview(
                              pageIndex: pageIndex,
                              height: null,
                              coreInfo: widget.coreInfo,
                            ),
                          ),
                        ),
                        if (!widget.coreInfo.readOnly)
                          MouseRegion(
                            cursor: SystemMouseCursors.resizeUpDown,
                            child: ReorderableDragStartListener(
                              index: pageIndex,
                              child: const Padding(
                                padding: .all(8),
                                child: Icon(Icons.drag_handle),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (!widget.coreInfo.readOnly)
                      Wrap(
                        alignment: .center,
                        children: [
                          IconButton(
                            tooltip: t.editor.menu.insertPage,
                            icon: const AdaptiveIcon(
                              icon: Icons.insert_page_break,
                              cupertinoIcon: CupertinoIcons.add,
                            ),
                            onPressed: () => setState(() {
                              widget.insertPageAfter(pageIndex);
                              scrollToPage(pageIndex + 1);
                            }),
                          ),
                          IconButton(
                            tooltip: t.editor.menu.duplicatePage,
                            icon: const AdaptiveIcon(
                              icon: Icons.content_copy,
                              cupertinoIcon: CupertinoIcons.doc_on_clipboard,
                            ),
                            onPressed: () => setState(() {
                              widget.duplicatePage(pageIndex);
                              scrollToPage(pageIndex + 1);
                            }),
                          ),
                          IconButton(
                            tooltip: t.editor.menu.clearPage(
                              page: pageIndex + 1,
                              totalPages: widget.coreInfo.pages.length,
                            ),
                            icon: const Icon(Icons.cleaning_services),
                            onPressed: isEmptyLastPage
                                ? null
                                : () => setState(() {
                                    widget.clearPage(pageIndex);
                                    scrollToPage(pageIndex);
                                  }),
                          ),
                          IconButton(
                            tooltip: t.editor.menu.deletePage,
                            icon: const AdaptiveIcon(
                              icon: Icons.delete,
                              cupertinoIcon: CupertinoIcons.delete,
                            ),
                            onPressed: isEmptyLastPage
                                ? null
                                : () => setState(() {
                                    widget.deletePage(pageIndex);
                                    scrollToPage(pageIndex);
                                  }),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            );
          },
          onReorderItem: (oldIndex, newIndex) {
            if (oldIndex == newIndex || widget.coreInfo.readOnly) return;
            if (widget.onMovePage != null) {
              setState(() => widget.onMovePage!(oldIndex, newIndex));
              return;
            }
            widget.coreInfo.pages.insert(
              newIndex,
              widget.coreInfo.pages.removeAt(oldIndex),
            );
            for (int i = 0; i < widget.coreInfo.pages.length; i++) {
              widget.coreInfo.pages[i].updatePageIndex(i);
            }
            widget.redrawAndSave();
          },
        );
      },
    );
  }

  Widget _buildOutlineTab() {
    return FutureBuilder<List<_OutlineEntry>>(
      future: outlineFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == .waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final entries = snapshot.data ?? const [];
        if (entries.isEmpty) {
          return const Center(
            child: Padding(
              padding: .all(16),
              child: Text(
                '当前笔记不含 PDF 目录大纲。\n可使用上方页码直达或右侧「书签」快速定位。',
                textAlign: .center,
              ),
            ),
          );
        }
        return ListView.separated(
          itemCount: entries.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final entry = entries[index];
            final targetPage = entry.pdfPageIndex != null
                ? _resolveEditorPageForPdfPage(entry.pdfPageIndex!)
                : null;
            return ListTile(
              dense: true,
              contentPadding: EdgeInsets.only(
                left: 8.0 + (entry.depth.clamp(0, 4) * 14.0),
                right: 8,
              ),
              title: Text(
                entry.title,
                maxLines: 2,
                overflow: .ellipsis,
                style: TextStyle(
                  fontWeight: entry.depth == 0 ? .w600 : .normal,
                  fontSize: entry.depth == 0 ? 14 : 13,
                ),
              ),
              trailing: targetPage != null
                  ? Text(
                      'P.${targetPage + 1}',
                      style: TextStyle(
                        fontSize: 12,
                        color: ColorScheme.of(context).primary,
                      ),
                    )
                  : null,
              onTap: targetPage == null
                  ? null
                  : () => scrollToPage(targetPage, closeAfter: true),
            );
          },
        );
      },
    );
  }

  Widget _buildBookmarksTab() {
    final currentPage = sliderPage.round() - 1;
    return ValueListenableBuilder(
      valueListenable: stows.noteBookmarks,
      builder: (context, bookmarks, _) {
        final bookmarkedPages = _bookmarkedPagesForCurrentNote(bookmarks);
        final currentBookmarked = _isBookmarked(bookmarks, currentPage);
        return Column(
          children: [
            Padding(
              padding: const .symmetric(vertical: 6),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: () => _toggleBookmark(currentPage),
                  icon: Icon(
                    currentBookmarked
                        ? Icons.bookmark_remove
                        : Icons.bookmark_add_outlined,
                    size: 18,
                  ),
                  label: Text(
                    currentBookmarked
                        ? '取消第 ${currentPage + 1} 页书签'
                        : '将当前第 ${currentPage + 1} 页加入书签',
                  ),
                ),
              ),
            ),
            if (bookmarkedPages.isEmpty)
              const Expanded(
                child: Center(
                  child: Text('暂无书签，点击上方按钮或页卡书签图标即可收藏重点页。'),
                ),
              )
            else
              Expanded(
                child: ListView.separated(
                  itemCount: bookmarkedPages.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final pageIdx = bookmarkedPages[i];
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.bookmark, size: 18),
                      title: Text('第 ${pageIdx + 1} 页'),
                      subtitle: Text(
                        pageIdx >= widget.coreInfo.readablePageCount
                            ? '续写页'
                            : '共 ${widget.coreInfo.readablePageCount} 页',
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: IconButton(
                        tooltip: '移除书签',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () => _toggleBookmark(pageIdx),
                      ),
                      onTap: () => scrollToPage(pageIdx, closeAfter: true),
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final platform = Theme.of(context).platform;
    final cupertino = platform.isCupertino;
    final pageCount = widget.coreInfo.readablePageCount;

    return DefaultTabController(
      length: 3,
      child: SizedBox(
        width: cupertino ? null : 380,
        height: cupertino ? 600 : 520,
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: jumpController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onSubmitted: (_) => _jumpFromInput(),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '输入页码 (1-$pageCount)',
                      prefixIcon: const Icon(Icons.shortcut, size: 18),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _jumpFromInput,
                  child: const Text('直达'),
                ),
              ],
            ),
            if (pageCount > 1)
              Row(
                children: [
                  Text(
                    sliderPage.round() > pageCount ? '续写页' : 'P.${sliderPage.round()}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  Expanded(
                    child: Slider(
                      min: 1,
                      max: pageCount.toDouble(),
                      divisions: pageCount - 1,
                      value: sliderPage.clamp(1, pageCount.toDouble()),
                      onChanged: (v) => setState(() => sliderPage = v),
                      onChangeEnd: (v) => scrollToPage(v.round() - 1),
                    ),
                  ),
                  Text('$pageCount', style: const TextStyle(fontSize: 12)),
                ],
              ),
            const TabBar(
              tabs: [
                Tab(text: '页面'),
                Tab(text: 'PDF目录'),
                Tab(text: '书签'),
              ],
            ),
            const SizedBox(height: 6),
            Expanded(
              child: TabBarView(
                children: [
                  _buildPagesTab(cupertino),
                  _buildOutlineTab(),
                  _buildBookmarksTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
