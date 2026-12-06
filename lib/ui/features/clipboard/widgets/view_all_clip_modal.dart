import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/clipboard/clipboard_service.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../data/db/app_database.dart';
import '../../../../state/engine_provider.dart';
import '../../../design_system/design_system.dart';

/// Modal dialog displaying full clip content, formatted, with action controls.
class ViewAllClipModal extends ConsumerStatefulWidget {
  final ClipItem clip;
  final String sourceDeviceName;
  final String targetDeviceName;

  const ViewAllClipModal({
    super.key,
    required this.clip,
    required this.sourceDeviceName,
    required this.targetDeviceName,
  });

  static Future<void> show(
    BuildContext context, {
    required ClipItem clip,
    required String sourceDeviceName,
    required String targetDeviceName,
  }) {
    return showDialog(
      context: context,
      barrierColor: Colors.black.withAlpha(160),
      builder: (ctx) => ViewAllClipModal(
        clip: clip,
        sourceDeviceName: sourceDeviceName,
        targetDeviceName: targetDeviceName,
      ),
    );
  }

  @override
  ConsumerState<ViewAllClipModal> createState() => _ViewAllClipModalState();
}

class _ViewAllClipModalState extends ConsumerState<ViewAllClipModal> {
  bool _copied = false;
  late bool _isPinned;

  @override
  void initState() {
    super.initState();
    _isPinned = widget.clip.pinned;
  }

