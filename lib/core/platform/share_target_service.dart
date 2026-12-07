import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../storage/storage_helper.dart';

/// Manages system-level sharing: Android Share Sheet intent listening
/// and Windows Explorer context menu & SendTo integration.
class ShareTargetService {
  static const _channel = MethodChannel('com.hotshare.app/share_target');
  static final ShareTargetService instance = ShareTargetService._();

  ShareTargetService._();

  final StreamController<List<String>> _sharedFilesController =
      StreamController<List<String>>.broadcast();

  Stream<List<String>> get sharedFilesStream => _sharedFilesController.stream;

  bool _initialized = false;

  /// Initializes listeners for incoming system shares.
  void init() {
    if (_initialized) return;
    _initialized = true;

    if (Platform.isAndroid) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onFilesShared') {
          final List<dynamic>? files = call.arguments;
          if (files != null && files.isNotEmpty) {
            final paths = files.map((e) => e.toString()).toList();
            _sharedFilesController.add(paths);
          }
        }
      });

      // Query any files shared while the app was cold-started
      _channel.invokeMethod<List<dynamic>>('getInitialSharedFiles').then((files) {
        if (files != null && files.isNotEmpty) {
          final paths = files.map((e) => e.toString()).toList();
          _sharedFilesController.add(paths);
        }
      });
    }
  }

  /// Manually deliver CLI arguments (e.g. from Windows `--send <path>`).
  void deliverCommandLineFiles(List<String> paths) {
    if (paths.isNotEmpty) {
      _sharedFilesController.add(paths);
    }
  }

  /// Asks Android native layer to purge temporary share copy cache.
  Future<void> clearShareCache() async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('clearShareCache');
      } catch (_) {}
    }
  }

  /// Fast native Android multi-file picker that resolves direct storage paths
  /// and metadata immediately without copying gigabytes into cache first.
  Future<List<FilePayload>> pickFilesFast() async {
    if (!Platform.isAndroid) return const [];
    try {
      final rawList = await _channel.invokeMethod<List<dynamic>>('pickFilesFast');
      return _parsePickedPayloads(rawList);
    } catch (_) {
      return const [];
    }
  }

  /// Native Android SAF folder picker (`ACTION_OPEN_DOCUMENT_TREE`) that
  /// traverses child documents reliably across all Android OS versions.
  Future<List<FilePayload>> pickFolderFast() async {
    if (!Platform.isAndroid) return const [];
    try {
      final rawList = await _channel.invokeMethod<List<dynamic>>('pickFolderFast');
      return _parsePickedPayloads(rawList);
    } catch (_) {
      return const [];
    }
  }

  List<FilePayload> _parsePickedPayloads(List<dynamic>? rawList) {
    if (rawList == null || rawList.isEmpty) return const [];
    final payloads = <FilePayload>[];
    for (final item in rawList) {
      if (item is Map) {
        final directPath = item['path'] as String?;
        final uri = item['uri'] as String?;
        final name = (item['name'] as String?) ?? 'file';
        final size = (item['size'] as num?)?.toInt() ?? 0;

        payloads.add(FilePayload(
          file: File(directPath ?? ''),
          relativePath: name,
          size: size,
          contentUri: directPath == null ? uri : null,
        ));
      }
    }
    return payloads;
  }

  /// Copies a single non-direct Android content:// URI to cache on demand.
  Future<String?> stageContentUri(String uri, String name) async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('stageContentUri', {
        'uri': uri,
        'name': name,
      });
    } catch (_) {
      return null;
    }
  }

  /// Publishes a temporary file into Android's public Downloads/HotShare via MediaStore
  /// and deletes [tempPath] immediately afterwards.
  Future<String?> saveToDownloads(String tempPath, String relativePath) async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('saveToDownloads', {
        'tempPath': tempPath,
        'relativePath': relativePath,
      });
    } catch (_) {
      return null;
    }
  }

  /// Opens a `content://` URI on Android using the system app chooser.
  Future<bool> openFileUri(String uri) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openFileUri', {'uri': uri}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Launches the native Android OS share tray for a local file path or `content://` URI.
  Future<bool> shareFile(String path) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('shareFile', {'path': path}) ?? false;
    } catch (_) {
      return false;
    }
  }

  // ── Windows Explorer Integrations ──────────────────────────────────────────

  /// Path to Windows SendTo directory.
  String? get _windowsSendToPath {
    final appData = Platform.environment['APPDATA'];
    if (appData == null) return null;
    return '$appData\\Microsoft\\Windows\\SendTo\\HotShare.lnk';
  }

  /// Checks if the SendTo shortcut exists.
  bool isWindowsSendToEnabled() {
    if (!Platform.isWindows) return false;
    final path = _windowsSendToPath;
    return path != null && File(path).existsSync();
  }

  /// Toggles the Windows "Send To" shortcut.
  Future<bool> setWindowsSendToEnabled(bool enabled) async {
    if (!Platform.isWindows) return false;
    final linkPath = _windowsSendToPath;
    if (linkPath == null) return false;

    if (!enabled) {
      final file = File(linkPath);
      if (file.existsSync()) file.deleteSync();
      return true;
    }

    try {
      final exe = Platform.resolvedExecutable;
      final script =
          "\$ws = New-Object -ComObject WScript.Shell; "
          "\$s = \$ws.CreateShortcut('$linkPath'); "
          "\$s.TargetPath = '$exe'; "
          "\$s.Arguments = '--send'; "
          "\$s.Save()";
      final res = await Process.run('powershell', ['-NoProfile', '-Command', script]);
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// Checks if the Windows Right-Click context menu registry entry is registered.
  Future<bool> isWindowsContextMenuEnabled() async {
    if (!Platform.isWindows) return false;
    try {
      final res = await Process.run('reg', [
        'query',
        r'HKCU\Software\Classes\*\shell\HotShare',
      ]);
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// Registers or unregisters the Windows Explorer right-click context menu.
  Future<bool> setWindowsContextMenuEnabled(bool enabled) async {
    if (!Platform.isWindows) return false;
    const regKey = r'HKCU\Software\Classes\*\shell\HotShare';

    if (!enabled) {
      try {
        final res = await Process.run('reg', ['delete', regKey, '/f']);
        return res.exitCode == 0;
      } catch (_) {
        return false;
      }
    }

    try {
      final exe = Platform.resolvedExecutable;
      // Register menu title and command
      await Process.run('reg', [
        'add',
        regKey,
        '/ve',
        '/d',
        'Send with HotShare',
        '/f',
      ]);
      await Process.run('reg', [
        'add',
        regKey,
        '/v',
        'Icon',
        '/d',
        exe,
        '/f',
      ]);
      final cmdRes = await Process.run('reg', [
        'add',
        '$regKey\\command',
        '/ve',
        '/d',
        '"$exe" --send "%1"',
        '/f',
      ]);
      return cmdRes.exitCode == 0;
    } catch (_) {
      return false;
    }
  }
}
