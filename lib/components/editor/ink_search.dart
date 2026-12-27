import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/file_manager/file_manager.dart';

const tabletChannel = MethodChannel('org.saberstudent.notes/tablet');

class InkMatch {
  new(this.note, this.page, this.line, this.region);
  final String note;
  final int page;
  final String line;
  final Rect region;
  late final normalized = normalize(line);
  static final _space = RegExp(r'\s+');

  static String normalize(String text) => text
      .toLowerCase()
      .replaceAll(_space, '')
      .replaceAll('−', '-')
      .replaceAll('×', '*')
      .replaceAll('²', '^2')
      .replaceAll('＝', '=');

  static InkMatch? parse(String note, int page, Object? row) {
    if (row is! List || row.length != 5 || row.first is! String) return null;
    final items = row
        .skip(1)
        .whereType<num>()
        .map((v) => v.toDouble())
        .toList();
    if (items.length != 4 || items.any((v) => !v.isFinite)) return null;
    final region = Rect.fromLTRB(
      items[0],
      items[1],
      items[2],
      items[3],
    ).intersect(const Rect.fromLTWH(0, 0, 1, 1));
    if (region.isEmpty) return null;
    return InkMatch(note, page, row.first as String, region);
  }

  String get coords =>
      [region.left, region.top, region.right, region.bottom].join(',');
  List<Object> get row => [
    line,
    region.left,
    region.top,
    region.right,
    region.bottom,
  ];
}

class InkSearch extends StatefulWidget {
  const new({
    super.key,
    required this.path,
    required this.count,
    required this.page,
    required this.capture,
  });
  final String path;
  final int count;
  final int page;
  final Future<Uint8List> Function(int page) capture;
  @override
  State<InkSearch> createState() => _InkSearchState();
}

class _InkSearchState extends State<InkSearch> {
  final _pages = <int, List<InkMatch>>{};
  final _others = <InkMatch>[];
  List<InkMatch> _results = const [];
  final _done = <int>{};
  var _text = '';
  var _progress = '';
  var _busy = false;
  var _stop = false;
  var _ready = false;
  var _everywhere = false;
  var _othersRead = false;
  late File _index;

  @override
  void initState() {
    super.initState();
    _load();
  }

  // Progress updates rebuild the dialog for each page. Search only on a new
  // query, scope change or completed batch, not on every progress tick.
  void _filter() {
    if (_text.isEmpty) {
      _results = const [];
      return;
    }
    _results = [
      for (final lines in _pages.values)
        for (final hit in lines)
          if (hit.normalized.contains(_text)) hit,
      if (_everywhere)
        for (final hit in _others)
          if (hit.normalized.contains(_text)) hit,
    ];
  }

  Future<void> _load({bool otherNotes = false}) async {
    try {
      final root = await getApplicationSupportDirectory();
      final dir = await Directory(
        p.join(root.path, 'ink-search'),
      ).create(recursive: true);
      _index = File(
        p.join(dir.path, '${sha256.convert(utf8.encode(widget.path))}.json'),
      );
      final files = otherNotes
          ? dir.list(followLinks: false)
          : Stream<FileSystemEntity>.value(_index);
      await for (final f in files) {
        if (!mounted) return;
        if (f is! File || !f.path.endsWith('.json')) continue;
        if (otherNotes && f.path == _index.path) continue;
        try {
          final data = jsonDecode(await f.readAsString()) as Map;
          final path = data['note'] as String;
          if (otherNotes != (path != widget.path)) continue;
          if (otherNotes && FileManager.existingNoteFile(path) == null)
            continue;
          if (path == widget.path)
            _done.addAll(
              (data['pages'] as List).whereType<int>().where(
                (n) => n >= 0 && n < widget.count,
              ),
            );
          for (final item in data['lines'] as List) {
            final hit = InkMatch.parse(path, item[0], item[1]);
            if (hit == null || hit.page < 0) continue;
            if (otherNotes) {
              _others.add(hit);
            } else if (hit.page < widget.count) {
              (_pages[hit.page] ??= []).add(hit);
            }
          }
        } on Object {
          // Indexes are replaceable. Keep other notes searchable.
        }
      }
      if (mounted)
        setState(() {
          if (otherNotes) _othersRead = true;
          _ready = true;
          _filter();
        });
    } on Object {
      if (mounted)
        setState(() {
          _progress = '索引目录无法读取，请检查存储空间';
          if (otherNotes) {
            _others.clear();
            _everywhere = false;
            _ready = true;
            _filter();
          }
        });
    }
  }

