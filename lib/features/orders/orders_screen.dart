import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_colors.dart';
import '../../models/order_item.dart';
import '../../models/refund_item.dart';
import '../../services/order_storage_service.dart';
import '../../services/refund_storage_service.dart';
import 'linked_order_card.dart';

enum _Filter { all, withRefund }

/// Every purchase found in messages/email (or added by hand), kept separate
/// from refunds. When a refund matches an order, the order shows its refund.
class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  final _store = OrderStorageService();
  final _refunds = RefundStorageService();
  List<OrderItem> _orders = [];
  Map<String, RefundItem> _refundById = {};
  bool _loading = true;
  _Filter _filter = _Filter.all;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final orders = await _store.loadOrders();
    final refunds = await _refunds.loadRefunds();
    if (!mounted) return;
    setState(() {
      _orders = orders.where((o) => !o.archived).toList();
      _refundById = {for (final r in refunds) r.id: r};
      _loading = false;
    });
  }

  List<OrderItem> get _visible {
    final q = _query.trim().toLowerCase();
    return _orders.where((o) {
      if (_filter == _Filter.withRefund && !o.hasRefund) return false;
      if (q.isEmpty) return true;
      return o.merchantName.toLowerCase().contains(q) ||
          (o.orderId ?? '').toLowerCase().contains(q) ||
          (o.website ?? '').toLowerCase().contains(q);
    }).toList();
  }

  Future<void> _addManually() async {
    final added = await showModalBottomSheet<OrderItem>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _AddOrderSheet(),
    );
    if (added == null) return;
    await _store.add(added);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shown = _visible;
    final withRefund = _orders.where((o) => o.hasRefund).length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Orders'),
        leading: BackButton(onPressed: () => context.canPop() ? context.pop() : context.go('/dashboard')),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addManually,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add order'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
                children: [
                  Text(
                    _orders.isEmpty
                        ? 'Where you bought things'
                        : '${_orders.length} order${_orders.length == 1 ? '' : 's'}'
                            '${withRefund > 0 ? ' · $withRefund with a refund' : ''}',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      hintText: 'Search shop, website or order number',
                      prefixIcon: const Icon(Icons.search_rounded),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, children: [
                    ChoiceChip(
                      label: const Text('All'),
                      selected: _filter == _Filter.all,
                      onSelected: (_) => setState(() => _filter = _Filter.all),
                    ),
                    ChoiceChip(
                      label: const Text('Has refund'),
                      selected: _filter == _Filter.withRefund,
                      onSelected: (_) => setState(() => _filter = _Filter.withRefund),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  if (_orders.isEmpty)
                    const _Empty(
                      icon: Icons.shopping_bag_outlined,
                      title: 'No orders yet',
                      body: 'Order confirmations in your messages and email appear here after a sync. '
                          'You can also add one yourself with the button below.',
                    )
                  else if (shown.isEmpty)
                    const _Empty(
                      icon: Icons.search_off_rounded,
                      title: 'Nothing matches',
                      body: 'Try another shop name or clear the filter.',
                    )
                  else
                    for (var i = 0; i < shown.length; i++)
                      _Stagger(
                        index: i,
                        child: _OrderTile(
                          order: shown[i],
                          refund: _refundById[shown[i].refundId],
                          onArchive: () async {
                            final o = shown[i];
                            await _store.archive(o.id);
                            await _load();
                          },
                        ),
                      ),
                ],
              ),
            ),
    );
  }
}

class _OrderTile extends StatelessWidget {
  const _OrderTile({required this.order, required this.refund, required this.onArchive});