  bool _isCodeOrJson(String text) {
    final trimmed = text.trim();
    if ((trimmed.startsWith('{') && trimmed.endsWith('}')) ||
        (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
      return true;
    }
    // Check code patterns
    final codeIndicators = [
      'class ',
      'function ',
      'void ',
      'const ',
      'import ',
      'export ',
      'public ',
      'def ',
      '<?php',
      '<html',
      'SELECT ',
      'INSERT ',
    ];
    for (final indicator in codeIndicators) {
      if (text.contains(indicator)) return true;
    }
    return false;
  }

  String _formatTimestamp(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final now = DateTime.now();
    final diff = now.difference(dt);

    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${dt.day}/${dt.month}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    const maxRenderChars = 100000;
    final isTruncated = widget.clip.textContent.length > maxRenderChars;
    final displayText = isTruncated
        ? widget.clip.textContent.substring(0, maxRenderChars)
        : widget.clip.textContent;

    final isCode = _isCodeOrJson(displayText);
    final isDesktop = Platform.isWindows;

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: isDesktop ? 540 : double.infinity,
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: isDesktop ? 20 : 10,
            vertical: 20,
          ),
          child: GlassSurface(
            borderRadius: BorderRadius.circular(HsColors.radiusCard),
            border: Border.all(color: HsColors.glassStroke, width: 1),
            child: Material(
              color: Colors.transparent,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ── Header ─────────────────────────────────────────────
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 16, 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    widget.clip.direction == 'outgoing'
                                        ? Icons.arrow_outward_rounded
                                        : Icons.arrow_downward_rounded,
                                    size: 16,
                                    color: HsColors.accentPrimary,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      '${widget.sourceDeviceName} → ${widget.targetDeviceName}',
                                      style: HsText.headline.copyWith(fontSize: 16),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (_isPinned) ...[
                                    const SizedBox(width: 8),
                                    const Icon(
                                      Icons.push_pin_rounded,
                                      size: 14,
                                      color: HsColors.accentWarm,
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${_formatTimestamp(widget.clip.createdAt)} • ${widget.clip.sizeChars} characters (${formatBytes(widget.clip.sizeChars)})',
                                style: HsText.caption.copyWith(color: HsColors.textTertiary),
                              ),
                            ],
                          ),
                        ),
                        if (isTruncated)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            margin: const EdgeInsets.only(right: 8),
                            decoration: BoxDecoration(
                              color: HsColors.danger.withAlpha(40),
                              borderRadius: BorderRadius.circular(HsColors.radiusSmall),
                              border: Border.all(color: HsColors.danger.withAlpha(120), width: 0.5),
                            ),
                            child: const Text(
                              'Truncated',
                              style: TextStyle(
                                color: HsColors.danger,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, color: HsColors.textSecondary),
                          onPressed: () => Navigator.of(context).pop(),
                          tooltip: 'Close',
                        ),
                      ],
                    ),
                  ),

                  const Divider(height: 1, color: HsColors.glassStroke),

                  // ── Scrollable Text Body ────────────────────────────────
                  Flexible(
                    child: Container(
                      padding: EdgeInsets.all(isDesktop ? 16 : 12),
                      margin: EdgeInsets.symmetric(
                        horizontal: isDesktop ? 16 : 10,
                        vertical: isDesktop ? 16 : 12,
                      ),
                      decoration: BoxDecoration(
                        color: HsColors.bgBase.withAlpha(180),
                        borderRadius: BorderRadius.circular(HsColors.radiusSmall),
                        border: Border.all(color: HsColors.glassStroke, width: 0.5),
                      ),
                      child: SingleChildScrollView(
                        child: SelectableText(
                          displayText,
                          style: isCode
                              ? const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 13,
                                  height: 1.45,
                                  color: HsColors.textPrimary,
                                )
                              : HsText.body.copyWith(
                                  height: 1.5,
                                  color: HsColors.textPrimary,
                                ),
                        ),
                      ),
                    ),
                  ),

                  const Divider(height: 1, color: HsColors.glassStroke),

                  // ── Footer Actions ──────────────────────────────────────
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      isDesktop ? 16 : 12,
                      12,
                      isDesktop ? 16 : 12,
                      14,
                    ),
                    child: Row(
                      children: [
                        if (isDesktop) ...[
                          // Pin Button (Desktop: icon + label)
                          GlassButton(
                            label: _isPinned ? 'Unpin' : 'Pin',
                            icon: _isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                            variant: GlassButtonVariant.secondary,
                            height: 40,
                            fontSize: 13,
                            onPressed: () async {
                              final newPinned = !_isPinned;
                              setState(() => _isPinned = newPinned);
                              final db = ref.read(databaseProvider);
                              await db.togglePinClip(widget.clip.id, newPinned);
                            },
                          ),
                          const SizedBox(width: 8),
                          // Delete Button (Desktop: icon + label)
                          GlassButton(
                            label: 'Delete',
                            icon: Icons.delete_outline_rounded,
                            variant: GlassButtonVariant.danger,
                            height: 40,
                            fontSize: 13,
                            onPressed: () async {
                              final nav = Navigator.of(context);
                              final db = ref.read(databaseProvider);
                              await db.deleteClip(widget.clip.id);
                              if (mounted) nav.pop();
                            },
                          ),
                        ] else ...[
                          // Pin Icon Button (Mobile: compact icon-only)
                          Container(
                            decoration: BoxDecoration(
                              color: HsColors.glassFillStrong,
                              borderRadius: BorderRadius.circular(HsColors.radiusPill),
                              border: Border.all(color: HsColors.glassStroke),
                            ),
                            child: IconButton(
                              tooltip: _isPinned ? 'Unpin' : 'Pin',
                              icon: Icon(
                                _isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                                size: 18,
                                color: _isPinned ? HsColors.accentWarm : HsColors.textSecondary,
                              ),
                              onPressed: () async {
                                final newPinned = !_isPinned;
                                setState(() => _isPinned = newPinned);
                                final db = ref.read(databaseProvider);
                                await db.togglePinClip(widget.clip.id, newPinned);
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          // Delete Icon Button (Mobile: compact icon-only)
                          Container(
                            decoration: BoxDecoration(
                              color: HsColors.danger.withAlpha(28),
                              borderRadius: BorderRadius.circular(HsColors.radiusPill),
                              border: Border.all(color: HsColors.danger.withAlpha(90)),
                            ),
                            child: IconButton(
                              tooltip: 'Delete',
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 18,
                                color: HsColors.danger,
                              ),
                              onPressed: () async {
                                final nav = Navigator.of(context);
                                final db = ref.read(databaseProvider);
                                await db.deleteClip(widget.clip.id);
                                if (mounted) nav.pop();
                              },
                            ),
                          ),
                        ],
                        const Spacer(),

                        // Copy Full Text Button
                        GlassButton(
                          label: _copied ? 'Copied!' : (isDesktop ? 'Copy Text' : 'Copy'),
                          icon: _copied ? Icons.check_rounded : Icons.copy_rounded,
                          variant: GlassButtonVariant.primary,
                          height: 40,
                          fontSize: 13,
                          padding: EdgeInsets.symmetric(horizontal: isDesktop ? 18 : 16),
                          onPressed: () async {
                            final ok = await ClipboardService.instance.copyToSystemClipboard(
                              widget.clip.textContent,
                              contentHash: widget.clip.contentHash,
                            );
                            if (ok && mounted) {
                              setState(() => _copied = true);
                              Future.delayed(const Duration(seconds: 2), () {
                                if (mounted) setState(() => _copied = false);
                              });
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
