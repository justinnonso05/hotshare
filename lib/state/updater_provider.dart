import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../../data/settings/app_settings.dart';
import '../core/updater/update_manifest.dart';
import '../core/updater/update_service.dart';
import '../core/updater/updater_config.dart';
import 'engine_provider.dart';
import 'transfer_queue_provider.dart';

enum UpdaterUiStatus {
  idle,
  checking,
  available,
  deferredForTransfer,
  downloading,
  needsUnknownSources,
  portableFallback,
  blockedByAntivirus,
  upToDate,
  error,
  whatsNew,
}

class UpdaterState {
  final UpdaterUiStatus status;
  final UpdateManifest? manifest;
  final String installedVersion;
  final int installedBuild;
  final double progress;
  final int bytesDone;
  final int totalBytes;
  final String? downloadedPath;
  final String? errorMessage;
  final bool postponed;
  final bool isManualCheck;

  const UpdaterState({
    this.status = UpdaterUiStatus.idle,
    this.manifest,
    this.installedVersion = '1.2.0',
    this.installedBuild = 12,
    this.progress = 0.0,
    this.bytesDone = 0,
    this.totalBytes = 0,
    this.downloadedPath,
    this.errorMessage,
    this.postponed = false,
    this.isManualCheck = false,
  });

  UpdaterState copyWith({
    UpdaterUiStatus? status,
    UpdateManifest? manifest,
    String? installedVersion,
    int? installedBuild,
    double? progress,
    int? bytesDone,
    int? totalBytes,
    String? downloadedPath,
    String? errorMessage,
    bool? postponed,
    bool? isManualCheck,
  }) {
    return UpdaterState(
      status: status ?? this.status,
      manifest: manifest ?? this.manifest,
      installedVersion: installedVersion ?? this.installedVersion,
      installedBuild: installedBuild ?? this.installedBuild,
      progress: progress ?? this.progress,
      bytesDone: bytesDone ?? this.bytesDone,
      totalBytes: totalBytes ?? this.totalBytes,
      downloadedPath: downloadedPath ?? this.downloadedPath,
      errorMessage: errorMessage ?? this.errorMessage,
      postponed: postponed ?? this.postponed,
      isManualCheck: isManualCheck ?? this.isManualCheck,
    );
  }
}

class UpdaterNotifier extends Notifier<UpdaterState> {
  CancelToken? _cancelToken;
  bool _initialCheckRan = false;
  bool _awaitingUnknownSourcesReturn = false;

  @override
  UpdaterState build() {
    Future.microtask(_initOnLaunch);
    return const UpdaterState();
  }

  Future<void> _initOnLaunch() async {
    await UpdateService.instance.cleanupOldInstallers();

    final info = await PackageInfo.fromPlatform();
    final buildNum = int.tryParse(info.buildNumber) ?? 12;
    state = state.copyWith(
      installedVersion: info.version,
      installedBuild: buildNum,
    );

    final settings = ref.read(settingsProvider);

    // Show one-time "Updated to X.Y.Z" if build increased since last launch
    if (settings.lastSeenInstalledBuild > 0 &&
        buildNum > settings.lastSeenInstalledBuild) {
      await ref.read(settingsProvider.notifier).update(
            (s) => s.copyWith(lastSeenInstalledBuild: buildNum),
          );
      final manifest = await UpdateService.instance
          .fetchVerifiedManifest(beta: settings.includeBetaUpdates);
      state = state.copyWith(
        status: UpdaterUiStatus.whatsNew,
        manifest: manifest,
      );
      return;
    } else if (settings.lastSeenInstalledBuild == 0) {
      await ref.read(settingsProvider.notifier).update(
            (s) => s.copyWith(lastSeenInstalledBuild: buildNum),
          );
    }

    if (_initialCheckRan) return;
    _initialCheckRan = true;

    if (UpdaterConfig.isStoreBuild) {
      if (Platform.isAndroid && settings.autoCheckUpdates) {
        await UpdateService.instance.checkPlayStoreUpdate();
      }
      return;
    }

    if (!settings.autoCheckUpdates) return;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    const oneDayMs = 24 * 60 * 60 * 1000;
    if (nowMs - settings.lastUpdateCheckMs < oneDayMs) {
      return;
    }

    await checkForUpdates(manual: false);
  }

