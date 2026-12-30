import '../models/order_item.dart';
import '../models/refund_item.dart';
import 'ml/refund_ml_engine.dart';
import 'refund_detection_service.dart';

/// Detects purchase confirmations in SMS/email text. Runs on device only.
class OrderDetector {
  OrderDetector({RefundDetectionService? detection})
      : _detection = detection ?? RefundDetectionService();

  final RefundDetectionService _detection;

  static final _orderCue = RegExp(
    r'order (?:has been |is |was )?(?:placed|confirmed|received|booked|shipped|dispatched|out for delivery|delivered)|'
    r'thank(?:s| you) for (?:your )?(?:order|purchase|shopping|booking)|'
    r'your (?:order|booking|purchase) (?:of|for|#|no|id|number|\w+-?\d)|'
    r'order (?:id|no\.?|number|summary|details)|booking (?:id|confirmed)|'
    r'we(?:.ve| have) received your order|payment (?:received|successful) for (?:your )?order',
    caseSensitive: false,
  );
  static final _notOrder = RegExp(
    r'\botp\b|one.time password|verification code|\bdebited from\b.*\ba/c',
    caseSensitive: false,
  );
  static final _totalCue = RegExp(
    r'total|paid|amount|worth|value|payable|charged|grand',
    caseSensitive: false,
  );
  // Alphanumeric ids following an "order id/no/number/#" label; must contain a digit.
  static final _labelledId = RegExp(
    r'order\s*(?:id|no\.?|number|#)?\s*[:#\-]?\s*#?\s*([A-Za-z0-9][A-Za-z0-9\-_/]{4,29})',
    caseSensitive: false,
  );

  bool looksLikeOrder(String text) =>
      _orderCue.hasMatch(text) && !_notOrder.hasMatch(text) && !_detection.looksLikeRefund(text);

  String? extractOrderId(String text) {
    for (final m in _labelledId.allMatches(text)) {
      final id = m.group(1)!;
      if (RegExp(r'[0-9]').hasMatch(id)) return id;
    }
    return null;
  }

  /// Prefers the amount labelled total/paid/etc.; otherwise the largest one.
  AmountCandidate? extractAmount(String text) {
    final cands = RefundFeatures.amountCandidates(text);
    if (cands.isEmpty) return null;
    for (final c in cands) {
      final from = c.start < 40 ? 0 : c.start - 40;
      if (_totalCue.hasMatch(text.substring(from, c.start))) return c;
    }
    return cands.reduce((a, b) => a.value >= b.value ? a : b);
  }

  /// Site/app domain from an email sender, e.g. "no-reply@mail.amazon.in" -> "amazon.in".
  static String? websiteFromAddress(String? address) {
    if (address == null || !address.contains('@')) return null;
    final host = address.split('@').last.trim().toLowerCase();
    final parts = host.split('.').where((p) => p.isNotEmpty).toList();
    if (parts.length < 2) return null;
    const second = {'co', 'com', 'org', 'net', 'gov', 'ac'};
    final n = parts.length >= 3 && second.contains(parts[parts.length - 2]) ? 3 : 2;
    return parts.sublist(parts.length - n).join('.');
  }

  OrderItem? parseOrder({
    required String id,
    required String sourceText,
    String? sender,
    String? senderAddress,
    required RefundSource source,
    DateTime? date,
  }) {
    if (!looksLikeOrder(sourceText)) return null;
    final orderId = extractOrderId(sourceText);
    final amount = extractAmount(sourceText);
    final merchant = _detection.extractIssuer(sender ?? '', sourceText) ?? sender ?? 'Unknown';
    // An order with neither an id nor an amount is too vague to be useful.
    if (orderId == null && amount == null) return null;
    return OrderItem(
      id: id,
      merchantName: merchant,
      source: source,
      orderId: orderId,
      amount: amount?.value,
      currency: amount == null ? '₹' : _detection.normaliseCurrencyToken(amount.currency),
      placedAt: date ?? DateTime.now(),
      website: websiteFromAddress(senderAddress),
      rawSnippet: RefundDetectionService.sanitizeSnippet(sourceText),
      senderAddress: senderAddress ?? sender,
    );
  }
}

/// Matches refunds to the orders they came from.
class OrderLinker {
  OrderLinker._();

  static const Duration maxAge = Duration(days: 180);

  static String? _n(String? s) {
    final t = s?.trim().toLowerCase();
    return (t == null || t.isEmpty) ? null : t;
  }

