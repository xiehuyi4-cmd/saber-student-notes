import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:bson/bson.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/file_manager/file_manager.dart';

/// A saved revision references immutable assets. Repeated saves of a large PDF
/// keep just one extra copy of the PDF, not one per checkpoint.
class FolioRevision {
  const FolioRevision(this.folder, this.stamp, this.blocks, this.page);
  final Directory folder;
  final int stamp;
  final List<String> blocks;
  final int page;
  DateTime get time => DateTime.fromMicrosecondsSinceEpoch(stamp);

  Future<Uint8List> read(int i) async {
    final id = blocks[i];
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(id)) throw const FormatException();
    final bytes = await File(p.join(folder.path, id)).readAsBytes();
    if (sha256.convert(bytes).toString() != id) throw const FormatException();
    return bytes;
  }

  Future<Map> readPage(int index) async {
    final root = BsonCodec.deserialize(BsonBinary.from(await read(0)));
    final pages = root['z'] as List;
    if (index < 0 || index >= pages.length) throw const FormatException();
    return pages[index] as Map;
  }

  Future<String> restoreCopy(String note) async {
    final path = await FileManager.suffixFilePathToMakeItUnique(
      '$note 还原 $stamp',
    );
    for (var i = 1; i < blocks.length; i++) {
      await FileManager.writeFile(
        '$path.sbn2.${i - 1}',
        await read(i),
        awaitWrite: true,
      );
    }
    await FileManager.writeFile('$path.sbn2', await read(0), awaitWrite: true);
    return path;
  }
}

abstract final class FolioArchive {
  static const limit = 12;

  static Future<Directory> folder(String note) async {
    final root = await getApplicationSupportDirectory();
    return Directory(
      p.join(
        root.path,
        'folio-versions',
        sha256.convert(utf8.encode(note)).toString(),
      ),
    );
  }

  static Future<List<FolioRevision>> list(Directory dir) async {
    if (!dir.existsSync()) return [];
    final result = <FolioRevision>[];
    await for (final f in dir.list(followLinks: false)) {
      if (f is! File || !f.path.endsWith('.rev')) continue;
      final stamp = int.tryParse(p.basenameWithoutExtension(f.path));
      if (stamp == null) continue;
      try {
        final map = jsonDecode(await f.readAsString()) as Map;
        final blocks = List<String>.from(map['blocks']);
        if (blocks.isNotEmpty)
          result.add(FolioRevision(dir, stamp, blocks, map['page'] as int));
      } on Object {
        // A damaged manifest must never make other revisions inaccessible.
      }
    }
    result.sort((a, b) => b.stamp.compareTo(a.stamp));
    return result;
  }

  static Future<void> _write(File target, List<int> data) async {
    final temp = File('${target.path}.pending');
    await temp.writeAsBytes(data, flush: true);
    await temp.rename(target.path);
  }

  static Future<bool> snapshot(
    String note,
    int assets,
    int page, {
    bool force = false,
  }) async {
    final dir = await folder(note);
    final file = FileManager.getFile('$note.sbn2');
    return Isolate.run(() => checkpoint(dir, file, assets, page, force: force));
  }

  static Future<bool> checkpoint(
    Directory dir,
    File main,
    int count,
    int page, {
    bool force = false,
  }) async {
    final existing = await list(dir);
    final now = DateTime.now();
    if (!force &&
        existing.isNotEmpty &&
        now.difference(existing.first.time).inSeconds < 120)
      return false;
    await dir.create(recursive: true);
    final ids = <String>[];
    for (var i = -1; i < count; i++) {
      final file = i == -1 ? main : File('${main.path}.$i');
      final hash = (await sha256.bind(file.openRead()).first).toString();
      final block = File(p.join(dir.path, hash));
      if (!block.existsSync()) {
        final pending = await file.copy('${block.path}.pending');
        await pending.rename(block.path);
      }
      ids.add(hash);
    }
    if (existing.isNotEmpty && existing.first.blocks.join() == ids.join())
      return false;
    final manifest = File(
      p.join(dir.path, '${now.microsecondsSinceEpoch}.rev'),
    );
    await _write(
      manifest,
      utf8.encode(jsonEncode({'blocks': ids, 'page': page})),
    );
    final keep = {
      ...ids,
      for (final old in existing.take(limit - 1)) ...old.blocks,
    };
    for (final expired in existing.skip(limit - 1)) {
      await File(p.join(dir.path, '${expired.stamp}.rev')).delete();
    }
    await for (final f in dir.list(followLinks: false)) {
      if (f is! File) continue;
      final name = p.basename(f.path);
      if (RegExp(r'^[0-9a-f]{64}$').hasMatch(name) && !keep.contains(name))
        await f.delete();
    }
    return true;
  }
}
