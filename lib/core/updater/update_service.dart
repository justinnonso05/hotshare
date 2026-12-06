import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../diagnostics/app_logger.dart';
import 'update_manifest.dart';
import 'updater_config.dart';

enum InstallOutcome {
  started,
  needsUnknownSourcesPermission,
  portableModeFallback,
  blockedByAntivirus,
  failed,
}

class UpdateService {
  static final UpdateService instance = UpdateService._();
  UpdateService._();

  static const _androidChannel = MethodChannel('com.hotshare.app/updater');

  Dio _createDio() {
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
      followRedirects: true,
      maxRedirects: 5,
    ));

    // Enforce HTTPS + pinned host on every redirect/request
    dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) {
        if (!UpdaterConfig.isAllowedUrl(options.uri.toString())) {
          handler.reject(DioException(
            requestOptions: options,
            error: 'Blocked non-pinned updater host: ${options.uri.host}',
            type: DioExceptionType.cancel,
          ));
          return;
        }
        handler.next(options);
      },
    ));
    return dio;
  }

  /// Fetches and verifies [version.json] (or [version-beta.json]) and its `.sig`.
  /// Returns null silently on network/timeout/verification failure.
  Future<UpdateManifest?> fetchVerifiedManifest({required bool beta}) async {
    final manifestUrl =
        beta ? UpdaterConfig.betaManifestUrl : UpdaterConfig.stableManifestUrl;
    final sigUrl = '$manifestUrl.sig';

    if (!UpdaterConfig.isAllowedUrl(manifestUrl) ||
        !UpdaterConfig.isAllowedUrl(sigUrl)) {
      return null;
    }

    final dio = _createDio();
    try {
      final manifestResp = await dio.get<List<int>>(
        manifestUrl,
        options: Options(responseType: ResponseType.bytes),
      );
      final sigResp = await dio.get<String>(
        sigUrl,
        options: Options(responseType: ResponseType.plain),
      );

      final manifestBytes = manifestResp.data;
      final sigStr = sigResp.data;
      if (manifestBytes == null || sigStr == null) return null;

      final valid = await UpdateManifest.verifySignature(
        manifestBytes: manifestBytes,
        signatureBase64: sigStr,
      );
      if (!valid) {
        AppLogger.instance.log('UPDATER', 'Manifest Ed25519 signature verification failed');
        return null;
      }

      final jsonMap = jsonDecode(utf8.decode(manifestBytes)) as Map<String, dynamic>;
      return UpdateManifest.fromJson(jsonMap);
    } catch (e) {
      AppLogger.instance.log('UPDATER', 'Manifest check skipped/failed: $e');
      return null;
    } finally {
      dio.close();
    }
  }

  /// Resolves the temp download directory for this platform.
  Future<Directory> _getDownloadDir() async {
    if (Platform.isWindows) {
      final tempRoot = Platform.environment['TEMP'] ??
          Platform.environment['TMP'] ??
          (await getTemporaryDirectory()).path;
      final dir = Directory('$tempRoot${Platform.pathSeparator}HotShare');
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    } else {
      final dir = await getTemporaryDirectory();
      final sub = Directory('${dir.path}${Platform.pathSeparator}hotshare_updates');
      if (!await sub.exists()) await sub.create(recursive: true);
      return sub;
    }
  }

  /// Cleans up any leftover downloaded installers from previous updates.
  Future<void> cleanupOldInstallers() async {
    try {
      final dir = await _getDownloadDir();
      if (!await dir.exists()) return;
      await for (final entity in dir.list()) {
        if (entity is File) {
          final name = entity.path.toLowerCase();
          if (name.endsWith('.apk') ||
              name.endsWith('.exe') ||
              name.endsWith('.part')) {
            await entity.delete();
          }
        }
      }
    } catch (_) {}
  }

  /// Checks free disk space where supported (returns true if sufficient or unknown).
  Future<bool> hasEnoughDiskSpace(int installerBytes) async {
    if (installerBytes <= 0) return true;
    final required = (installerBytes * 1.5).round();
    try {
      if (Platform.isWindows) {
        final tempDir = await _getDownloadDir();
        final drive = tempDir.path.substring(0, 2); // e.g. "C:"
        final res = await Process.run(
          'powershell',
          [
            '-NoProfile',
            '-Command',
            "(Get-PSDrive -Name '${drive[0]}').Free"
          ],
        );
        if (res.exitCode == 0) {
          final free = int.tryParse(res.stdout.toString().trim());
          if (free != null) return free >= required;
        }
      }
    } catch (_) {}
    return true;
  }

  /// Downloads [asset] with HTTP Range resume support and SHA-256 verification.
  Future<String> downloadAndVerify({
    required PlatformUpdateAsset asset,
    required String version,
    required CancelToken cancelToken,
    required void Function(int received, int total) onProgress,
  }) async {
    if (!UpdaterConfig.isAllowedUrl(asset.url)) {
      throw 'Blocked untrusted download host';
    }

    final dir = await _getDownloadDir();
    final fileName = Platform.isWindows
        ? 'hotshare-setup-$version.exe'
        : 'hotshare-$version.apk';
    final finalPath = '${dir.path}${Platform.pathSeparator}$fileName';
    final partPath = '$finalPath.part';

    final finalFile = File(finalPath);
    if (await finalFile.exists()) {
      final existingHash = await _computeSha256(finalFile);
      if (existingHash == asset.sha256) {
        onProgress(asset.size, asset.size);
        return finalPath;
      }
      await finalFile.delete();
    }

    int attempts = 0;
    while (attempts < 2) {
      attempts++;
      final partFile = File(partPath);
      int downloaded = await partFile.exists() ? await partFile.length() : 0;

      final dio = _createDio();
      dio.options.receiveTimeout = const Duration(minutes: 5);
      try {
        final headers = <String, dynamic>{};
        if (downloaded > 0) {
          headers['Range'] = 'bytes=$downloaded-';
        }

        final resp = await dio.get<ResponseBody>(
          asset.url,
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.stream,
            headers: headers,
            validateStatus: (s) => s != null && (s == 200 || s == 206),
          ),
        );

        final isPartial = resp.statusCode == 206;
        if (!isPartial && downloaded > 0) {
          downloaded = 0;
        }

        final sink = partFile.openWrite(
          mode: isPartial ? FileMode.append : FileMode.write,
        );

        try {
          final total = asset.size > 0
              ? asset.size
              : (int.tryParse(resp.headers.value('content-length') ?? '') ?? 0) +
                  downloaded;

          await for (final chunk in resp.data!.stream) {
            if (cancelToken.isCancelled) break;
            sink.add(chunk);
            downloaded += chunk.length;
            onProgress(downloaded, total);
          }
          await sink.flush();
        } finally {
          await sink.close();
        }

        if (cancelToken.isCancelled) {
          throw DioException(
            requestOptions: resp.requestOptions,
            type: DioExceptionType.cancel,
          );
        }

        // Verify SHA-256 before promoting .part -> final
        final actualHash = await _computeSha256(partFile);
        if (actualHash != asset.sha256) {
          await partFile.delete();
          throw 'Download was corrupted, try again';
        }

        await partFile.rename(finalPath);
        return finalPath;
      } catch (e) {
        if (cancelToken.isCancelled) rethrow;
        if (attempts >= 2) rethrow;
        await Future<void>.delayed(const Duration(seconds: 1));
      } finally {
        dio.close();
      }
    }

    throw 'Download failed';
  }

  Future<String> _computeSha256(File file) async {
    final digest = await crypto.sha256.bind(file.openRead()).first;
    return digest.toString().toLowerCase();
  }

  // ── Android Install ────────────────────────────────────────────────────────

  Future<bool> canAndroidInstallPackages() async {
    if (!Platform.isAndroid) return true;
    try {
      return (await _androidChannel.invokeMethod<bool>('canRequestPackageInstalls')) ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> openAndroidUnknownSourcesSettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _androidChannel.invokeMethod('openUnknownAppSourcesSettings');
    } catch (_) {}
  }

  Future<InstallOutcome> installAndroidApk(String apkPath) async {
    final allowed = await canAndroidInstallPackages();
    if (!allowed) {
      return InstallOutcome.needsUnknownSourcesPermission;
    }
    final res = await OpenFilex.open(apkPath);
    return res.type == ResultType.done
        ? InstallOutcome.started
        : InstallOutcome.failed;
  }

  /// Play Store in-app update fallback when built with `--dart-define=STORE=play`.
  Future<void> checkPlayStoreUpdate() async {
    if (!Platform.isAndroid) return;
    try {
      final info = await InAppUpdate.checkForUpdate();
      if (info.updateAvailability == UpdateAvailability.updateAvailable) {
        await InAppUpdate.performImmediateUpdate();
      }
    } catch (_) {}
  }

  // ── Windows Silent Install ─────────────────────────────────────────────────

  bool isWindowsInstalledCopy() {
    if (!Platform.isWindows) return false;
    final exeDir = File(Platform.resolvedExecutable).parent;
    final uninstaller = File('${exeDir.path}${Platform.pathSeparator}unins000.exe');
    return uninstaller.existsSync();
  }

  Future<InstallOutcome> installWindowsSetup({
    required String exePath,
    required Future<void> Function() onGracefulExit,
  }) async {
    if (!isWindowsInstalledCopy()) {
      return InstallOutcome.portableModeFallback;
    }

    try {
      await Process.start(
        exePath,
        const [
          '/VERYSILENT',
          '/SUPPRESSMSGBOXES',
          '/NORESTART',
          '/CLOSEAPPLICATIONS',
          '/RESTARTAPPLICATIONS',
        ],
        mode: ProcessStartMode.detached,
      );

      await onGracefulExit();
      return InstallOutcome.started;
    } on ProcessException catch (e) {
      AppLogger.instance.log('UPDATER', 'Windows installer launch blocked: $e');
      return InstallOutcome.blockedByAntivirus;
    } catch (e) {
      AppLogger.instance.log('UPDATER', 'Windows installer launch error: $e');
      return InstallOutcome.failed;
    }
  }
}
