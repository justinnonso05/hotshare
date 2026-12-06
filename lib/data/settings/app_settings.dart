import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/platform/device_name_service.dart';

/// Application configuration and preferences.
class AppSettings {
  final String deviceName;
  final bool autoAcceptTrusted;
  final bool pauseReceiving;
  final String? saveRootWindows;
  final String androidSaveMode; // 'byType' or 'downloads'
  final String organiseBy; // 'none', 'type', 'date', 'device'
  final bool keepPartials;
  final int historyRetentionDays;
  final bool autoReconnect;
  final String theme; // 'dark', 'light', 'system'
  final bool reduceTransparency;
  final bool reduceMotion;
  final bool verifyIntegrity;
  final int chunkSizeKb;

  // Clipboard sync settings
  final bool clipboardSync;
  final bool hasSeenClipboardExplainer;
  final bool autoSendPcClips;
  final bool writeReceivedClipsToSystem;
  final int clipHistoryRetentionDays; // 1, 7, 30, -1 (forever), 0 (don't keep)
  final int clipMaxItems; // default 200
  final bool ignoreSensitiveClips;

  // In-app updater settings
  final bool autoCheckUpdates;
  final bool includeBetaUpdates;
  final int lastUpdateCheckMs;
  final int skippedUpdateBuild;
  final int lastSeenInstalledBuild;

  const AppSettings({
    this.deviceName = '',
    this.autoAcceptTrusted = true,
    this.pauseReceiving = false,
    this.saveRootWindows,
    this.androidSaveMode = 'byType',
    this.organiseBy = 'none',
    this.keepPartials = false,
    this.historyRetentionDays = 90,
    this.autoReconnect = true,
    this.theme = 'dark',
    this.reduceTransparency = false,
    this.reduceMotion = false,
    this.verifyIntegrity = true,
    this.chunkSizeKb = 256,
    this.clipboardSync = false,
    this.hasSeenClipboardExplainer = false,
    this.autoSendPcClips = true,
    this.writeReceivedClipsToSystem = false,
    this.clipHistoryRetentionDays = 7,
    this.clipMaxItems = 200,
    this.ignoreSensitiveClips = true,
    this.autoCheckUpdates = true,
    this.includeBetaUpdates = false,
    this.lastUpdateCheckMs = 0,
    this.skippedUpdateBuild = 0,
    this.lastSeenInstalledBuild = 0,
  });

  AppSettings copyWith({
    String? deviceName,
    bool? autoAcceptTrusted,
    bool? pauseReceiving,
    String? saveRootWindows,
    String? androidSaveMode,
    String? organiseBy,
    bool? keepPartials,
    int? historyRetentionDays,
    bool? autoReconnect,
    String? theme,
    bool? reduceTransparency,
    bool? reduceMotion,
    bool? verifyIntegrity,
    int? chunkSizeKb,
    bool? clipboardSync,
    bool? hasSeenClipboardExplainer,
    bool? autoSendPcClips,
    bool? writeReceivedClipsToSystem,
    int? clipHistoryRetentionDays,
    int? clipMaxItems,
    bool? ignoreSensitiveClips,
    bool? autoCheckUpdates,
    bool? includeBetaUpdates,
    int? lastUpdateCheckMs,
    int? skippedUpdateBuild,
    int? lastSeenInstalledBuild,
  }) {
    return AppSettings(
      deviceName: deviceName ?? this.deviceName,
      autoAcceptTrusted: autoAcceptTrusted ?? this.autoAcceptTrusted,
      pauseReceiving: pauseReceiving ?? this.pauseReceiving,
      saveRootWindows: saveRootWindows ?? this.saveRootWindows,
      androidSaveMode: androidSaveMode ?? this.androidSaveMode,
      organiseBy: organiseBy ?? this.organiseBy,
      keepPartials: keepPartials ?? this.keepPartials,
      historyRetentionDays: historyRetentionDays ?? this.historyRetentionDays,
      autoReconnect: autoReconnect ?? this.autoReconnect,
      theme: theme ?? this.theme,
      reduceTransparency: reduceTransparency ?? this.reduceTransparency,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      verifyIntegrity: verifyIntegrity ?? this.verifyIntegrity,
      chunkSizeKb: chunkSizeKb ?? this.chunkSizeKb,
      clipboardSync: clipboardSync ?? this.clipboardSync,
      hasSeenClipboardExplainer:
          hasSeenClipboardExplainer ?? this.hasSeenClipboardExplainer,
      autoSendPcClips: autoSendPcClips ?? this.autoSendPcClips,
      writeReceivedClipsToSystem:
          writeReceivedClipsToSystem ?? this.writeReceivedClipsToSystem,
      clipHistoryRetentionDays:
          clipHistoryRetentionDays ?? this.clipHistoryRetentionDays,
      clipMaxItems: clipMaxItems ?? this.clipMaxItems,
      ignoreSensitiveClips: ignoreSensitiveClips ?? this.ignoreSensitiveClips,
      autoCheckUpdates: autoCheckUpdates ?? this.autoCheckUpdates,
      includeBetaUpdates: includeBetaUpdates ?? this.includeBetaUpdates,
      lastUpdateCheckMs: lastUpdateCheckMs ?? this.lastUpdateCheckMs,
      skippedUpdateBuild: skippedUpdateBuild ?? this.skippedUpdateBuild,
      lastSeenInstalledBuild:
          lastSeenInstalledBuild ?? this.lastSeenInstalledBuild,
    );
  }
}