  Future<void> checkForUpdates({required bool manual}) async {
    if (UpdaterConfig.isStoreBuild) {
      if (Platform.isAndroid && manual) {
        await UpdateService.instance.checkPlayStoreUpdate();
      }
      return;
    }

    state = state.copyWith(
      status: UpdaterUiStatus.checking,
      isManualCheck: manual,
      errorMessage: null,
    );

    final settings = ref.read(settingsProvider);
    final manifest = await UpdateService.instance
        .fetchVerifiedManifest(beta: settings.includeBetaUpdates);

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await ref.read(settingsProvider.notifier).update(
          (s) => s.copyWith(lastUpdateCheckMs: nowMs),
        );

    if (manifest == null) {
      state = state.copyWith(
        status: manual ? UpdaterUiStatus.error : UpdaterUiStatus.idle,
        errorMessage: manual ? 'Could not check for updates. Check your connection.' : null,
      );
      return;
    }

    if (!manifest.isNewerThan(state.installedBuild)) {
      state = state.copyWith(
        status: manual ? UpdaterUiStatus.upToDate : UpdaterUiStatus.idle,
        manifest: manifest,
      );
      return;
    }

    if (!manual && settings.skippedUpdateBuild == manifest.build) {
      state = state.copyWith(status: UpdaterUiStatus.idle);
      return;
    }

    final transferActive = ref.read(activeTransferProvider).isActive ||
        ref.read(transferQueueProvider).isActive;

    state = state.copyWith(
      status: transferActive
          ? UpdaterUiStatus.deferredForTransfer
          : UpdaterUiStatus.available,
      manifest: manifest,
      postponed: false,
    );
  }

  void notifyTransfersFinished() {
    if (state.status == UpdaterUiStatus.deferredForTransfer &&
        state.manifest != null) {
      state = state.copyWith(status: UpdaterUiStatus.available);
    }
  }

  Future<void> startDownloadAndInstall() async {
    if (state.status == UpdaterUiStatus.downloading) return;

    final manifest = state.manifest;
    if (manifest == null) return;

    final asset = Platform.isWindows ? manifest.windows : manifest.android;
    if (asset == null || asset.url.isEmpty) {
      state = state.copyWith(
        status: UpdaterUiStatus.error,
        errorMessage: 'No installer found for this platform.',
      );
      return;
    }

    final hasSpace = await UpdateService.instance.hasEnoughDiskSpace(asset.size);
    if (!hasSpace) {
      state = state.copyWith(
        status: UpdaterUiStatus.error,
        errorMessage: 'Not enough free disk space to download this update.',
      );
      return;
    }

    final token = CancelToken();
    _cancelToken = token;

    state = state.copyWith(
      status: UpdaterUiStatus.downloading,
      progress: 0.0,
      bytesDone: 0,
      totalBytes: asset.size,
      errorMessage: null,
    );

    try {
      final path = await UpdateService.instance.downloadAndVerify(
        asset: asset,
        version: manifest.version,
        cancelToken: token,
        onProgress: (done, total) {
          if (!identical(_cancelToken, token)) return;
          state = state.copyWith(
            bytesDone: done,
            totalBytes: total,
            progress: total > 0 ? (done / total).clamp(0.0, 1.0) : 0.0,
          );
        },
      );

      if (!identical(_cancelToken, token)) return;
      state = state.copyWith(downloadedPath: path);
      await _triggerInstall(path);
    } catch (e) {
      if (token.isCancelled ||
          (e is DioException && e.type == DioExceptionType.cancel)) {
        if (identical(_cancelToken, token)) {
          state = state.copyWith(status: UpdaterUiStatus.idle);
        }
        return;
      }
      if (!identical(_cancelToken, token)) return;
      state = state.copyWith(
        status: UpdaterUiStatus.error,
        errorMessage: _friendlyErrorMessage(e),
      );
    }
  }