  final OrderItem order;
  final RefundItem? refund;
  final VoidCallback onArchive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = order.placedAt == null ? null : DateFormat('d MMM yyyy').format(order.placedAt!);
    final done = refund?.status == RefundStatus.completed;
    return Dismissible(
      key: ValueKey(order.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: AppColors.textMuted.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Icon(Icons.archive_outlined),
      ),
      onDismissed: (_) => onArchive(),
      child: Card(
        margin: const EdgeInsets.only(bottom: 10),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: order.hasRefund
                ? AppColors.primary.withValues(alpha: 0.5)
                : theme.dividerColor.withValues(alpha: 0.3),
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: refund == null ? null : () => context.push('/refund/${refund!.id}'),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                MerchantAvatar(name: order.merchantName),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        order.website == null
                            ? order.merchantName
                            : '${order.merchantName} · ${order.website}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [if (date != null) date, if (order.amount != null) order.formattedAmount]
                            .join(' · '),
                        style: theme.textTheme.bodySmall,
                      ),
                      if (order.orderId != null)
                        GestureDetector(
                          onTap: () => copyToClipboard(context, order.orderId!, 'Order number'),
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Text('#${order.orderId}',
                                  style: theme.textTheme.bodySmall
                                      ?.copyWith(color: AppColors.textMuted)),
                              const SizedBox(width: 4),
                              const Icon(Icons.copy_rounded, size: 12, color: AppColors.textMuted),
                            ]),
                          ),
                        ),
                    ],
                  ),
                ),
                if (order.hasRefund)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: (done ? AppColors.success : AppColors.pending).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      done ? 'Refunded' : 'Refund on the way',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: done ? AppColors.success : const Color(0xFFB45309),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Stagger extends StatelessWidget {
  const _Stagger({required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) return child;
    final delay = (index.clamp(0, 8)) * 50;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 350 + delay),
      curve: Interval(delay / (350 + delay), 1, curve: Curves.easeOutCubic),
      builder: (_, t, c) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, (1 - t) * 16), child: c),
      ),
      child: child,
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
      child: Column(children: [
        Icon(icon, size: 56, color: AppColors.textMuted.withValues(alpha: 0.5)),
        const SizedBox(height: 12),
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        Text(body,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.textMuted)),
      ]),
    );
  }
}

class _AddOrderSheet extends StatefulWidget {
  const _AddOrderSheet();

  @override
  State<_AddOrderSheet> createState() => _AddOrderSheetState();
}

class _AddOrderSheetState extends State<_AddOrderSheet> {
  final _merchant = TextEditingController();
  final _orderId = TextEditingController();
  final _amount = TextEditingController();
  final _website = TextEditingController();
  String _currency = '₹';

  @override
  void dispose() {
    _merchant.dispose();
    _orderId.dispose();
    _amount.dispose();
    _website.dispose();
    super.dispose();
  }

  void _save() {
    final merchant = _merchant.text.trim();
    if (merchant.isEmpty) return;
    final now = DateTime.now();
    Navigator.pop(
      context,
      OrderItem(
        id: 'manual_${now.microsecondsSinceEpoch}',
        merchantName: merchant,
        source: RefundSource.sms,
        orderId: _orderId.text.trim().isEmpty ? null : _orderId.text.trim(),
        amount: double.tryParse(_amount.text.trim().replaceAll(',', '')),
        currency: _currency,
        placedAt: now,
        website: _website.text.trim().isEmpty ? null : _website.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Add an order', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 14),
        TextField(
          controller: _merchant,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Where did you buy it? (required)'),
        ),
        const SizedBox(height: 10),
        TextField(controller: _website, decoration: const InputDecoration(labelText: 'Website or app (optional)')),
        const SizedBox(height: 10),
        TextField(controller: _orderId, decoration: const InputDecoration(labelText: 'Order number (optional)')),
        const SizedBox(height: 10),
        Row(children: [
          DropdownButton<String>(
            value: _currency,
            items: [for (final c in const ['₹', '\$', '€', '£', '¥']) DropdownMenuItem(value: c, child: Text(c))],
            onChanged: (v) => setState(() => _currency = v ?? _currency),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Amount (optional)'),
            ),
          ),
        ]),
        const SizedBox(height: 16),
        SizedBox(width: double.infinity, child: FilledButton(onPressed: _save, child: const Text('Save order'))),
      ]),
    );
  }
}
