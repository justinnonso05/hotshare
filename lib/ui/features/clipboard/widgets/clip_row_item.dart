import 'dart:io';

import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/clipboard/clipboard_service.dart';
import '../../../../core/engine/engine_api.dart';
import '../../../../data/db/app_database.dart';
import '../../../../state/engine_provider.dart';
import '../../../design_system/design_system.dart';
import 'view_all_clip_modal.dart';

/// Row widget for an individual clipboard item with gesture support,
/// delivery status, and inline actions.
class ClipRowItem extends ConsumerStatefulWidget {
  final ClipItem clip;
  final String sourceDeviceName;
  final String targetDeviceName;
  final VoidCallback? onDelete;

  const ClipRowItem({
    super.key,
    required this.clip,
    required this.sourceDeviceName,
    required this.targetDeviceName,
    this.onDelete,
  });

  @override
  ConsumerState<ClipRowItem> createState() => _ClipRowItemState();
}

class _ClipRowItemState extends ConsumerState<ClipRowItem> {
  bool _isHovered = false;
  bool _justCopied = false;
  final FocusNode _focusNode = FocusNode();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  String _formatRelativeTime(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final now = DateTime.now();
    final diff = now.difference(dt);

    if (diff.inSeconds < 45) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${dt.day}/${dt.month}';
  }