/// State notifier managing persisted settings with SharedPreferences.
class SettingsNotifier extends Notifier<AppSettings> {
  static const _keyPrefix = 'hotshare_pref_';

  @override
  AppSettings build() {
    _loadFromPrefs();
    return const AppSettings();
  }

  Future<void> _loadFromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final savedName = prefs.getString('${_keyPrefix}deviceName');
    String effectiveName;
    if (savedName == null || savedName.trim().isEmpty) {
      effectiveName = await DeviceNameService.detectDeviceName();
      await prefs.setString('${_keyPrefix}deviceName', effectiveName);
    } else {
      effectiveName = savedName;
    }

    state = AppSettings(
      deviceName: effectiveName,
      autoAcceptTrusted:
          prefs.getBool('${_keyPrefix}autoAcceptTrusted') ?? true,
      pauseReceiving: prefs.getBool('${_keyPrefix}pauseReceiving') ?? false,
      saveRootWindows: prefs.getString('${_keyPrefix}saveRootWindows'),
      androidSaveMode:
          prefs.getString('${_keyPrefix}androidSaveMode') ?? 'byType',
      organiseBy: prefs.getString('${_keyPrefix}organiseBy') ?? 'none',
      keepPartials: prefs.getBool('${_keyPrefix}keepPartials') ?? false,
      historyRetentionDays:
          prefs.getInt('${_keyPrefix}historyRetentionDays') ?? 90,
      autoReconnect: prefs.getBool('${_keyPrefix}autoReconnect') ?? true,
      theme: prefs.getString('${_keyPrefix}theme') ?? 'dark',
      reduceTransparency:
          prefs.getBool('${_keyPrefix}reduceTransparency') ?? false,
      reduceMotion: prefs.getBool('${_keyPrefix}reduceMotion') ?? false,
      verifyIntegrity: prefs.getBool('${_keyPrefix}verifyIntegrity') ?? true,
      chunkSizeKb: prefs.getInt('${_keyPrefix}chunkSizeKb') ?? 256,
      clipboardSync: prefs.getBool('${_keyPrefix}clipboardSync') ?? false,
      hasSeenClipboardExplainer:
          prefs.getBool('${_keyPrefix}hasSeenClipboardExplainer') ?? false,
      autoSendPcClips:
          prefs.getBool('${_keyPrefix}autoSendPcClips') ?? true,
      writeReceivedClipsToSystem:
          prefs.getBool('${_keyPrefix}writeReceivedClipsToSystem') ?? false,
      clipHistoryRetentionDays:
          prefs.getInt('${_keyPrefix}clipHistoryRetentionDays') ?? 7,
      clipMaxItems: prefs.getInt('${_keyPrefix}clipMaxItems') ?? 200,
      ignoreSensitiveClips:
          prefs.getBool('${_keyPrefix}ignoreSensitiveClips') ?? true,
      autoCheckUpdates:
          prefs.getBool('${_keyPrefix}autoCheckUpdates') ?? true,
      includeBetaUpdates:
          prefs.getBool('${_keyPrefix}includeBetaUpdates') ?? false,
      lastUpdateCheckMs:
          prefs.getInt('${_keyPrefix}lastUpdateCheckMs') ?? 0,
      skippedUpdateBuild:
          prefs.getInt('${_keyPrefix}skippedUpdateBuild') ?? 0,
      lastSeenInstalledBuild:
          prefs.getInt('${_keyPrefix}lastSeenInstalledBuild') ?? 0,
    );
  }

  Future<void> update(AppSettings Function(AppSettings current) updater) async {
    final updated = updater(state);
    state = updated;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('${_keyPrefix}deviceName', updated.deviceName);
    await prefs.setBool(
        '${_keyPrefix}autoAcceptTrusted', updated.autoAcceptTrusted);
    await prefs.setBool('${_keyPrefix}pauseReceiving', updated.pauseReceiving);
    if (updated.saveRootWindows != null) {
      await prefs.setString(
          '${_keyPrefix}saveRootWindows', updated.saveRootWindows!);
    }
    await prefs.setString(
        '${_keyPrefix}androidSaveMode', updated.androidSaveMode);
    await prefs.setString('${_keyPrefix}organiseBy', updated.organiseBy);
    await prefs.setBool('${_keyPrefix}keepPartials', updated.keepPartials);
    await prefs.setInt(
        '${_keyPrefix}historyRetentionDays', updated.historyRetentionDays);
    await prefs.setBool('${_keyPrefix}autoReconnect', updated.autoReconnect);
    await prefs.setString('${_keyPrefix}theme', updated.theme);
    await prefs.setBool(
        '${_keyPrefix}reduceTransparency', updated.reduceTransparency);
    await prefs.setBool('${_keyPrefix}reduceMotion', updated.reduceMotion);
    await prefs.setBool(
        '${_keyPrefix}verifyIntegrity', updated.verifyIntegrity);
    await prefs.setInt('${_keyPrefix}chunkSizeKb', updated.chunkSizeKb);
    await prefs.setBool(
        '${_keyPrefix}clipboardSync', updated.clipboardSync);
    await prefs.setBool('${_keyPrefix}hasSeenClipboardExplainer',
        updated.hasSeenClipboardExplainer);
    await prefs.setBool(
        '${_keyPrefix}autoSendPcClips', updated.autoSendPcClips);
    await prefs.setBool('${_keyPrefix}writeReceivedClipsToSystem',
        updated.writeReceivedClipsToSystem);
    await prefs.setInt('${_keyPrefix}clipHistoryRetentionDays',
        updated.clipHistoryRetentionDays);
    await prefs.setInt(
        '${_keyPrefix}clipMaxItems', updated.clipMaxItems);
    await prefs.setBool(
        '${_keyPrefix}ignoreSensitiveClips', updated.ignoreSensitiveClips);
    await prefs.setBool(
        '${_keyPrefix}autoCheckUpdates', updated.autoCheckUpdates);
    await prefs.setBool(
        '${_keyPrefix}includeBetaUpdates', updated.includeBetaUpdates);
    await prefs.setInt(
        '${_keyPrefix}lastUpdateCheckMs', updated.lastUpdateCheckMs);
    await prefs.setInt(
        '${_keyPrefix}skippedUpdateBuild', updated.skippedUpdateBuild);
    await prefs.setInt(
        '${_keyPrefix}lastSeenInstalledBuild', updated.lastSeenInstalledBuild);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);
