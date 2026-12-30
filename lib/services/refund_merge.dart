import '../models/refund_item.dart';

/// Pure merge logic for freshly scanned refunds vs. what is already stored.
/// Kept free of storage/Flutter so it can be unit-tested.
class RefundMerger {
  RefundMerger._();

  /// Two scans describing the same refund (e.g. an "initiated" SMS followed by a
  /// "credited" SMS, or the same refund seen by both SMS and email) are merged
  /// when the amount matches and they are close in time.
  static const Duration matchWindow = Duration(days: 21);

  static int _rank(RefundStatus s) => switch (s) {
        RefundStatus.processing => 0,
        RefundStatus.awaitingConfirmation => 1,
        RefundStatus.bankProcessing => 2,
        RefundStatus.completed => 3,
      };

  /// True if [a] and [b] most likely describe the same refund.
  static bool sameRefund(RefundItem a, RefundItem b) {
    if (a.id == b.id) return true;
    if (a.currency != b.currency || (a.amount - b.amount).abs() > 0.009) return false;
    final da = a.detectedAt, db = b.detectedAt;
    if (da != null && db != null && da.difference(db).abs() > matchWindow) return false;
    final oa = _norm(a.orderId), ob = _norm(b.orderId);
    if (oa != null && ob != null) return oa == ob;
    // No (comparable) order id: fall back to same sender / issuer.
    final sa = _norm(a.senderAddress), sb = _norm(b.senderAddress);
    if (sa != null && sa == sb) return true;
    final ia = _norm(a.refundIssuer), ib = _norm(b.refundIssuer);
    return ia != null && ia == ib && (oa == null || ob == null);
  }

  static String? _norm(String? s) {
    final t = s?.trim().toLowerCase();
    return (t == null || t.isEmpty) ? null : t;
  }

  /// Merges [fresh] into [stored]. Everything the user did (notes, archive,
  /// manual completion, custom category/description) wins over scan output;
  /// status only ever moves forward.
  static RefundItem combine(RefundItem stored, RefundItem fresh, {DateTime? now}) {
    final clock = now ?? DateTime.now();
    final manual = stored.manuallyCompleted;
    final fwd = _rank(fresh.status) > _rank(stored.status) ? fresh.status : stored.status;
    final status = manual ? RefundStatus.completed : fwd;
    final becameCompleted = status == RefundStatus.completed && stored.status != RefundStatus.completed;
    return stored.copyWith(
      status: status,
      // Prefer the earliest sighting so "waiting for N days" stays accurate.
      detectedAt: _earlier(stored.detectedAt, fresh.detectedAt),
      completedAt: stored.completedAt ??
          (becameCompleted ? clock : null),
      orderId: stored.orderId ?? fresh.orderId,
      linkedOrderId: stored.linkedOrderId ?? fresh.linkedOrderId,
      bankName: stored.bankName ?? fresh.bankName,
      refundIssuer: stored.refundIssuer ?? fresh.refundIssuer,
      senderAddress: stored.senderAddress ?? fresh.senderAddress,
      category: stored.category ?? fresh.category,
      estimatedDays: stored.estimatedDays ?? fresh.estimatedDays,
      refundDestination: stored.refundDestination == RefundDestination.unknown
          ? fresh.refundDestination
          : stored.refundDestination,
    );
  }

  static DateTime? _earlier(DateTime? a, DateTime? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.isBefore(b) ? a : b;
  }

  /// Returns the merged list, newest first. Incoming items whose id is in
  /// [dismissed] are dropped.
  static List<RefundItem> merge(
    List<RefundItem> stored,
    List<RefundItem> incoming,
    Set<String> dismissed, {
    DateTime? now,
  }) {
    final work = List<RefundItem>.of(stored);
    for (final r in incoming) {
      if (dismissed.contains(r.id)) continue;
      final i = work.indexWhere((s) => sameRefund(s, r));
      if (i < 0) {
        final done = r.status == RefundStatus.completed && r.completedAt == null;
        work.add(done ? r.copyWith(completedAt: now ?? DateTime.now()) : r);
      } else {
        work[i] = combine(work[i], r, now: now);
      }
    }
    work.sort((a, b) => (b.detectedAt ?? DateTime(0)).compareTo(a.detectedAt ?? DateTime(0)));
    return work;
  }
}
