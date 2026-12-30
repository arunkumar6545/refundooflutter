import '../models/refund_item.dart';

/// How reliably a merchant has paid refunds so far.
class MerchantStat {
  const MerchantStat({
    required this.merchant,
    required this.total,
    required this.completed,
    required this.overdue,
    required this.avgDaysToComplete,
  });

  final String merchant;
  final int total;
  final int completed;
  final int overdue;

  /// Average days from first sighting to completion; null if none completed.
  final double? avgDaysToComplete;
}

/// Derived, read-only view over the stored refunds. Pure and clock-injectable.
class RefundInsights {
  RefundInsights(List<RefundItem> all, {DateTime? now})
      : now = now ?? DateTime.now(),
        _all = all.where((r) => !r.archived).toList();

  final DateTime now;
  final List<RefundItem> _all;

  List<RefundItem> get pending =>
      _all.where((r) => r.status != RefundStatus.completed).toList();

  List<RefundItem> get overdue => pending.where((r) => r.isOverdue).toList()
    ..sort((a, b) => b.overdueDays.compareTo(a.overdueDays));

  /// Money still to come back, per currency (never mixes currencies).
  Map<String, double> get pendingByCurrency => _sum(pending);

  Map<String, double> get overdueByCurrency => _sum(overdue);

  Map<String, double> get recoveredByCurrency =>
      _sum(_all.where((r) => r.status == RefundStatus.completed));

  static Map<String, double> _sum(Iterable<RefundItem> items) {
    final m = <String, double>{};
    for (final r in items) {
      m[r.currency] = (m[r.currency] ?? 0) + r.amount;
    }
    return m;
  }

  /// Pending refunds due within [days] (not yet overdue), soonest first.
  List<RefundItem> arrivingWithin(int days) {
    final out = pending.where((r) {
      final due = r.expectedByDate;
      return due != null && !r.isOverdue && due.difference(now).inHours <= days * 24;
    }).toList()
      ..sort((a, b) => a.expectedByDate!.compareTo(b.expectedByDate!));
    return out;
  }

  /// The single refund the user is waiting on that should arrive first.
  RefundItem? get nextArrival {
    final list = pending.where((r) => r.expectedByDate != null && !r.isOverdue).toList()
      ..sort((a, b) => a.expectedByDate!.compareTo(b.expectedByDate!));
    return list.isEmpty ? null : list.first;
  }

  /// Fraction of the promised window already elapsed, clamped to 0..1.
  static double progress(RefundItem r, DateTime now) {
    if (r.status == RefundStatus.completed) return 1;
    final since = r.detectedAt ?? r.refundIssuedAt;
    if (since == null || r.expectedDays <= 0) return 0;
    final p = now.difference(since).inMinutes / (r.expectedDays * 24 * 60);
    return p.clamp(0.0, 1.0);
  }

  /// Per-merchant payout record, slowest / most overdue first.
  List<MerchantStat> get merchantStats {
    final groups = <String, List<RefundItem>>{};
    for (final r in _all) {
      final key = (r.refundIssuer ?? r.merchantName).trim();
      if (key.isEmpty) continue;
      groups.putIfAbsent(key, () => []).add(r);
    }
    final stats = groups.entries.map((e) {
      final done = e.value.where((r) => r.status == RefundStatus.completed).toList();
      final days = done
          .where((r) => r.completedAt != null && r.detectedAt != null)
          .map((r) => r.completedAt!.difference(r.detectedAt!).inHours / 24.0)
          .toList();
      return MerchantStat(
        merchant: e.key,
        total: e.value.length,
        completed: done.length,
        overdue: e.value.where((r) => r.isOverdue).length,
        avgDaysToComplete:
            days.isEmpty ? null : days.reduce((a, b) => a + b) / days.length,
      );
    }).toList()
      ..sort((a, b) => b.overdue != a.overdue
          ? b.overdue.compareTo(a.overdue)
          : b.total.compareTo(a.total));
    return stats;
  }
}
