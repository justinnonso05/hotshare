import 'package:flutter/material.dart';

import 'hs_colors.dart';
import 'hs_text.dart';

/// Wraps a transfer tile with tap-to-open and Ember Glass swipe actions:
/// - Swipe right (`startToEnd`) -> Delete
/// - Swipe left (`endToStart`) -> Share via OS share tray (does not dismiss)
class TransferSwipeTile extends StatelessWidget {
  final Key itemKey;
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;
  final VoidCallback? onShare;
  final double borderRadius;

  const TransferSwipeTile({
    super.key,
    required this.itemKey,
    required this.child,
    this.onTap,
    this.onDelete,
    this.onShare,
    this.borderRadius = 10,
  });

  @override
  Widget build(BuildContext context) {
    final tappableChild = onTap != null
        ? Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(borderRadius),
              child: child,
            ),
          )
        : child;

    if (onDelete == null && onShare == null) {
      return tappableChild;
    }

    final DismissDirection direction;
    if (onDelete != null && onShare != null) {
      direction = DismissDirection.horizontal;
    } else if (onDelete != null) {
      direction = DismissDirection.startToEnd;
    } else {
      direction = DismissDirection.endToStart;
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Dismissible(
        key: itemKey,
        direction: direction,
        background: _buildActionBackground(
          alignment: Alignment.centerLeft,
          color: HsColors.danger,
          icon: Icons.delete_outline_rounded,
          label: 'Delete',
        ),
        secondaryBackground: _buildActionBackground(
          alignment: Alignment.centerRight,
          color: HsColors.accentPrimary,
          icon: Icons.share_rounded,
          label: 'Share',
        ),
        confirmDismiss: (dir) async {
          if (dir == DismissDirection.endToStart) {
            onShare?.call();
            return false;
          }
          return onDelete != null;
        },
        onDismissed: (dir) {
          if (dir == DismissDirection.startToEnd) {
            onDelete?.call();
          }
        },
        child: tappableChild,
      ),
    );
  }

  Widget _buildActionBackground({
    required Alignment alignment,
    required Color color,
    required IconData icon,
    required String label,
  }) {
    final isLeft = alignment == Alignment.centerLeft;
    return Container(
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      color: color.withAlpha(45),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isLeft) ...[
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 8),
          ],
          Text(
            label,
            style: HsText.caption.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
          if (!isLeft) ...[
            const SizedBox(width: 8),
            Icon(icon, color: color, size: 20),
          ],
        ],
      ),
    );
  }
}