  Future<void> _persist() async {
    final pending = File('${_index.path}.tmp');
    await pending.writeAsString(
      jsonEncode({
        'note': widget.path,
        'pages': _done.toList(),
        'lines': [
          for (final lines in _pages.values)
            for (final h in lines) [h.page, h.row],
        ],
      }),
      flush: true,
    );
    await pending.rename(_index.path);
  }

  Future<void> _scan(bool all) async {
    if (!_ready || _busy) return;
    _stop = false;
    setState(() => _busy = true);
    var success = 0;
    var failed = 0;
    try {
      for (final i
          in all ? List.generate(widget.count, (n) => n) : [widget.page]) {
        if (!mounted || _stop) break;
        setState(() => _progress = '正在识别第 ${i + 1} 页 / 共 ${widget.count} 页');
        try {
          final image = await widget.capture(i);
          if (!mounted || _stop) break;
          final result = await tabletChannel
              .invokeListMethod<Object?>('read', image)
              .timeout(const Duration(seconds: 30));
          if (!mounted) return;
          final lines = <InkMatch>[];
          for (final row in result ?? const []) {
            final hit = InkMatch.parse(widget.path, i, row);
            if (hit != null) lines.add(hit);
          }
          _pages[i] = lines;
          _done.add(i);
          success++;
          if (success % 10 == 0) await _persist();
        } on Object {
          failed++;
          if (failed >= 3 && success == 0) break;
        }
      }
      await _persist();
      _progress =
          '${_stop ? "已停止" : "本次完成"} $success 页${failed > 0 ? "，$failed 页识别失败" : ""}';
    } on Object {
      _progress = '索引写入失败，请检查存储空间';
    } finally {
      if (mounted)
        setState(() {
          _busy = false;
          _filter();
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final hits = _results;
    return AlertDialog(
      title: const Text('查找手写与讲义'),
      scrollable: true,
      content: SizedBox(
        width: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('安卓本机识别，索引保存在本机。潦草手写和公式可能有误，修改或重排页面后请重新识别。'),
            const SizedBox(height: 12),
            TextField(
              onChanged: (t) => setState(() {
                _text = InkMatch.normalize(t);
                _filter();
              }),
              decoration: const InputDecoration(
                hintText: '搜索弯矩、Force、x²…',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_busy)
                  TextButton(
                    onPressed: () => _stop = true,
                    child: const Text('停止识别'),
                  )
                else ...[
                  TextButton(
                    onPressed: _ready && Platform.isAndroid
                        ? () => _scan(false)
                        : null,
                    child: const Text('识别本页'),
                  ),
                  TextButton(
                    onPressed: _ready && Platform.isAndroid
                        ? () => _scan(true)
                        : null,
                    child: Text('识别全本（${widget.count} 页）'),
                  ),
                ],
                FilterChip(
                  label: const Text('跨笔记'),
                  selected: _everywhere,
                  onSelected: !_ready || _busy
                      ? null
                      : (v) {
                          final load = v && !_othersRead;
                          setState(() {
                            _everywhere = v;
                            if (load) _ready = false;
                            _filter();
                          });
                          if (load) _load(otherNotes: true);
                        },
                ),
              ],
            ),
            if (_busy || (!_ready && _progress.isEmpty))
              const LinearProgressIndicator(),
            Text(_progress.isEmpty ? '本册已索引 ${_done.length} 页' : _progress),
            if (hits.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Text(
                  _text.isEmpty
                      ? '输入关键字查找已识别的文字。'
                      : _done.isEmpty && !_everywhere
                      ? '先识别本页，或搜索其他已索引的笔记。'
                      : '未找到相关文字。',
                ),
              ),
            if (hits.isNotEmpty)
              SizedBox(
                height: 245,
                width: 560,
                child: ListView.builder(
                  itemCount: hits.length,
                  itemBuilder: (context, i) {
                    final hit = hits[i];
                    return ListTile(
                      enabled: !_busy,
                      title: Text(
                        hit.line,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${p.basename(hit.note)}　·　第 ${hit.page + 1} 页',
                      ),
                      onTap: () => Navigator.pop(context, hit),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      actions: [
        if (_ready && !_busy && _done.isNotEmpty)
          TextButton(
            onPressed: () async {
              if (_index.existsSync()) await _index.delete();
              if (mounted)
                setState(() {
                  _pages.clear();
                  _done.clear();
                  _filter();
                  _progress = '本册索引已清除';
                });
            },
            child: const Text('清除本册索引'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
