import 'package:flutter/material.dart';

import '../../../design_system/design_system.dart';

/// Shared Ember Glass modals for Clipboard Sync, matching [ConnectionGuideModal].
class ClipboardExplainerModal extends StatelessWidget {
  final VoidCallback onConfirm;

  const ClipboardExplainerModal({
    super.key,
    required this.onConfirm,
  });

  static Future<void> show(BuildContext context, {required VoidCallback onConfirm}) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => ClipboardExplainerModal(onConfirm: onConfirm),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: GlassSurface(
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: HsColors.glowMid.withAlpha(40),
                        shape: BoxShape.circle,
                        border: Border.all(color: HsColors.glowMid.withAlpha(80)),
                      ),
                      child: const Icon(
                        Icons.content_paste_rounded,
                        color: HsColors.glowHot,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Clipboard Sync',
                            style: HsText.title.copyWith(fontSize: 16),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Local-only • End-to-end encrypted',
                            style: HsText.caption,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: HsColors.textTertiary, size: 20),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(height: 1, color: HsColors.glassStroke),
                const SizedBox(height: 16),
                Text(
                  'Text you copy on your PC or send from your phone will automatically appear across paired devices over your encrypted local connection.',
                  style: HsText.body.copyWith(color: HsColors.textSecondary, height: 1.45),
                ),
                const SizedBox(height: 12),
                Text(
                  'Sync is off by default for privacy. Sensitive content like passwords can be skipped automatically.',
                  style: HsText.caption.copyWith(color: HsColors.textTertiary, height: 1.4),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: GlassButton(
                        label: 'Cancel',
                        variant: GlassButtonVariant.ghost,
                        height: 44,
                        fontSize: 14,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: GlassButton(
                        label: 'Turn On',
                        variant: GlassButtonVariant.primary,
                        height: 44,
                        fontSize: 14,
                        onPressed: () {
                          Navigator.of(context).pop();
                          onConfirm();
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ClearClipboardHistoryModal extends StatelessWidget {
  final Future<void> Function() onConfirm;

  const ClearClipboardHistoryModal({
    super.key,
    required this.onConfirm,
  });

  static Future<void> show(
    BuildContext context, {
    required Future<void> Function() onConfirm,
  }) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => ClearClipboardHistoryModal(onConfirm: onConfirm),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: GlassSurface(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: HsColors.danger.withAlpha(40),
                      shape: BoxShape.circle,
                      border: Border.all(color: HsColors.danger.withAlpha(80)),
                    ),
                    child: const Icon(
                      Icons.delete_sweep_rounded,
                      color: HsColors.danger,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Clear Clipboard History?',
                          style: HsText.title.copyWith(fontSize: 16),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Permanent action • Local device only',
                          style: HsText.caption,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: HsColors.textTertiary, size: 20),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(height: 1, color: HsColors.glassStroke),
              const SizedBox(height: 16),
              Text(
                'This will permanently delete all saved clipboard history on this device, including pinned items. This cannot be undone.',
                style: HsText.body.copyWith(color: HsColors.textSecondary, height: 1.45),
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: GlassButton(
                      label: 'Cancel',
                      variant: GlassButtonVariant.ghost,
                      height: 44,
                      fontSize: 14,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GlassButton(
                      label: 'Clear All',
                      variant: GlassButtonVariant.danger,
                      height: 44,
                      fontSize: 14,
                      onPressed: () async {
                        Navigator.of(context).pop();
                        await onConfirm();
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
  }
}
