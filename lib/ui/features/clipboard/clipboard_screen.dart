import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/clipboard/clipboard_service.dart';
import '../../../data/db/app_database.dart';
import '../../../data/settings/app_settings.dart';
import '../../../state/engine_provider.dart';
import '../../design_system/design_system.dart';
import 'widgets/clip_row_item.dart';
import 'widgets/clipboard_modals.dart';

/// Screen displaying synchronized clipboard history, search filters,
/// and live synchronization status.
class ClipboardScreen extends ConsumerStatefulWidget {
  const ClipboardScreen({super.key});

  @override
  ConsumerState<ClipboardScreen> createState() => _ClipboardScreenState();
}

class _ClipboardScreenState extends ConsumerState<ClipboardScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _showExplainerDialog(BuildContext context) {
    return ClipboardExplainerModal.show(
      context,
      onConfirm: () {
        ref.read(settingsProvider.notifier).update((s) => s.copyWith(
              clipboardSync: true,
              hasSeenClipboardExplainer: true,
            ));
      },
    );
  }

  Future<void> _showClearHistoryDialog(BuildContext context) {
    return ClearClipboardHistoryModal.show(
      context,
      onConfirm: () async {
        final db = ref.read(databaseProvider);
        await db.clearAllClips();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Clipboard history cleared')),
          );
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final connState = ref.watch(peerConnectionProvider);
    final clipsAsync = ref.watch(clipHistoryStreamProvider);
    final pairedDevicesAsync = ref.watch(pairedDevicesStreamProvider);

    final deviceMap = <String, String>{};
    for (final dev in pairedDevicesAsync.valueOrNull ?? <Device>[]) {
      deviceMap[dev.id] = dev.name;
    }

    final localName = settings.deviceName.isNotEmpty
        ? settings.deviceName
        : (Platform.isWindows ? 'This PC' : 'This Phone');

    final peerDefaultName = Platform.isWindows ? 'Phone' : 'PC';
    final activePeerName = connState.peerName.isNotEmpty ? connState.peerName : peerDefaultName;

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Header Bar ─────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
            child: Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Clipboard', style: HsText.display),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: settings.clipboardSync
                                ? HsColors.success
                                : HsColors.textTertiary,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          settings.clipboardSync
                              ? (connState.isConnected ? 'Sync active • Connected' : 'Sync active • Waiting for peer')
                              : 'Sync off',
                          style: HsText.caption.copyWith(color: HsColors.textSecondary),
                        ),
                      ],
                    ),
                  ],
                ),
                const Spacer(),

                // Android quick Send Clipboard button
                if (Platform.isAndroid && settings.clipboardSync)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: IconButton(
                      icon: const Icon(Icons.send_to_mobile_rounded, color: HsColors.accentPrimary),
                      tooltip: 'Send current clipboard now',
                      onPressed: () async {
                        await ClipboardService.instance.checkAndSendCurrentClipboard();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Checking clipboard to send...'),
                              duration: Duration(seconds: 1),
                            ),
                          );
                        }
                      },
                    ),
                  ),

                // Clear history action
                IconButton(
                  icon: const Icon(Icons.delete_sweep_outlined, color: HsColors.textSecondary),
                  tooltip: 'Clear history',
                  onPressed: () => _showClearHistoryDialog(context),
                ),
              ],
            ),
          ),

          // ── Turn-On Sync Info Banner (if off) ──────────────────────────
          if (!settings.clipboardSync)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: HsColors.accentPrimary.withAlpha(20),
                borderRadius: BorderRadius.circular(HsColors.radiusCard),
                border: Border.all(color: HsColors.accentPrimary.withAlpha(80), width: 0.8),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded, color: HsColors.accentPrimary, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Clipboard sync is currently turned off.',
                      style: HsText.caption.copyWith(color: HsColors.textPrimary),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      if (!settings.hasSeenClipboardExplainer) {
                        _showExplainerDialog(context);
                      } else {
                        ref.read(settingsProvider.notifier).update((s) => s.copyWith(clipboardSync: true));
                      }
                    },
                    child: const Text('Turn On', style: TextStyle(color: HsColors.accentPrimary, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),

          // ── Search Bar ─────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (val) => setState(() => _searchQuery = val.trim()),
              style: HsText.body,
              decoration: InputDecoration(
                hintText: 'Search clipboard...',
                hintStyle: HsText.body.copyWith(color: HsColors.textTertiary),
                prefixIcon: const Icon(Icons.search_rounded, color: HsColors.textTertiary, size: 20),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18, color: HsColors.textTertiary),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
                filled: true,
                fillColor: HsColors.glassFill,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(HsColors.radiusSmall),
                  borderSide: const BorderSide(color: HsColors.glassStroke, width: 0.8),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(HsColors.radiusSmall),
                  borderSide: const BorderSide(color: HsColors.glassStroke, width: 0.8),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(HsColors.radiusSmall),
                  borderSide: const BorderSide(color: HsColors.accentPrimary, width: 1.2),
                ),
              ),
            ),
          ),

          // ── Clips List View ────────────────────────────────────────────
          Expanded(
            child: clipsAsync.when(
              loading: () => const Center(
                child: CircularProgressIndicator(color: HsColors.accentPrimary),
              ),
              error: (err, _) => Center(
                child: Text('Error loading clipboard history: $err', style: HsText.body),
              ),
              data: (clips) {
                var filtered = clips;
                if (_searchQuery.isNotEmpty) {
                  final q = _searchQuery.toLowerCase();
                  filtered = filtered.where((c) =>
                      c.textContent.toLowerCase().contains(q) ||
                      c.preview.toLowerCase().contains(q)).toList();
                }

                if (filtered.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.content_paste_off_rounded,
                            size: 48,
                            color: HsColors.textTertiary.withAlpha(120),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _searchQuery.isNotEmpty
                                ? 'No clips match "$_searchQuery"'
                                : 'Nothing copied yet. Turn on clipboard sync and copy something on your PC.',
                            style: HsText.body.copyWith(
                              color: HsColors.textSecondary,
                              height: 1.4,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.only(top: 4, bottom: 90),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final clip = filtered[index];

                    String sourceName;
                    String targetName;

                    if (clip.direction == 'outgoing') {
                      sourceName = localName;
                      targetName = clip.targetDeviceId != null && deviceMap.containsKey(clip.targetDeviceId)
                          ? deviceMap[clip.targetDeviceId]!
                          : activePeerName;
                    } else {
                      sourceName = deviceMap.containsKey(clip.sourceDeviceId)
                          ? deviceMap[clip.sourceDeviceId]!
                          : activePeerName;
                      targetName = localName;
                    }

                    return ClipRowItem(
                      key: ValueKey(clip.id),
                      clip: clip,
                      sourceDeviceName: sourceName,
                      targetDeviceName: targetName,
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
