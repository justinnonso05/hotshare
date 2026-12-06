import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/storage_resolver.dart';
import '../../../core/updater/update_service.dart';
import '../../../core/updater/updater_config.dart';
import '../../../core/utils/formatters.dart';
import '../../../state/transfer_queue_provider.dart';
import '../../../state/updater_provider.dart';
import '../../design_system/design_system.dart';

/// Watches [updaterProvider] and presents Ember Glass update dialogs and banners.
class UpdaterHost extends ConsumerStatefulWidget {
  final Widget child;
  const UpdaterHost({super.key, required this.child});

  @override
  ConsumerState<UpdaterHost> createState() => _UpdaterHostState();
}

class _UpdaterHostState extends ConsumerState<UpdaterHost> {
  UpdaterUiStatus? _lastDialogStatus;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(updaterProvider);

    // Notify updater when active transfers finish so deferred updates can prompt
    ref.listen<BatchQueueState>(transferQueueProvider, (prev, next) {
      if ((prev?.isActive ?? false) && !next.isActive) {
        ref.read(updaterProvider.notifier).notifyTransfersFinished();
      }
    });

    ref.listen<UpdaterState>(updaterProvider, (prev, next) {
      if (next.status == _lastDialogStatus) return;

      if (next.status == UpdaterUiStatus.available ||
          next.status == UpdaterUiStatus.downloading ||
          next.status == UpdaterUiStatus.needsUnknownSources ||
          next.status == UpdaterUiStatus.portableFallback ||
          next.status == UpdaterUiStatus.blockedByAntivirus ||
          next.status == UpdaterUiStatus.whatsNew ||
          (next.status == UpdaterUiStatus.error && next.errorMessage != null)) {
        final alreadyOpen = _lastDialogStatus == UpdaterUiStatus.available ||
            _lastDialogStatus == UpdaterUiStatus.downloading ||
            _lastDialogStatus == UpdaterUiStatus.needsUnknownSources ||
            _lastDialogStatus == UpdaterUiStatus.portableFallback ||
            _lastDialogStatus == UpdaterUiStatus.blockedByAntivirus ||
            _lastDialogStatus == UpdaterUiStatus.whatsNew ||
            _lastDialogStatus == UpdaterUiStatus.error;

        _lastDialogStatus = next.status;
        if (!alreadyOpen && mounted) {
          showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (_) => const _UpdaterModalDialog(),
          ).then((_) {
            _lastDialogStatus = null;
          });
        }
      } else {
        _lastDialogStatus = null;
      }
    });

    return Stack(
      children: [
        widget.child,
        if (state.status == UpdaterUiStatus.deferredForTransfer)
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            left: 16,
            right: 16,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: GlassSurface(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  borderRadius: BorderRadius.circular(16),
                  child: Row(
                    children: [
                      const Icon(Icons.system_update_rounded, color: HsColors.glowHot, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Update v${state.manifest?.version ?? ''} ready — will prompt when transfers finish',
                          style: HsText.caption.copyWith(color: HsColors.textPrimary),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _UpdaterModalDialog extends ConsumerWidget {
  const _UpdaterModalDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(updaterProvider);
    final notifier = ref.read(updaterProvider.notifier);

    if (state.status == UpdaterUiStatus.idle ||
        state.status == UpdaterUiStatus.upToDate ||
        state.status == UpdaterUiStatus.checking) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
      return const SizedBox.shrink();
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: GlassSurface(
          padding: const EdgeInsets.all(20),
          child: _buildBody(context, state, notifier),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    UpdaterState state,
    UpdaterNotifier notifier,
  ) {
    final manifest = state.manifest;

    switch (state.status) {
      case UpdaterUiStatus.available:
        if (manifest == null) return const SizedBox.shrink();
        final asset = Platform.isWindows ? manifest.windows : manifest.android;
        final isMandatory = manifest.isMandatoryFor(state.installedVersion);
        final sizeStr = asset != null && asset.size > 0
            ? ' (${formatBytes(asset.size)})'
            : '';

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _HeaderRow(
              icon: Icons.system_update_rounded,
              title: 'Update available',
              subtitle: 'HotShare v${manifest.version}$sizeStr',
              onClose: isMandatory
                  ? null
                  : () {
                      notifier.later();
                      Navigator.of(context).pop();
                    },
            ),
            const SizedBox(height: 16),
            const Divider(height: 1, color: HsColors.glassStroke),
            const SizedBox(height: 14),
            if (isMandatory)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  'This update is required to continue using HotShare.',
                  style: HsText.caption.copyWith(color: HsColors.glowHot),
                ),
              ),
            if (manifest.notes.isNotEmpty) ...[
              Text('What\'s new:', style: HsText.title.copyWith(fontSize: 13)),
              const SizedBox(height: 8),
              ...manifest.notes.map(
                (note) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('• ', style: TextStyle(color: HsColors.glowHot)),
                      Expanded(
                        child: Text(
                          note,
                          style: HsText.body.copyWith(
                            fontSize: 13.5,
                            color: HsColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            if (isMandatory)
              Row(
                children: [
                  Expanded(
                    child: GlassButton(
                      label: 'Quit',
                      variant: GlassButtonVariant.ghost,
                      height: 44,
                      fontSize: 14,
                      onPressed: () => exit(0),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GlassButton(
                      label: 'Update now',
                      variant: GlassButtonVariant.primary,
                      height: 44,
                      fontSize: 14,
                      onPressed: notifier.startDownloadAndInstall,
                    ),
                  ),
                ],
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  GlassButton(
                    label: 'Update now',
                    variant: GlassButtonVariant.primary,
                    height: 44,
                    fontSize: 14,
                    onPressed: notifier.startDownloadAndInstall,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: GlassButton(
                          label: 'Later',
                          variant: GlassButtonVariant.secondary,
                          height: 40,
                          fontSize: 13,
                          onPressed: () {
                            notifier.later();
                            Navigator.of(context).pop();
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: GlassButton(
                          label: 'Skip this version',
                          variant: GlassButtonVariant.ghost,
                          height: 40,
                          fontSize: 13,
                          onPressed: () async {
                            await notifier.skipThisVersion();
                            if (context.mounted) Navigator.of(context).pop();
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
          ],
        );

      case UpdaterUiStatus.downloading:
        final pct = (state.progress * 100).toInt();
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _HeaderRow(
              icon: Icons.downloading_rounded,
              title: 'Downloading update',
              subtitle: 'v${manifest?.version ?? ''} • $pct%',
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: state.totalBytes > 0 ? state.progress : null,
                minHeight: 8,
                backgroundColor: HsColors.glassFillStrong,
                valueColor: const AlwaysStoppedAnimation<Color>(HsColors.accentPrimary),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '${formatBytes(state.bytesDone)} of ${formatBytes(state.totalBytes)}',
              style: HsText.caption.copyWith(color: HsColors.textSecondary),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: GlassButton(
                label: 'Cancel',
                variant: GlassButtonVariant.ghost,
                height: 42,
                fontSize: 14,
                onPressed: () {
                  notifier.cancelDownload();
                  Navigator.of(context).pop();
                },
              ),
            ),
          ],
        );

      case UpdaterUiStatus.needsUnknownSources:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _HeaderRow(
              icon: Icons.security_update_good_rounded,
              title: 'Permission Required',
              subtitle: 'One-time Android setup',
              onClose: () {
                notifier.later();
                Navigator.of(context).pop();
              },
            ),
            const SizedBox(height: 16),
            Text(
              'To install updates directly, Android requires you to enable "Allow from this source" for HotShare in system settings. Once enabled, return to HotShare and installation will continue automatically.',
              style: HsText.body.copyWith(color: HsColors.textSecondary, height: 1.45),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: GlassButton(
                    label: 'Cancel',
                    variant: GlassButtonVariant.ghost,
                    height: 44,
                    fontSize: 14,
                    onPressed: () {
                      notifier.later();
                      Navigator.of(context).pop();
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: GlassButton(
                    label: 'Open Settings',
                    variant: GlassButtonVariant.primary,
                    height: 44,
                    fontSize: 14,
                    onPressed: () =>
                        UpdateService.instance.openAndroidUnknownSourcesSettings(),
                  ),
                ),
              ],
            ),
          ],
        );

      case UpdaterUiStatus.portableFallback:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _HeaderRow(
              icon: Icons.open_in_new_rounded,
              title: 'Portable Version Detected',
              subtitle: 'Manual update required',
              onClose: () {
                notifier.dismiss();
                Navigator.of(context).pop();
              },
            ),
            const SizedBox(height: 16),
            Text(
              'HotShare appears to be running from a portable folder rather than an installed copy. You can open the GitHub Releases page to download the latest zip or installer.',
              style: HsText.body.copyWith(color: HsColors.textSecondary, height: 1.45),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: GlassButton(
                    label: 'Close',
                    variant: GlassButtonVariant.ghost,
                    height: 44,
                    fontSize: 14,
                    onPressed: () {
                      notifier.dismiss();
                      Navigator.of(context).pop();
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: GlassButton(
                    label: 'Open Release Page',
                    variant: GlassButtonVariant.primary,
                    height: 44,
                    fontSize: 14,
                    onPressed: () async {
                      await Process.run('cmd', ['/c', 'start', UpdaterConfig.releasePageUrl]);
                      if (context.mounted) {
                        notifier.dismiss();
                        Navigator.of(context).pop();
                      }
                    },
                  ),
                ),
              ],
            ),
          ],
        );

      case UpdaterUiStatus.blockedByAntivirus:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _HeaderRow(
              icon: Icons.warning_amber_rounded,
              title: 'Installer was blocked',
              subtitle: 'Antivirus or Windows Defender lock',
              onClose: () {
                notifier.dismiss();
                Navigator.of(context).pop();
              },
            ),
            const SizedBox(height: 16),
            Text(
              'The downloaded installer is verified, but another program (such as antivirus software) blocked launching it automatically.',
              style: HsText.body.copyWith(color: HsColors.textSecondary, height: 1.45),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: GlassButton(
                    label: 'Close',
                    variant: GlassButtonVariant.ghost,
                    height: 44,
                    fontSize: 14,
                    onPressed: () {
                      notifier.dismiss();
                      Navigator.of(context).pop();
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: GlassButton(
                    label: 'Open Download Folder',
                    variant: GlassButtonVariant.primary,
                    height: 44,
                    fontSize: 14,
                    onPressed: () async {
                      if (state.downloadedPath != null) {
                        await StorageResolver.showInFileManager(state.downloadedPath!);
                      }
                      if (context.mounted) {
                        notifier.dismiss();
                        Navigator.of(context).pop();
                      }
                    },
                  ),
                ),
              ],
            ),
          ],
        );

      case UpdaterUiStatus.whatsNew:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _HeaderRow(
              icon: Icons.celebration_rounded,
              title: 'Updated to v${state.installedVersion}',
              subtitle: 'Build ${state.installedBuild}',
              onClose: () {
                notifier.dismiss();
                Navigator.of(context).pop();
              },
            ),
            const SizedBox(height: 16),
            if (manifest != null && manifest.notes.isNotEmpty) ...[
              ...manifest.notes.map(
                (n) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('• ', style: TextStyle(color: HsColors.glowHot)),
                      Expanded(
                        child: Text(n, style: HsText.body.copyWith(color: HsColors.textSecondary)),
                      ),
                    ],
                  ),
                ),
              ),
            ] else
              Text(
                'You are now running the latest version of HotShare.',
                style: HsText.body.copyWith(color: HsColors.textSecondary),
              ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: GlassButton(
                label: 'Got it',
                variant: GlassButtonVariant.primary,
                height: 44,
                fontSize: 14,
                onPressed: () {
                  notifier.dismiss();
                  Navigator.of(context).pop();
                },
              ),
            ),
          ],
        );

      case UpdaterUiStatus.error:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _HeaderRow(
              icon: Icons.error_outline_rounded,
              title: 'Update failed',
              subtitle: 'Please try again',
              isDanger: true,
              onClose: () {
                notifier.dismiss();
                Navigator.of(context).pop();
              },
            ),
            const SizedBox(height: 16),
            Text(
              state.errorMessage ?? 'An unexpected error occurred.',
              style: HsText.body.copyWith(color: HsColors.textSecondary),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: GlassButton(
                    label: 'Close',
                    variant: GlassButtonVariant.ghost,
                    height: 44,
                    fontSize: 14,
                    onPressed: () {
                      notifier.dismiss();
                      Navigator.of(context).pop();
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: GlassButton(
                    label: 'Retry',
                    variant: GlassButtonVariant.primary,
                    height: 44,
                    fontSize: 14,
                    onPressed: () {
                      if (manifest != null) {
                        notifier.startDownloadAndInstall();
                      } else {
                        notifier.checkForUpdates(manual: true);
                      }
                    },
                  ),
                ),
              ],
            ),
          ],
        );

      default:
        return const SizedBox.shrink();
    }
  }
}

class _HeaderRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onClose;
  final bool isDanger;

  const _HeaderRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onClose,
    this.isDanger = false,
  });

  @override
  Widget build(BuildContext context) {
    final accentColor = isDanger ? HsColors.danger : HsColors.glowHot;
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: (isDanger ? HsColors.danger : HsColors.glowMid).withAlpha(40),
            shape: BoxShape.circle,
            border: Border.all(
              color: (isDanger ? HsColors.danger : HsColors.glowMid).withAlpha(80),
            ),
          ),
          child: Icon(icon, color: accentColor, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: HsText.title.copyWith(fontSize: 16)),
              const SizedBox(height: 2),
              Text(subtitle, style: HsText.caption),
            ],
          ),
        ),
        if (onClose != null)
          IconButton(
            icon: const Icon(Icons.close_rounded, color: HsColors.textTertiary, size: 20),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: onClose,
          ),
      ],
    );
  }
}