  Future<void> _copyText() async {
    final ok = await ClipboardService.instance.copyToSystemClipboard(
      widget.clip.textContent,
      contentHash: widget.clip.contentHash,
    );
    if (ok && mounted) {
      setState(() => _justCopied = true);
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _justCopied = false);
      });
    }
  }

  Future<void> _togglePin() async {
    final db = ref.read(databaseProvider);
    await db.togglePinClip(widget.clip.id, !widget.clip.pinned);
  }

  Future<void> _deleteWithUndo() async {
    final db = ref.read(databaseProvider);
    final clipCopy = widget.clip;
    await db.deleteClip(clipCopy.id);
    widget.onDelete?.call();

    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Clip deleted'),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
          label: 'UNDO',
          textColor: HsColors.accentPrimary,
          onPressed: () async {
            await db.upsertClipItem(ClipItemsCompanion.insert(
              id: clipCopy.id,
              textContent: clipCopy.textContent,
              preview: clipCopy.preview,
              contentHash: clipCopy.contentHash,
              sourceDeviceId: clipCopy.sourceDeviceId,
              targetDeviceId: drift.Value(clipCopy.targetDeviceId),
              direction: clipCopy.direction,
              status: clipCopy.status,
              sizeChars: clipCopy.sizeChars,
              pinned: drift.Value(clipCopy.pinned),
              sensitive: drift.Value(clipCopy.sensitive),
              createdAt: clipCopy.createdAt,
              deliveredAt: drift.Value(clipCopy.deliveredAt),
            ));
          },
        ),
      ),
    );
  }

  void _openViewAllModal() {
    ViewAllClipModal.show(
      context,
      clip: widget.clip,
      sourceDeviceName: widget.sourceDeviceName,
      targetDeviceName: widget.targetDeviceName,
    );
  }

  void _showAndroidBottomSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: HsColors.bgRaised,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: HsColors.glassStroke,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.copy_rounded, color: HsColors.accentPrimary),
                title: const Text('Copy to Clipboard', style: TextStyle(color: HsColors.textPrimary)),
                onTap: () {
                  Navigator.pop(ctx);
                  _copyText();
                },
              ),
              ListTile(
                leading: Icon(
                  widget.clip.pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                  color: HsColors.accentWarm,
                ),
                title: Text(widget.clip.pinned ? 'Unpin' : 'Pin', style: const TextStyle(color: HsColors.textPrimary)),
                onTap: () {
                  Navigator.pop(ctx);
                  _togglePin();
                },
              ),
              ListTile(
                leading: const Icon(Icons.fullscreen_rounded, color: HsColors.textSecondary),
                title: const Text('View All', style: TextStyle(color: HsColors.textPrimary)),
                onTap: () {
                  Navigator.pop(ctx);
                  _openViewAllModal();
                },
              ),
              const Divider(color: HsColors.glassStroke),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded, color: HsColors.danger),
                title: const Text('Delete', style: TextStyle(color: HsColors.danger)),
                onTap: () {
                  Navigator.pop(ctx);
                  _deleteWithUndo();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showWindowsContextMenu(TapDownDetails details) {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;

    showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        details.globalPosition & const Size(40, 40),
        Offset.zero & overlay.size,
      ),
      color: HsColors.bgRaised,
      items: [
        const PopupMenuItem(
          value: 'copy',
          child: Row(
            children: [
              Icon(Icons.copy_rounded, size: 16, color: HsColors.accentPrimary),
              SizedBox(width: 10),
              Text('Copy', style: TextStyle(color: HsColors.textPrimary, fontSize: 13)),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'pin',
          child: Row(
            children: [
              Icon(
                widget.clip.pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                size: 16,
                color: HsColors.accentWarm,
              ),
              const SizedBox(width: 10),
              Text(
                widget.clip.pinned ? 'Unpin' : 'Pin',
                style: const TextStyle(color: HsColors.textPrimary, fontSize: 13),
              ),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'view',
          child: Row(
            children: [
              Icon(Icons.fullscreen_rounded, size: 16, color: HsColors.textSecondary),
              SizedBox(width: 10),
              Text('View full text', style: TextStyle(color: HsColors.textPrimary, fontSize: 13)),
            ],
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'delete',
          child: Row(
            children: [
              const Icon(Icons.delete_outline_rounded, size: 16, color: HsColors.danger),
              const SizedBox(width: 10),
              const Text('Delete', style: TextStyle(color: HsColors.danger, fontSize: 13)),
            ],
          ),
        ),
      ],
    ).then((value) {
      if (value == 'copy') _copyText();
      if (value == 'pin') _togglePin();
      if (value == 'view') _openViewAllModal();
      if (value == 'delete') _deleteWithUndo();
    });
  }

  Widget _buildDeliveryIcon() {
    switch (widget.clip.status) {
      case 'pending':
        return const Tooltip(
          message: 'Sending...',
          child: SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 1.5, color: HsColors.textTertiary),
          ),
        );
      case 'delivered':
        return const Tooltip(
          message: 'Delivered',
          child: Icon(Icons.done_all_rounded, size: 15, color: HsColors.success),
        );
      case 'failed':
        final conn = ref.watch(peerConnectionProvider);
        final failLabel = !conn.isConnected
            ? 'Offline'
            : (!conn.isPaired ? 'Not paired' : 'Failed • Retry');
        return InkWell(
          onTap: () {
            if (!conn.isPaired) {
              ScaffoldMessenger.of(context).hideCurrentSnackBar();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Pair your devices first to sync clipboard items.'),
                  duration: Duration(seconds: 3),
                ),
              );
              return;
            }
            ref.read(engineProvider).send(RetryClipCommand(widget.clip.id));
          },
          child: Tooltip(
            message: !conn.isPaired
                ? 'Failed to send: Devices are not paired'
                : 'Failed to send. Tap to retry',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline_rounded, size: 14, color: HsColors.danger),
                const SizedBox(width: 4),
                Text(
                  failLabel,
                  style: HsText.caption.copyWith(
                    color: HsColors.danger,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        );
      case 'received':
      default:
        return const Tooltip(
          message: 'Received',
          child: Icon(Icons.check_rounded, size: 15, color: HsColors.textTertiary),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasOverflow = widget.clip.textContent.length > widget.clip.preview.length;
    final isDesktop = Platform.isWindows;

    final content = MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: _openViewAllModal,
        onLongPress: isDesktop ? null : _showAndroidBottomSheet,
        onSecondaryTapDown: isDesktop ? _showWindowsContextMenu : null,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          decoration: BoxDecoration(
            color: widget.clip.pinned
                ? HsColors.accentPrimary.withAlpha(14)
                : (_isHovered ? HsColors.glassFillStrong : HsColors.glassFill),
            borderRadius: BorderRadius.circular(HsColors.radiusCard),
            border: Border.all(
              color: widget.clip.pinned
                  ? HsColors.accentWarm.withAlpha(120)
                  : (_isHovered ? HsColors.glassStroke : HsColors.glassStroke),
              width: 0.8,
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // ── Leading Copy Button ─────────────────────────────────────
              IconButton(
                onPressed: _copyText,
                tooltip: 'Copy to clipboard',
                icon: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: _justCopied
                      ? const Icon(Icons.check_rounded, key: ValueKey('c_ok'), color: HsColors.success, size: 20)
                      : const Icon(Icons.copy_rounded, key: ValueKey('c_icon'), color: HsColors.accentPrimary, size: 20),
                ),
              ),
              const SizedBox(width: 8),

              // ── Preview & Direction Details ─────────────────────────────
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.clip.preview,
                      style: HsText.body.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: HsColors.textPrimary,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '${widget.sourceDeviceName} → ${widget.targetDeviceName}',
                            style: HsText.caption.copyWith(
                              color: HsColors.textSecondary,
                              fontSize: 12,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '•  ${_formatRelativeTime(widget.clip.createdAt)}',
                          style: HsText.caption.copyWith(
                            color: HsColors.textTertiary,
                            fontSize: 12,
                          ),
                          maxLines: 1,
                        ),
                        const SizedBox(width: 8),
                        _buildDeliveryIcon(),
                        if (widget.clip.pinned) ...[
                          const SizedBox(width: 6),
                          const Icon(Icons.push_pin_rounded, size: 13, color: HsColors.accentWarm),
                        ],
                      ],
                    ),
                  ],
                ),
              ),

              // ── Trailing Actions / View All ─────────────────────────────
              if (hasOverflow && !isDesktop)
                GestureDetector(
                  onTap: _openViewAllModal,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      'View all',
                      style: HsText.caption.copyWith(
                        color: HsColors.accentPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),

              if (isDesktop && _isHovered)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: Icon(
                        widget.clip.pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                        size: 16,
                        color: widget.clip.pinned ? HsColors.accentWarm : HsColors.textSecondary,
                      ),
                      tooltip: widget.clip.pinned ? 'Unpin' : 'Pin',
                      onPressed: _togglePin,
                    ),
                    IconButton(
                      icon: const Icon(Icons.fullscreen_rounded, size: 18, color: HsColors.textSecondary),
                      tooltip: 'View all',
                      onPressed: _openViewAllModal,
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, size: 16, color: HsColors.danger),
                      tooltip: 'Delete',
                      onPressed: _deleteWithUndo,
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );

    // On Windows, support keyboard shortcuts
    if (isDesktop) {
      return Focus(
        focusNode: _focusNode,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent) {
            if (event.logicalKey == LogicalKeyboardKey.enter) {
              _openViewAllModal();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.delete) {
              _deleteWithUndo();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.keyP) {
              _togglePin();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.keyC &&
                HardwareKeyboard.instance.isControlPressed) {
              _copyText();
              return KeyEventResult.handled;
            }
          }
          return KeyEventResult.ignored;
        },
        child: content,
      );
    }

    // On Android, wrap in Dismissible with swipe gestures per spec
    return Dismissible(
      key: ValueKey(widget.clip.id),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          // Swipe right: toggle pin
          await _togglePin();
          return false; // Do not dismiss row
        } else if (direction == DismissDirection.endToStart) {
          // Swipe left: delete with undo
          await _deleteWithUndo();
          return true; // Dismiss row
        }
        return false;
      },
      background: Container(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 24),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(
          color: HsColors.accentPrimary.withAlpha(180),
          borderRadius: BorderRadius.circular(HsColors.radiusCard),
        ),
        child: const Icon(Icons.push_pin_rounded, color: Colors.white, size: 24),
      ),
      secondaryBackground: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(
          color: HsColors.danger.withAlpha(200),
          borderRadius: BorderRadius.circular(HsColors.radiusCard),
        ),
        child: const Icon(Icons.delete_outline_rounded, color: Colors.white, size: 24),
      ),
      child: content,
    );
  }
}
