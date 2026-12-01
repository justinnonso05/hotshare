import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/app_settings.dart';
import '../../state/engine_provider.dart';
import '../diagnostics/app_logger.dart';
import '../engine/engine_api.dart';
import '../engine/hotshare_engine.dart';

/// Provider that initializes and keeps [ClipboardService] synchronized with
/// settings and engine events.
final clipboardServiceProvider = Provider<ClipboardService>((ref) {
  final service = ClipboardService.instance;
  service._bindRef(ref);
  ref.onDispose(service.dispose);
  return service;
});

/// Service managing system clipboard monitoring, loop prevention,
/// and bidirectional synchronization between OS clipboard and HotShare engine.
class ClipboardService {
  static final ClipboardService instance = ClipboardService._();

  ClipboardService._();

  static const _channel = MethodChannel('com.hotshare.app/clipboard');

  final Set<String> _ignoreNextChangeHashes = {};
  String? _lastObservedHash;
  Timer? _pollingTimer;
  HotShareEngine? _engine;
  AppSettings? _settings;

  bool _initialized = false;

  void _bindRef(Ref ref) {
    _engine = ref.read(engineProvider);
    _settings = ref.read(settingsProvider);

    if (!_initialized) {
      _initialized = true;
      if (Platform.isAndroid) {
        _initAndroidChannel();
      }
    }

    // Watch settings changes (safe inside Provider)
    ref.listen<AppSettings>(settingsProvider, (prev, next) {
      _settings = next;
      _applySettings();
    });

    // Listen for incoming clips from engine (safe inside Provider)
    ref.listen<AsyncValue<EngineEvent>>(engineEventsStreamProvider, (_, next) {
      final event = next.valueOrNull;
      if (event is ClipReceivedEvent) {
        _handleIncomingClip(event);
      }
    });

    _applySettings();
  }

  void _initAndroidChannel() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSendClipboardAction' || call.method == 'onTextShared') {
        final text = call.arguments as String?;
        if (text != null && text.trim().isNotEmpty) {
          await handleManualSend(text);
        } else {
          await checkAndSendCurrentClipboard();
        }
      }
    });
  }

  void _applySettings() {
    final settings = _settings;
    if (settings == null) return;

    if (!settings.clipboardSync) {
      _stopListening();
      return;
    }

    if (Platform.isWindows && settings.autoSendPcClips) {
      _startWindowsListener();
    } else {
      _stopListening();
    }
  }

  void _startWindowsListener() {
    _pollingTimer?.cancel();
    // Debounce timer checking clipboard changes every 300ms
    _pollingTimer = Timer.periodic(const Duration(milliseconds: 300), (_) async {
      await _checkWindowsClipboard();
    });
  }

  void _stopListening() {
    _pollingTimer?.cancel();
    _pollingTimer = null;
  }

  Future<void> _checkWindowsClipboard() async {
    final settings = _settings;
    if (settings == null || !settings.clipboardSync || !settings.autoSendPcClips) {
      return;
    }

    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text;
      if (text == null || text.trim().isEmpty) return;

      // Check max size (1 MB)
      final bytes = utf8.encode(text);
      if (bytes.length > 1024 * 1024) return;

      final hash = crypto.sha256.convert(bytes).toString();

      // Loop prevention: check ignore set
      if (_ignoreNextChangeHashes.contains(hash)) return;

      // Check if unchanged
      if (hash == _lastObservedHash) return;

      _lastObservedHash = hash;

      // Sensitive content check
      if (settings.ignoreSensitiveClips && _isLikelySensitive(text)) {
        AppLogger.instance.log('CLIPBOARD', 'Skipping clip: sensitive format detected');
        return;
      }

      AppLogger.instance.log('CLIPBOARD', 'Detected local Windows copy (${bytes.length} bytes)');
      _engine?.send(SendClipCommand(text: text));
    } catch (_) {}
  }

  /// Called when the app returns to foreground (on Android or Windows).
  Future<void> onAppResumed() async {
    final settings = _settings;
    if (settings == null || !settings.clipboardSync) return;

    // On Android 10+, clipboard access requires window focus which settles
    // briefly after the lifecycle resumed callback.
    if (Platform.isAndroid) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }

    await checkAndSendCurrentClipboard();
  }

  /// Manually reads the current clipboard and pushes it to HotShare.
  Future<void> checkAndSendCurrentClipboard() async {
    final settings = _settings;
    if (settings == null || !settings.clipboardSync) return;

    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text;
      if (text == null || text.trim().isEmpty) return;

      final bytes = utf8.encode(text);
      if (bytes.length > 1024 * 1024) {
        AppLogger.instance.log('CLIPBOARD', 'Clip exceeds 1 MB limit');
        return;
      }

      final hash = crypto.sha256.convert(bytes).toString();
      if (_ignoreNextChangeHashes.contains(hash)) return;
      if (hash == _lastObservedHash) return;

      _lastObservedHash = hash;

      if (settings.ignoreSensitiveClips && _isLikelySensitive(text)) {
        AppLogger.instance.log('CLIPBOARD', 'Ignored sensitive clip');
        return;
      }

      AppLogger.instance.log('CLIPBOARD', 'Sending foreground clip (${bytes.length} bytes)');
      _engine?.send(SendClipCommand(text: text));
    } catch (e) {
      AppLogger.instance.log('CLIPBOARD', 'Failed to read clipboard on resume: $e');
    }
  }

  /// Manually sends a specific text (e.g. from share sheet or notification action).
  Future<void> handleManualSend(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final bytes = utf8.encode(text);
    if (bytes.length > 1024 * 1024) return;

    final hash = crypto.sha256.convert(bytes).toString();
    _lastObservedHash = hash;

    AppLogger.instance.log('CLIPBOARD', 'Sending manual clip (${bytes.length} bytes)');
    _engine?.send(SendClipCommand(text: text));
  }

  /// Copies an existing clip to the system clipboard while preventing loops.
  Future<bool> copyToSystemClipboard(String text, {String? contentHash}) async {
    final hash = contentHash ?? crypto.sha256.convert(utf8.encode(text)).toString();

    // 1. Record hash in in-memory ignore set with 3-second expiry
    _ignoreNextChangeHashes.add(hash);
    _lastObservedHash = hash;
    _engine?.ignoreNextChangeHash(hash);

    Timer(const Duration(seconds: 3), () {
      _ignoreNextChangeHashes.remove(hash);
    });

    // 2. Write to OS clipboard
    try {
      await Clipboard.setData(ClipboardData(text: text));
      return true;
    } catch (e) {
      AppLogger.instance.log('CLIPBOARD', 'Failed to write to system clipboard: $e');
      return false;
    }
  }

  /// Handles received clip: optionally writes to system clipboard if enabled.
  Future<void> _handleIncomingClip(ClipReceivedEvent event) async {
    final settings = _settings;
    if (settings == null) return;

    if (settings.writeReceivedClipsToSystem) {
      await copyToSystemClipboard(event.text, contentHash: event.contentHash);
      AppLogger.instance.log('CLIPBOARD', 'Wrote incoming clip to system clipboard');
    }
  }

  /// Basic heuristic for sensitive content (password managers, tokens, keys).
  bool _isLikelySensitive(String text) {
    if (text.length > 512) return false;
    final lower = text.toLowerCase();
    if (lower.startsWith('password:') ||
        lower.startsWith('pin:') ||
        lower.startsWith('totp:') ||
        lower.startsWith('otp:')) {
      return true;
    }
    return false;
  }

  void dispose() {
    _stopListening();
  }
}
