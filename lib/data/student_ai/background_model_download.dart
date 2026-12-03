import 'dart:async';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:path/path.dart' as path;
import 'package:saber/data/student_ai/study_model_download.dart';

/// Android WorkManager transfers survive closing the dialog and backgrounding.
/// Downloads are never installed as models until their size and hash verify.
class BackgroundModelDownload {
  static const group = 'student-models';
  static Future<void>? _setup;

  static Future<void> initialize() => _setup ??= _initialize();

  static Future<void> _initialize() async {
    final downloader = FileDownloader();
    await downloader.configure(androidConfig: [(Config.runInForeground, Config.always)]);
    downloader.configureNotificationForGroup(group,
      running: const TaskNotification('学习模型下载中', '{filename} {progress}'),
      complete: const TaskNotification('学习模型下载完成', '{filename}'),
      error: const TaskNotification('学习模型下载失败', '{filename}'),
      paused: const TaskNotification('学习模型下载已暂停', '{filename}'),
      progressBar: true,
    );
    await downloader.start();
  }

  static Future<bool> promote(File target, int size, String hash) async {
    if (await StudyModelDownload.verified(target, expectedSize: size, expectedHash: hash)) return true;
    final staged = File('${target.path}.background');
    if (!await StudyModelDownload.verified(staged, expectedSize: size, expectedHash: hash)) return false;
    if (target.existsSync()) await target.delete();
    await staged.rename(target.path);
    return true;
  }

  static Future<void> pause() async {
    await initialize();
    await FileDownloader().pauseAll(group: group);
  }

  static Future<void> run({
    required List<({File target, Uri url, int size, String hash})> items,
    required void Function(double) progress,
    required bool Function() shouldStop,
  }) async {
    await initialize();
    final downloader = FileDownloader();
    final pending = <DownloadTask>[];
    for (final item in items) {
      if (await StudyModelDownload.verified(item.target, expectedSize: item.size, expectedHash: item.hash)) continue;
      final staged = File('${item.target.path}.background');
      if (await StudyModelDownload.verified(staged, expectedSize: item.size, expectedHash: item.hash)) continue;
      final task = DownloadTask(
        taskId: 'student-${item.hash.substring(0, 16)}', url: item.url.toString(),
        filename: path.basename(staged.path), baseDirectory: BaseDirectory.applicationSupport,
        group: group, updates: Updates.statusAndProgress, retries: 3, allowPause: true,
        displayName: path.basename(item.target.path),
      );
      final record = await downloader.database.recordForId(task.taskId);
      if (record?.status == TaskStatus.paused) {
        if (!await downloader.resume(task)) throw StateError('无法继续已暂停的模型下载');
        await Future<void>.delayed(const Duration(seconds: 2));
      } else if (record == null || record.status.isFinalState) {
        await downloader.database.deleteRecordWithId(task.taskId);
        if (!await downloader.enqueue(task)) throw StateError('无法启动模型后台下载');
      }
      pending.add(task);
    }
    final total = items.fold<int>(0, (n, item) => n + item.size);
    while (pending.isNotEmpty) {
      if (shouldStop()) throw StateError('已停止等待，下载状态保留');
      var doneBytes = 0.0;
      for (final item in items) {
        final task = pending.where((t) => t.taskId == 'student-${item.hash.substring(0, 16)}').firstOrNull;
        if (task == null) { doneBytes += item.size; continue; }
        final record = await downloader.database.recordForId(task.taskId);
        if (record == null) continue;
        if (record.status == TaskStatus.complete) {
          pending.remove(task);
          doneBytes += item.size;
        } else if (record.status == TaskStatus.failed || record.status == TaskStatus.notFound || record.status == TaskStatus.canceled) {
          throw StateError('模型下载失败：${record.exception ?? record.status}');
        } else if (record.status == TaskStatus.paused) {
          throw StateError('模型下载已暂停');
        } else {
          doneBytes += item.size * record.progress.clamp(0.0, 1.0);
        }
      }
      progress(doneBytes / total);
      if (pending.isNotEmpty) await Future<void>.delayed(const Duration(seconds: 1));
    }
    for (final item in items) {
      if (shouldStop()) throw StateError('已停止等待，下载状态保留');
      if (!await promote(item.target, item.size, item.hash)) {
        throw const FormatException('下载文件的大小或 SHA-256 不匹配');
      }
    }
  }
}
