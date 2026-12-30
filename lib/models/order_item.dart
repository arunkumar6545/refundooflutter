import 'refund_item.dart';

/// A purchase detected from an order-confirmation SMS/email (or added by hand).
/// Tracked separately from refunds so the user can always answer
/// "where did I buy this?". When a refund later matches an order, the order is
/// linked via [refundId] and surfaces in refund tracking.
class OrderItem {
  const OrderItem({
    required this.id,
    required this.merchantName,
    required this.source,
    this.orderId,
    this.amount,
    this.currency = '₹',
    this.placedAt,
    this.website,
    this.itemSummary,
    this.rawSnippet,
    this.senderAddress,
    this.refundId,
    this.archived = false,
  });

  final String id;

  /// Where it was bought, e.g. "Amazon", "Flipkart".
  final String merchantName;
  final RefundSource source;
  final String? orderId;
  final double? amount;
  final String currency;
  final DateTime? placedAt;

  /// Site/app domain when known (e.g. amazon.in), taken from the sender address.
  final String? website;
  final String? itemSummary;
  final String? rawSnippet;
  final String? senderAddress;

  /// Set when a refund has been matched to this order.
  final String? refundId;
  final bool archived;

  bool get hasRefund => refundId != null;

  String get formattedAmount =>
      amount == null ? '' : '$currency${amount!.toStringAsFixed(2)}';

  OrderItem copyWith({
    String? merchantName,
    String? orderId,
    double? amount,
    String? currency,
    DateTime? placedAt,
    String? website,
    String? itemSummary,
    String? refundId,
    bool? archived,
  }) =>
      OrderItem(
        id: id,
        merchantName: merchantName ?? this.merchantName,
        source: source,
        orderId: orderId ?? this.orderId,
        amount: amount ?? this.amount,
        currency: currency ?? this.currency,
        placedAt: placedAt ?? this.placedAt,
        website: website ?? this.website,
        itemSummary: itemSummary ?? this.itemSummary,
        rawSnippet: rawSnippet,
        senderAddress: senderAddress,
        refundId: refundId ?? this.refundId,
        archived: archived ?? this.archived,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'merchantName': merchantName,
        'source': source.name,
        'orderId': orderId,
        'amount': amount,
        'currency': currency,
        'placedAt': placedAt?.toIso8601String(),
        'website': website,
        'itemSummary': itemSummary,
        'rawSnippet': rawSnippet,
        'senderAddress': senderAddress,
        'refundId': refundId,
        'archived': archived,
      };

  factory OrderItem.fromJson(Map<String, dynamic> j) => OrderItem(
        id: j['id'] as String,
        merchantName: j['merchantName'] as String,
        source: RefundSource.values.byName(j['source'] as String),
        orderId: j['orderId'] as String?,
        amount: (j['amount'] as num?)?.toDouble(),
        currency: j['currency'] as String? ?? '₹',
        placedAt: j['placedAt'] != null ? DateTime.tryParse(j['placedAt'] as String) : null,
        website: j['website'] as String?,
        itemSummary: j['itemSummary'] as String?,
        rawSnippet: j['rawSnippet'] as String?,
        senderAddress: j['senderAddress'] as String?,
        refundId: j['refundId'] as String?,
        archived: j['archived'] as bool? ?? false,
      );
}
