import '../models/order_item.dart';
import '../models/refund_item.dart';

/// Output of one inbox scan: refunds and the purchases they may belong to.
class ScanResult {
  const ScanResult({this.refunds = const [], this.orders = const []});

  final List<RefundItem> refunds;
  final List<OrderItem> orders;

  static const empty = ScanResult();
}
