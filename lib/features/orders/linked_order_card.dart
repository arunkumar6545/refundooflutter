import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_colors.dart';
import '../../models/order_item.dart';
import '../../services/order_storage_service.dart';

/// Colour derived from the merchant name so each shop keeps a stable avatar.
Color merchantColor(String name) {
  const palette = [
    Color(0xFF0EA5A5), Color(0xFF6366F1), Color(0xFFF59E0B), Color(0xFFEC4899),
    Color(0xFF10B981), Color(0xFF3B82F6), Color(0xFFEF4444), Color(0xFF8B5CF6),
  ];
  var h = 0;
  for (final u in name.toLowerCase().codeUnits) {
    h = (h * 31 + u) & 0x7fffffff;
  }
  return palette[h % palette.length];
}

class MerchantAvatar extends StatelessWidget {
  const MerchantAvatar({super.key, required this.name, this.size = 44});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = merchantColor(name);
    final letter = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Text(letter,
          style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: size * 0.42)),
    );
  }
}

/// "Bought from ..." card shown on a refund once it is matched to an order.
class LinkedOrderCard extends StatelessWidget {
  const LinkedOrderCard({super.key, required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<OrderItem?>(
      future: OrderStorageService().getById(orderId),
      builder: (context, snap) {
        final o = snap.data;
        if (o == null) return const SizedBox.shrink();
        final theme = Theme.of(context);
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 350),
          child: Container(
            key: ValueKey(o.id),
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                MerchantAvatar(name: o.merchantName),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('BOUGHT FROM',
                          style: theme.textTheme.labelSmall
                              ?.copyWith(letterSpacing: 1.1, color: AppColors.textMuted)),
                      Text(o.website == null ? o.merchantName : '${o.merchantName} · ${o.website}',
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                      Text(
                        [
                          if (o.orderId != null) 'Order #${o.orderId}',
                          if (o.placedAt != null) DateFormat('d MMM yyyy').format(o.placedAt!),
                          if (o.amount != null) o.formattedAmount,
                        ].join(' · '),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Open orders',
                  icon: const Icon(Icons.shopping_bag_outlined),
                  onPressed: () => context.push('/orders'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Copies [text] and confirms with a snackbar.
void copyToClipboard(BuildContext context, String text, String what) {
  Clipboard.setData(ClipboardData(text: text));
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('$what copied'), behavior: SnackBarBehavior.floating));
}