  static bool _sameMerchant(OrderItem o, RefundItem r) {
    final om = _n(o.merchantName);
    if (om == null) return false;
    for (final c in [_n(r.refundIssuer), _n(r.merchantName)]) {
      if (c != null && (c.contains(om) || om.contains(c))) return true;
    }
    return false;
  }

  /// Best order for [refund], or null. Order-id equality wins outright;
  /// otherwise merchant must match and the refund must not exceed the order.
  static OrderItem? match(RefundItem refund, List<OrderItem> orders) {
    final rid = _n(refund.orderId);
    if (rid != null) {
      for (final o in orders) {
        if (_n(o.orderId) == rid) return o;
      }
    }
    OrderItem? best;
    var bestScore = -1.0;
    for (final o in orders) {
      if (o.refundId != null && o.refundId != refund.id) continue;
      if (o.currency != refund.currency || o.amount == null) continue;
      if (!_sameMerchant(o, refund)) continue;
      if (refund.amount > o.amount! + 0.009) continue;
      final placed = o.placedAt, seen = refund.detectedAt;
      if (placed != null && seen != null) {
        if (placed.isAfter(seen)) continue;
        if (seen.difference(placed) > maxAge) continue;
      }
      final exact = (o.amount! - refund.amount).abs() < 0.01;
      final recency = placed == null || seen == null
          ? 0.0
          : 1 - seen.difference(placed).inDays / maxAge.inDays;
      final score = (exact ? 2.0 : 0.0) + recency;
      if (score > bestScore) {
        best = o;
        bestScore = score;
      }
    }
    return best;
  }

  /// Links every unlinked refund to its order and fills gaps in the refund
  /// (merchant, order id) from the order. Returns updated lists.
  static ({List<RefundItem> refunds, List<OrderItem> orders}) link(
    List<RefundItem> refunds,
    List<OrderItem> orders,
  ) {
    final ords = List<OrderItem>.of(orders);
    final outR = <RefundItem>[];
    for (final r in refunds) {
      var item = r;
      final existing =
          r.linkedOrderId == null ? null : ords.where((o) => o.id == r.linkedOrderId).firstOrNull;
      final o = existing ?? match(r, ords);
      if (o != null) {
        item = r.copyWith(
          linkedOrderId: o.id,
          orderId: r.orderId ?? o.orderId,
          refundIssuer: r.refundIssuer ?? o.merchantName,
        );
        final i = ords.indexWhere((x) => x.id == o.id);
        if (i >= 0 && ords[i].refundId != r.id) ords[i] = ords[i].copyWith(refundId: r.id);
      }
      outR.add(item);
    }
    return (refunds: outR, orders: ords);
  }
}

/// Merge scanned orders into stored ones, de-duplicating the same order seen
/// by SMS and email (same order id, or same merchant + amount on the same day).
class OrderMerger {
  OrderMerger._();

  static bool same(OrderItem a, OrderItem b) {
    if (a.id == b.id) return true;
    final oa = a.orderId?.trim().toLowerCase(), ob = b.orderId?.trim().toLowerCase();
    if (oa != null && ob != null && oa.isNotEmpty && ob.isNotEmpty) return oa == ob;
    if (a.amount == null || b.amount == null) return false;
    final da = a.placedAt, db = b.placedAt;
    return a.merchantName.toLowerCase() == b.merchantName.toLowerCase() &&
        a.currency == b.currency &&
        (a.amount! - b.amount!).abs() < 0.01 &&
        da != null &&
        db != null &&
        da.difference(db).abs() < const Duration(days: 1);
  }

  static List<OrderItem> merge(List<OrderItem> stored, List<OrderItem> incoming, Set<String> dismissed) {
    final work = List<OrderItem>.of(stored);
    for (final o in incoming) {
      if (dismissed.contains(o.id)) continue;
      final i = work.indexWhere((s) => same(s, o));
      if (i < 0) {
        work.add(o);
      } else {
        final s = work[i];
        work[i] = s.copyWith(
          orderId: s.orderId ?? o.orderId,
          amount: s.amount ?? o.amount,
          website: s.website ?? o.website,
          itemSummary: s.itemSummary ?? o.itemSummary,
        );
      }
    }
    work.sort((a, b) => (b.placedAt ?? DateTime(0)).compareTo(a.placedAt ?? DateTime(0)));
    return work;
  }
}
