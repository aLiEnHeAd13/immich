import 'dart:async';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/services/api.service.dart';
import 'package:immich_mobile/utils/image_url_builder.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Opens videos that the built-in player can't handle (e.g. *.mts) in VLC.
///
/// The original file is downloaded to the cache and handed to VLC through a
/// small native helper (see VlcPlugin.kt).
class VlcLauncher {
  const VlcLauncher._();

  static final Logger _log = Logger('VlcLauncher');
  static const MethodChannel _channel = MethodChannel('immich_zoom/vlc');
  static const String _cacheDir = 'vlc-playback';

  /// File extensions (lowercase, with dot) that get the "Open in VLC" button.
  /// Add or remove entries here to change which videos are affected.
  static const Set<String> externalPlayerExtensions = {
    '.mts',
    '.m2ts',
    '.m2t',
    '.ts',
    '.avi',
    '.wmv',
    '.flv',
    '.mpg',
    '.mpeg',
    '.vob',
    '.divx',
    '.asf',
    '.rm',
    '.rmvb',
  };

  static bool needsExternalPlayer(BaseAsset asset) {
    if (!Platform.isAndroid || !asset.isVideo) {
      return false;
    }
    return externalPlayerExtensions.contains(p.extension(asset.name).toLowerCase());
  }

  static String _t(BuildContext context, String de, String en) =>
      Localizations.localeOf(context).languageCode == 'de' ? de : en;

  static void _showMessage(BuildContext context, String message) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  static Future<void> open(BuildContext context, BaseAsset asset) async {
    final remoteId = asset.remoteId;
    if (remoteId == null) {
      _showMessage(context, _t(context, 'Video ist nicht auf dem Server verfügbar.', 'Video is not available on the server.'));
      return;
    }

    final title = _t(context, 'Video wird geladen …', 'Loading video …');
    final cancelLabel = _t(context, 'Abbrechen', 'Cancel');
    final progress = ValueNotifier<double>(0);
    final taskId = 'vlc-$remoteId-${DateTime.now().microsecondsSinceEpoch}';
    var cancelled = false;
    BuildContext? dialogContext;

    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) {
          dialogContext = ctx;
          return AlertDialog(
            title: Text(title),
            content: ValueListenableBuilder<double>(
              valueListenable: progress,
              builder: (_, value, _) => LinearProgressIndicator(value: value > 0 ? value : null),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  cancelled = true;
                  unawaited(FileDownloader().cancelTaskWithId(taskId));
                  Navigator.of(ctx).pop();
                },
                child: Text(cancelLabel),
              ),
            ],
          );
        },
      ),
    );

    String? path;
    try {
      // Only keep the most recent video around.
      final oldDir = Directory(p.join((await getTemporaryDirectory()).path, _cacheDir));
      if (await oldDir.exists()) {
        await oldDir.delete(recursive: true);
      }

      final safeName = asset.name.replaceAll(RegExp(r'[\\/]'), '_');
      final task = DownloadTask(
        taskId: taskId,
        url: getOriginalUrlForRemoteId(remoteId, edited: asset.isEdited),
        headers: ApiService.getRequestHeaders(),
        filename: safeName.isEmpty ? remoteId : safeName,
        directory: _cacheDir,
        baseDirectory: BaseDirectory.temporary,
        updates: Updates.statusAndProgress,
      );
      final result = await FileDownloader().download(task, onProgress: (value) => progress.value = value);
      if (result.status == TaskStatus.complete) {
        path = await task.filePath();
      } else if (!cancelled) {
        _log.severe('Download for ${asset.name} failed with status ${result.status}', result.exception);
      }
    } catch (error, stack) {
      _log.severe('Failed to prepare video for VLC', error, stack);
    } finally {
      final ctx = dialogContext;
      if (!cancelled && ctx != null && ctx.mounted) {
        Navigator.of(ctx).pop();
      }
      progress.dispose();
    }

    if (cancelled || !context.mounted) {
      return;
    }
    if (path == null) {
      _showMessage(context, _t(context, 'Das Video konnte nicht geladen werden.', 'Could not load the video.'));
      return;
    }

    try {
      final result = await _channel.invokeMethod<String>('open', {'path': path});
      if (result == 'not_installed') {
        _showMessage(context, _t(context, 'VLC ist nicht installiert.', 'VLC is not installed.'));
      }
    } catch (error, stack) {
      _log.severe('Failed to launch VLC', error, stack);
      _showMessage(context, _t(context, 'VLC konnte nicht geöffnet werden.', 'Could not open VLC.'));
    }
  }
}
