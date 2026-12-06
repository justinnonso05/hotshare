import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/engine/engine_api.dart';
import '../../../core/net/lan_discovery_service.dart';
import '../../../core/platform/share_target_service.dart';
import '../../../core/updater/updater_config.dart';
import '../../../data/settings/app_settings.dart';
import '../../../state/engine_provider.dart';
import '../../../state/updater_provider.dart';
import '../../../ui/design_system/design_system.dart';
import '../clipboard/widgets/clipboard_modals.dart';

/// Settings screen for configuring device name, storage routing, and app behavior.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late final TextEditingController _nameController;
  bool _isEditingName = false;
  bool _sendToEnabled = false;
  bool _contextMenuEnabled = false;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(settingsProvider);
    _nameController = TextEditingController(text: settings.deviceName);
    if (Platform.isWindows) {
      _sendToEnabled = ShareTargetService.instance.isWindowsSendToEnabled();
      ShareTargetService.instance.isWindowsContextMenuEnabled().then((val) {
        if (mounted) setState(() => _contextMenuEnabled = val);
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final engine = ref.watch(engineProvider);

    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(left: 24, right: 24, bottom: 120),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Header ───────────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.only(top: 24, bottom: 20),
              child: Text('Settings', style: HsText.display),
            ),

            // ── Device Identity Section ───────────────────────────────────────
            _SectionHeader(title: 'Device Identity'),
            GlassSurface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Device Name', style: HsText.title.copyWith(fontSize: 14)),
                  const SizedBox(height: 4),
                  Text(
                    'Shown to nearby devices during discovery and file transfer.',
                    style: HsText.caption,
                  ),
                  const SizedBox(height: 12),
                  if (!_isEditingName)
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: HsColors.glassFillStrong,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: HsColors.glassStroke),
                          ),
                          child: Icon(
                            Platform.isWindows
                                ? Icons.laptop_windows_rounded
                                : Icons.phone_android_rounded,
                            size: 20,
                            color: HsColors.glowHot,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                settings.deviceName.isEmpty
                                    ? (Platform.isWindows ? 'Justin-PC' : 'My Phone')
                                    : settings.deviceName,
                                style: HsText.title.copyWith(fontSize: 16),
                              ),
                              Text('Active device name', style: HsText.caption),
                            ],
                          ),
                        ),
                        GlassButton(
                          label: 'Edit',
                          icon: Icons.edit_rounded,
                          height: 38,
                          fontSize: 13,
                          variant: GlassButtonVariant.secondary,
                          onPressed: () {
                            _nameController.text = settings.deviceName.isEmpty
                                ? (Platform.isWindows ? 'Justin-PC' : 'My Phone')
                                : settings.deviceName;
                            setState(() => _isEditingName = true);
                          },
                        ),
                      ],
                    )
                  else
                    Row(
                      children: [
                        Expanded(
                          child: GlassTextField(
                            controller: _nameController,
                            hint: Platform.isWindows ? 'Justin-PC' : 'My Phone',
                            prefixIcon: Platform.isWindows
                                ? Icons.laptop_windows_rounded
                                : Icons.phone_android_rounded,
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Save',
                          icon: const Icon(Icons.check_circle_rounded, color: HsColors.glowHot, size: 28),
                          onPressed: () {
                            final name = _nameController.text.trim();
                            ref.read(settingsProvider.notifier).update(
                                  (s) => s.copyWith(deviceName: name),
                                );
                            ref.read(engineProvider).setLocalDeviceName(name);
                            LanDiscoveryService.instance.updateIdentity(deviceName: name);
                            setState(() => _isEditingName = false);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Device name updated')),
                            );
                          },
                        ),
                        IconButton(
                          tooltip: 'Cancel',
                          icon: const Icon(Icons.cancel_outlined, color: HsColors.textTertiary, size: 26),
                          onPressed: () {
                            setState(() => _isEditingName = false);
                          },
                        ),
                      ],
                    ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // ── Transfer Rules ───────────────────────────────────────────────
            _SectionHeader(title: 'Transfer Rules'),
            GlassSurface(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Auto-Accept Paired Devices', style: HsText.title.copyWith(fontSize: 14)),
                    subtitle: Text('Instantly receive transfers from trusted devices', style: HsText.caption),
                    value: settings.autoAcceptTrusted,
                    onChanged: (val) {
                      ref.read(settingsProvider.notifier).update(
                            (s) => s.copyWith(autoAcceptTrusted: val),
                          );
                      engine.setAutoAccept(val);
                    },
                  ),
                  const Divider(height: 1, color: HsColors.glassStroke),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Pause Receiving', style: HsText.title.copyWith(fontSize: 14)),
                    subtitle: Text('Silently decline incoming file transfers', style: HsText.caption),
                    value: settings.pauseReceiving,
                    onChanged: (val) {
                      ref.read(settingsProvider.notifier).update(
                            (s) => s.copyWith(pauseReceiving: val),
                          );
                      engine.setPauseReceiving(val);
                    },
                  ),
                  const Divider(height: 1, color: HsColors.glassStroke),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Auto-Reconnect Link', style: HsText.title.copyWith(fontSize: 14)),
                    subtitle: Text('Re-establish socket connection when link is interrupted', style: HsText.caption),
                    value: settings.autoReconnect,
                    onChanged: (val) {
                      ref.read(settingsProvider.notifier).update(
                            (s) => s.copyWith(autoReconnect: val),
                          );
                      engine.send(SetAutoReconnectCommand(val));
                    },
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // ── Storage Section ───────────────────────────────────────────────
            _SectionHeader(title: 'Storage & Destination'),
            GlassSurface(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.folder_special_rounded, color: HsColors.glowHot),
                title: Text('Download Location', style: HsText.title.copyWith(fontSize: 14)),
                subtitle: Text(
                  Platform.isAndroid
                      ? 'Internal Storage > Download > HotShare'
                      : 'Downloads\\HotShare',
                  style: HsText.caption,
                ),
              ),
            ),

            const SizedBox(height: 24),

            if (Platform.isWindows) ...[
              const SizedBox(height: 24),
              _SectionHeader(title: 'Windows Explorer & Shortcuts'),
              GlassSurface(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Column(
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text("Add to 'Send To' Menu", style: HsText.title.copyWith(fontSize: 14)),
                      subtitle: Text("Right-click file > Send to > HotShare", style: HsText.caption),
                      value: _sendToEnabled,
                      onChanged: (val) async {
                        final ok = await ShareTargetService.instance.setWindowsSendToEnabled(val);
                        if (ok && mounted) {
                          setState(() => _sendToEnabled = val);
                        }
                      },
                    ),
                    const Divider(height: 1, color: HsColors.glassStroke),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text("Add to Right-Click Menu", style: HsText.title.copyWith(fontSize: 14)),
                      subtitle: Text("Show 'Send with HotShare' directly in Explorer context menu", style: HsText.caption),
                      value: _contextMenuEnabled,
                      onChanged: (val) async {
                        final ok = await ShareTargetService.instance.setWindowsContextMenuEnabled(val);
                        if (ok && mounted) {
                          setState(() => _contextMenuEnabled = val);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 24),

            // ── Clipboard Sync ───────────────────────────────────────────────
            _SectionHeader(title: 'Clipboard Sync'),
            GlassSurface(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Enable Clipboard Sync', style: HsText.title.copyWith(fontSize: 14)),
                    subtitle: Text('Seamlessly share copied text across paired devices', style: HsText.caption),
                    value: settings.clipboardSync,
                    onChanged: (val) async {
                      if (val && !settings.hasSeenClipboardExplainer) {
                        _showClipboardExplainer(context);
                      } else {
                        ref.read(settingsProvider.notifier).update((s) => s.copyWith(clipboardSync: val));
                      }
                    },
                  ),
                  if (settings.clipboardSync) ...[
                    if (Platform.isWindows) ...[
                      const Divider(height: 1, color: HsColors.glassStroke),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('Auto-Send PC Copies', style: HsText.title.copyWith(fontSize: 14)),
                        subtitle: Text('Automatically send text copied on this PC', style: HsText.caption),
                        value: settings.autoSendPcClips,
                        onChanged: (val) {
                          ref.read(settingsProvider.notifier).update((s) => s.copyWith(autoSendPcClips: val));
                        },
                      ),
                    ],
                    const Divider(height: 1, color: HsColors.glassStroke),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Write Received to Clipboard', style: HsText.title.copyWith(fontSize: 14)),
                      subtitle: Text("Automatically set this device's clipboard on receive", style: HsText.caption),
                      value: settings.writeReceivedClipsToSystem,
                      onChanged: (val) {
                        ref.read(settingsProvider.notifier).update((s) => s.copyWith(writeReceivedClipsToSystem: val));
                      },
                    ),
                    const Divider(height: 1, color: HsColors.glassStroke),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Ignore Sensitive Content', style: HsText.title.copyWith(fontSize: 14)),
                      subtitle: Text('Skip passwords, TOTP tokens, and sensitive items', style: HsText.caption),
                      value: settings.ignoreSensitiveClips,
                      onChanged: (val) {
                        ref.read(settingsProvider.notifier).update((s) => s.copyWith(ignoreSensitiveClips: val));
                      },
                    ),
                    const Divider(height: 1, color: HsColors.glassStroke),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Keep History', style: HsText.title.copyWith(fontSize: 14)),
                              Text('Retention period for unpinned clips', style: HsText.caption),
                            ],
                          ),
                          DropdownButton<int>(
                            value: settings.clipHistoryRetentionDays,
                            dropdownColor: HsColors.bgRaised,
                            underline: const SizedBox.shrink(),
                            items: const [
                              DropdownMenuItem(value: 1, child: Text('1 day')),
                              DropdownMenuItem(value: 7, child: Text('7 days')),
                              DropdownMenuItem(value: 30, child: Text('30 days')),
                              DropdownMenuItem(value: -1, child: Text('Forever')),
                              DropdownMenuItem(value: 0, child: Text("Don't keep")),
                            ],
                            onChanged: (val) {
                              if (val != null) {
                                ref.read(settingsProvider.notifier).update((s) => s.copyWith(clipHistoryRetentionDays: val));
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1, color: HsColors.glassStroke),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Max History Items', style: HsText.title.copyWith(fontSize: 14)),
                              Text('Maximum unpinned clips to store', style: HsText.caption),
                            ],
                          ),
                          DropdownButton<int>(
                            value: settings.clipMaxItems,
                            dropdownColor: HsColors.bgRaised,
                            underline: const SizedBox.shrink(),
                            items: const [
                              DropdownMenuItem(value: 50, child: Text('50 items')),
                              DropdownMenuItem(value: 100, child: Text('100 items')),
                              DropdownMenuItem(value: 200, child: Text('200 items')),
                              DropdownMenuItem(value: 500, child: Text('500 items')),
                            ],
                            onChanged: (val) {
                              if (val != null) {
                                ref.read(settingsProvider.notifier).update((s) => s.copyWith(clipMaxItems: val));
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1, color: HsColors.glassStroke),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Clear Clipboard History', style: HsText.title.copyWith(fontSize: 14)),
                          GlassButton(
                            label: 'Clear',
                            height: 34,
                            fontSize: 12,
                            variant: GlassButtonVariant.danger,
                            onPressed: () => _showClearClipsConfirmDialog(context),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 24),

            // ── Maintenance ──────────────────────────────────────────────────
            _SectionHeader(title: 'Maintenance'),
            GlassSurface(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Clear Transfer History', style: HsText.title.copyWith(fontSize: 14)),
                        const SizedBox(height: 2),
                        Text('Delete all transfer logs and history records', style: HsText.caption),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  GlassButton(
                    label: 'Clear',
                    height: 38,
                    fontSize: 13,
                    variant: GlassButtonVariant.danger,
                    onPressed: () => _showPurgeConfirmDialog(context),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // ── About & Updates ──────────────────────────────────────────────
            _SectionHeader(title: 'About & Updates'),
            Builder(
              builder: (context) {
                final updater = ref.watch(updaterProvider);
                final isChecking = updater.status == UpdaterUiStatus.checking;

                String lastCheckedLabel = 'Never';
                if (settings.lastUpdateCheckMs > 0) {
                  final diff = DateTime.now().difference(
                    DateTime.fromMillisecondsSinceEpoch(settings.lastUpdateCheckMs),
                  );
                  if (diff.inMinutes < 1) {
                    lastCheckedLabel = 'Just now';
                  } else if (diff.inMinutes < 60) {
                    lastCheckedLabel = '${diff.inMinutes}m ago';
                  } else if (diff.inHours < 24) {
                    lastCheckedLabel = '${diff.inHours}h ago';
                  } else {
                    lastCheckedLabel = '${diff.inDays}d ago';
                  }
                }

                return GlassSurface(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Version ${updater.installedVersion} (Build ${updater.installedBuild})',
                                    style: HsText.title.copyWith(fontSize: 14),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    updater.status == UpdaterUiStatus.upToDate
                                        ? 'You are on the latest version • Checked $lastCheckedLabel'
                                        : 'Last checked: $lastCheckedLabel',
                                    style: HsText.caption,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            if (!UpdaterConfig.isStoreBuild || Platform.isAndroid)
                              GlassButton(
                                label: isChecking ? 'Checking...' : 'Check for updates',
                                isLoading: isChecking,
                                height: 36,
                                fontSize: 12,
                                variant: GlassButtonVariant.secondary,
                                onPressed: isChecking
                                    ? null
                                    : () => ref
                                        .read(updaterProvider.notifier)
                                        .checkForUpdates(manual: true),
                              ),
                          ],
                        ),
                      ),
                      if (!UpdaterConfig.isStoreBuild) ...[
                        const Divider(height: 1, color: HsColors.glassStroke),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Check for updates automatically',
                            style: HsText.title.copyWith(fontSize: 14),
                          ),
                          subtitle: Text(
                            'Check on launch every 24 hours',
                            style: HsText.caption,
                          ),
                          value: settings.autoCheckUpdates,
                          onChanged: (val) {
                            ref
                                .read(settingsProvider.notifier)
                                .update((s) => s.copyWith(autoCheckUpdates: val));
                          },
                        ),
                        const Divider(height: 1, color: HsColors.glassStroke),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Include beta releases',
                            style: HsText.title.copyWith(fontSize: 14),
                          ),
                          subtitle: Text(
                            'Receive early preview builds before stable release',
                            style: HsText.caption,
                          ),
                          value: settings.includeBetaUpdates,
                          onChanged: (val) {
                            ref
                                .read(settingsProvider.notifier)
                                .update((s) => s.copyWith(includeBetaUpdates: val));
                          },
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),

            const SizedBox(height: 32),

            // ── App Info ──────────────────────────────────────────────────────
            Center(
              child: Column(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.asset(
                      'assets/icon/icon_rounded_512.png',
                      width: 52,
                      height: 52,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'HotShare P2P • v${ref.watch(updaterProvider).installedVersion}',
                    style: HsText.caption,
                  ),
                  const SizedBox(height: 4),
                  Text('Zero-Cloud Local Wi-Fi Direct Transfer', style: HsText.micro),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showPurgeConfirmDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: GlassSurface(
              padding: const EdgeInsets.all(22),
            borderRadius: BorderRadius.circular(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Clear Transfer History?', style: HsText.headline),
                const SizedBox(height: 12),
                Text(
                  'This will permanently delete all transfer records from your history. Your downloaded files on disk will not be deleted.',
                  style: HsText.body.copyWith(color: HsColors.textSecondary),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: GlassButton(
                        label: 'Cancel',
                        variant: GlassButtonVariant.ghost,
                        height: 42,
                        fontSize: 14,
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: GlassButton(
                        label: 'Clear All',
                        variant: GlassButtonVariant.danger,
                        height: 42,
                        fontSize: 14,
                        onPressed: () async {
                          Navigator.of(ctx).pop();
                          final db = ref.read(databaseProvider);
                          final count = await db.clearAllTransfers();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Cleared $count transfer records')),
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
            ),
          ),
        );
      },
    );
  }

  void _showClipboardExplainer(BuildContext context) {
    ClipboardExplainerModal.show(
      context,
      onConfirm: () {
        ref.read(settingsProvider.notifier).update((s) => s.copyWith(
              clipboardSync: true,
              hasSeenClipboardExplainer: true,
            ));
      },
    );
  }

  void _showClearClipsConfirmDialog(BuildContext context) {
    ClearClipboardHistoryModal.show(
      context,
      onConfirm: () async {
        final db = ref.read(databaseProvider);
        final count = await db.clearAllClips();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Cleared $count clipboard items')),
          );
        }
      },
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title.toUpperCase(),
        style: HsText.micro.copyWith(
          letterSpacing: 1.2,
          fontWeight: FontWeight.bold,
          color: HsColors.textTertiary,
        ),
      ),
    );
  }
}