  String _friendlyErrorMessage(Object e) {
    if (e is DioException) {
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          return 'Download timed out. Check your internet connection and try again.';
        case DioExceptionType.connectionError:
          return 'Could not reach the update server. Check your internet connection.';
        case DioExceptionType.badResponse:
          final code = e.response?.statusCode;
          return code != null
              ? 'Update server returned an error (HTTP $code). Please try again later.'
              : 'Update server returned an unexpected response. Please try again later.';
        case DioExceptionType.badCertificate:
          return 'Secure connection to the update server failed. Check your device clock and network.';
        case DioExceptionType.cancel:
          return 'Update download was cancelled.';
        case DioExceptionType.unknown:
          if (e.error is SocketException) {
            return 'Connection lost while downloading. Check your internet and try again.';
          }
          return 'Network error while downloading the update. Please try again.';
        default:
          return 'Network error while downloading the update. Please try again.';
      }
    }
    if (e is SocketException || e is HandshakeException) {
      return 'Connection lost while downloading. Check your internet and try again.';
    }
    if (e is FileSystemException) {
      return 'Could not save the update file. Check storage permissions and free space.';
    }
    final raw = e.toString().toLowerCase();
    if (raw.contains('corrupted')) {
      return 'Downloaded update failed verification. Please try again.';
    }
    return 'Something went wrong while updating. Please try again.';
  }

  Future<void> _triggerInstall(String path) async {
    if (Platform.isAndroid) {
      final outcome = await UpdateService.instance.installAndroidApk(path);
      if (outcome == InstallOutcome.needsUnknownSourcesPermission) {
        _awaitingUnknownSourcesReturn = true;
        state = state.copyWith(status: UpdaterUiStatus.needsUnknownSources);
      } else if (outcome == InstallOutcome.failed) {
        state = state.copyWith(
          status: UpdaterUiStatus.error,
          errorMessage: 'Could not launch Android installer.',
        );
      } else {
        state = state.copyWith(status: UpdaterUiStatus.idle);
      }
    } else if (Platform.isWindows) {
      final outcome = await UpdateService.instance.installWindowsSetup(
        exePath: path,
        onGracefulExit: () async {
          ref.read(engineProvider).dispose();
          try {
            await trayManager.destroy();
          } catch (_) {}
          try {
            await windowManager.destroy();
          } catch (_) {}
          exit(0);
        },
      );

      if (outcome == InstallOutcome.portableModeFallback) {
        state = state.copyWith(status: UpdaterUiStatus.portableFallback);
      } else if (outcome == InstallOutcome.blockedByAntivirus) {
        state = state.copyWith(status: UpdaterUiStatus.blockedByAntivirus);
      } else if (outcome == InstallOutcome.failed) {
        state = state.copyWith(
          status: UpdaterUiStatus.error,
          errorMessage: 'Failed to launch Windows installer.',
        );
      }
    }
  }

  Future<void> onAppResumed() async {
    if (!Platform.isAndroid || !_awaitingUnknownSourcesReturn) return;
    _awaitingUnknownSourcesReturn = false;

    final path = state.downloadedPath;
    if (path == null) {
      state = state.copyWith(status: UpdaterUiStatus.idle);
      return;
    }

    final allowed = await UpdateService.instance.canAndroidInstallPackages();
    if (allowed) {
      await _triggerInstall(path);
    } else {
      // User declined permission: stay on current version and don't nag until next launch
      state = state.copyWith(
        status: UpdaterUiStatus.idle,
        postponed: true,
      );
    }
  }

  void cancelDownload() {
    _cancelToken?.cancel();
    state = state.copyWith(status: UpdaterUiStatus.idle);
  }

  void later() {
    state = state.copyWith(
      status: UpdaterUiStatus.idle,
      postponed: true,
    );
  }

  Future<void> skipThisVersion() async {
    final build = state.manifest?.build ?? 0;
    if (build > 0) {
      await ref.read(settingsProvider.notifier).update(
            (s) => s.copyWith(skippedUpdateBuild: build),
          );
    }
    state = state.copyWith(
      status: UpdaterUiStatus.idle,
      postponed: false,
    );
  }

  void dismiss() {
    state = state.copyWith(status: UpdaterUiStatus.idle);
  }
}

final updaterProvider = NotifierProvider<UpdaterNotifier, UpdaterState>(
  UpdaterNotifier.new,
);
