import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_file/open_file.dart';
import 'package:saber/components/settings/update_dialog.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/saber_version.dart';
import 'package:saber/data/version.dart' as version;

abstract class UpdateManager {
  static final log = Logger('UpdateManager');

  static final Uri versionUrl = Uri.parse(
    'https://raw.githubusercontent.com/xiehuyi4-cmd/saber-student-notes/main/lib/data/version.dart',
  );
  static final Uri apiUrl = Uri.parse(
    'https://api.github.com/repos/xiehuyi4-cmd/saber-student-notes/releases/latest',
  );

  /// The availability of an update.
  static final ValueNotifier<UpdateStatus> status = ValueNotifier(.upToDate);
  static int? newestVersion;

  static var _hasShownUpdateDialog = false;
  static Future<void> showUpdateDialog(
    BuildContext context, {
    bool userTriggered = false,
  }) async {
    if (!userTriggered) {
      if (status.value == .upToDate) {
        // check for updates if not already done
        await stows.shouldCheckForUpdates.waitUntilRead();
        if (!stows.shouldCheckForUpdates.value) return;
        final result = await _checkForUpdate();
        if (result == null) return;
        status.value = result;
      }
      if (status.value != .updateRecommended) return; // no update available
      if (_hasShownUpdateDialog) return; // already shown
    } else {
      final result = await _checkForUpdate();
      if (!context.mounted) return;
      if (result == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('暂时无法检查更新，请稍后重试')),
        );
        return;
      }
      status.value = result;
      if (status.value == .upToDate) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('当前已是最新版本（${version.buildNumber}）'),
          ),
        );
        return;
      }
    }

    if (!context.mounted) return;
    _hasShownUpdateDialog = true;
    return await showDialog(
      context: context,
      builder: (context) => const UpdateDialog(),
    );
  }

  static Future<UpdateStatus?> _checkForUpdate() async {
    const int currentVersion = version.buildNumber;

    try {
      final latest = await getNewestVersion();
      if (latest == null) return null;
      newestVersion = latest;
      return getUpdateStatus(currentVersion, latest);
    } catch (e, st) {
      log.warning('Failed to check for update: $e', e, st);
      return null;
    }
  }

  /// Returns the version number hosted on GitHub (at [versionUrl]).
  /// If you provide a [latestVersionFile] (i.e. for testing),
  /// it will be used instead of downloading from GitHub.
  @visibleForTesting
  static Future<int?> getNewestVersion([String? latestVersionFile]) async {
    latestVersionFile ??= await _downloadLatestVersionFileFromGitHub();

    // extract the number from the latest version.dart
    final RegExp numberRegex = RegExp(
      r'^\s*const\s+(?:int\s+)?buildNumber\s*=\s*(\d+)\s*;',
      multiLine: true,
    );
    final RegExpMatch? newestVersionMatch = numberRegex.firstMatch(
      latestVersionFile,
    );
    if (newestVersionMatch == null) return null;

    final int newestVersion = int.tryParse(newestVersionMatch[0] ?? '0') ?? 0;
    if (newestVersion == 0) return null;

    return newestVersion;
  }

  static Future<String> _downloadLatestVersionFileFromGitHub() async {
    // download the latest version.dart
    final http.Response response;
    try {
      response = await http.get(versionUrl).timeout(const Duration(seconds: 8));
    } catch (e) {
      throw SocketException('Failed to download version.dart, ${e.toString()}');
    }
    if (response.statusCode >= 400)
      throw SocketException(
        'Failed to download version.dart, HTTP status code ${response.statusCode}',
      );

    return response.body;
  }

  @visibleForTesting
  static UpdateStatus getUpdateStatus(
    int currentVersionNumber,
    int newestVersionNumber,
  ) {
    if (currentVersionNumber >= 1000000 || newestVersionNumber >= 1000000) {
      return newestVersionNumber > currentVersionNumber
          ? .updateRecommended
          : .upToDate;
    }

    final currentVersion = SaberVersion.fromNumber(currentVersionNumber)
        .copyWith(revision: 0);
    final newestVersion = SaberVersion.fromNumber(newestVersionNumber)
        .copyWith(revision: 0);

    // Check if we're up to date
    if (newestVersion.buildNumber <= currentVersion.buildNumber) {
      return .upToDate;
    }

    // Check if the update is low priority
    if (!stows.shouldAlwaysAlertForUpdates.value) {
      // Only prompt user every second patch
      if (newestVersion.buildNumber - currentVersion.buildNumber <
          SaberVersion.fromName('0.0.2').buildNumber) {
        return .updateOptional;
      }

      // Don't prompt user when patch version is 0 (e.g. 0.15.0)
      // since there might still be bugs to fix
      if (newestVersion.patch == 0) {
        return .updateOptional;
      }
    }

    return .updateRecommended;
  }

  static Future<String?> getLatestDownloadUrl([
    @visibleForTesting String? apiResponse,
    @visibleForTesting TargetPlatform? platform,
  ]) async {
    platform ??= defaultTargetPlatform;

    if (!UpdateManager.platformFileRegex.containsKey(platform)) return null;

    if (apiResponse == null) {
      final http.Response response;
      try {
        response = await http.get(apiUrl);
      } catch (e) {
        throw const SocketException('Failed to fetch latest release');
      }
      if (response.statusCode >= 400)
        throw SocketException(
          'Failed to fetch latest release, HTTP status code ${response.statusCode}',
        );
      apiResponse = response.body;
    }

    final Map<String, dynamic> json = jsonDecode(apiResponse);
    final RegExp platformFileRegex = UpdateManager.platformFileRegex[platform]!;
    final Map<String, dynamic>? asset = (json['assets'] as List).firstWhere(
      (asset) => platformFileRegex.hasMatch(asset['name']),
      orElse: () => null,
    );
    return asset?['browser_download_url'];
  }

  static final Map<TargetPlatform, RegExp> platformFileRegex = {
    .android: RegExp(r'-arm64-release\.apk$|\.apk$', caseSensitive: false),
    .windows: RegExp(r'\.exe'),
  };

  /// Downloads the update file from [downloadUrl] and installs it.
  static Future<void> directlyDownloadUpdate(
    String downloadUrl, {
    required void Function(TaskStatus)? onStatus,
    required void Function(double)? onProgress,
  }) async {
    final fileName = downloadUrl.substring(downloadUrl.lastIndexOf('/') + 1);
    final task = DownloadTask(
      url: downloadUrl,
      filename: fileName,
      baseDirectory: BaseDirectory.temporary,
    );
    await FileDownloader().configure(
      globalConfig: [
        (Config.skipExistingFiles, 1),
        (Config.checkAvailableSpace, 1),
      ],
    );
    final result = await FileDownloader().download(
      task,
      onStatus: onStatus,
      onProgress: onProgress,
    );
    if (result.status == TaskStatus.complete) {
      log.info('Update downloaded successfully: ${result.status}');
      await OpenFile.open(await task.filePath());
    } else {
      log.severe(
        'Failed to download update from $downloadUrl: '
        '${result.status} ${result.exception} ${result.responseBody}',
      );
    }
  }

  static Future<String?> getChangelog({
    String localeCode = 'en-US',
    @visibleForTesting int? newestVersion,
  }) async {
    newestVersion ??= UpdateManager.newestVersion;
    assert(newestVersion != null);

    log.info('Fetching release notes from $apiUrl');
    final http.Response response;
    try {
      response = await http.get(apiUrl);
    } catch (e, st) {
      log.severe('Failed to download changelog: $e', e, st);
      return null;
    }
    if (response.statusCode >= 400) return null;

    try {
      final json = jsonDecode(response.body);
      if (json is Map<String, dynamic>) {
        final body = (json['body'] as String?)?.trim() ?? '';
        if (body.isNotEmpty) return body;
      }
    } catch (_) {
      // Ignore malformed JSON.
    }
    return null;
  }
}

enum UpdateStatus {
  /// No update is currently advertised.
  upToDate,

  /// An update is available, but the user doesn't need to be notified
  updateOptional,

  /// An update is available and the user should be notified
  updateRecommended,
}
