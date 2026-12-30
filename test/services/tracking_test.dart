import 'package:flutter_test/flutter_test.dart';
import 'package:refundoo/models/order_item.dart';
import 'package:refundoo/models/refund_item.dart';
import 'package:refundoo/services/order_service.dart';
import 'package:refundoo/services/refund_detection_service.dart';
import 'package:refundoo/services/refund_insights.dart';
import 'package:refundoo/services/refund_merge.dart';

RefundItem refund(
  String id, {
  double amount = 499,
  RefundStatus status = RefundStatus.processing,
  String? orderId,
  String? sender = 'AMZN',
  String? issuer,
  DateTime? at,
  int? estimatedDays,
  bool archived = false,
  List<RefundNote> notes = const [],
}) =>
    RefundItem(
      id: id,
      merchantName: 'Amazon',
      amount: amount,
      status: status,
      source: RefundSource.sms,
      orderId: orderId,
      senderAddress: sender,
      refundIssuer: issuer,
      detectedAt: at ?? DateTime(2026, 12, 1),
      estimatedDays: estimatedDays,
      archived: archived,
      notes: notes,
    );

void main() {
  final det = RefundDetectionService();

  group('status + ETA parsing', () {
    test('initiated message stays processing and captures the ETA', () {
      final item = det.parseRefund(
        id: 'a',
        sourceText: 'Refund of Rs 499 initiated for order 123456. Will reflect within 5-7 business days.',
        sender: 'Amazon',
        source: RefundSource.sms,
      );
      expect(item!.status, RefundStatus.processing);
      expect(item.estimatedDays, 10); // 7 business days -> 10 calendar days
    });

    test('credited message is completed', () {
      final item = det.parseRefund(
        id: 'b',
        sourceText: 'Rs 499 has been credited back to your account as refund for order 123456.',
        sender: 'Amazon',
        source: RefundSource.sms,
      );
      expect(item!.status, RefundStatus.completed);
    });

    test('"has been credited ... within 3 days" promise is not completed', () {
      expect(
        det.inferStatus('Your refund has been initiated and will be credited within 3 days'),
        RefundStatus.processing,
      );
    });

    test('extractEstimatedDays', () {
      expect(det.extractEstimatedDays('within 3 days'), 3);
      expect(det.extractEstimatedDays('in 5 to 7 days'), 7);
      expect(det.extractEstimatedDays('no timeline here'), isNull);
      expect(det.extractEstimatedDays('within 400 days'), isNull);
    });
  });

  group('RefundMerger', () {
    test('rescan never overwrites notes, archive or manual completion', () {
      final stored = refund('x',
              orderId: '111111', archived: true, notes: [
        RefundNote(id: '1', text: 'called support', createdAt: DateTime(2026, 12, 2)),
      ])
          .copyWith(manuallyCompleted: true, status: RefundStatus.completed);
      final merged = RefundMerger.merge([stored], [refund('x', orderId: '111111')], {});
      expect(merged, hasLength(1));
      expect(merged.single.archived, isTrue);
      expect(merged.single.notes, hasLength(1));
      expect(merged.single.status, RefundStatus.completed);
    });

    test('status only moves forward', () {
      final stored = refund('x', status: RefundStatus.completed);
      final merged = RefundMerger.merge([stored], [refund('x')], {});
      expect(merged.single.status, RefundStatus.completed);
    });

    test('"initiated" then "credited" SMS fold into one refund and complete it', () {
      final first = refund('sms1', orderId: '999999', at: DateTime(2026, 12, 1));
      final second = refund('sms2',
          orderId: '999999', status: RefundStatus.completed, at: DateTime(2026, 12, 4));
      final merged = RefundMerger.merge([first], [second], {});
      expect(merged, hasLength(1));
      expect(merged.single.id, 'sms1');
      expect(merged.single.status, RefundStatus.completed);
      expect(merged.single.completedAt, isNotNull);
      expect(merged.single.detectedAt, DateTime(2026, 12, 1)); // earliest sighting kept
    });

    test('same amount but different order ids stays separate', () {
      final merged = RefundMerger.merge(
          [refund('a', orderId: '111111')], [refund('b', orderId: '222222')], {});
      expect(merged, hasLength(2));
    });

    test('dismissed ids never come back', () {
      expect(RefundMerger.merge([], [refund('gone')], {'gone'}), isEmpty);
    });
  });

  group('orders', () {
    final orders = OrderDetector();

    test('detects an order confirmation and extracts id, total and shop', () {
      final o = orders.parseOrder(
        id: 'o1',
        sourceText: 'Thank you for your order! Order ID: 402-1234567-8901234. Order total Rs 1,299.00. Arriving Friday. - Amazon',
        sender: 'AMAZON',
        senderAddress: 'order-update@amazon.in',
        source: RefundSource.email,
        date: DateTime(2026, 11, 20),
      );
      expect(o, isNotNull);
      expect(o!.orderId, '402-1234567-8901234');
      expect(o.amount, 1299.0);
      expect(o.merchantName, 'Amazon');
      expect(o.website, 'amazon.in');
    });

    test('ignores OTPs, debit alerts and refund messages', () {
      Object? parse(String t) => orders.parseOrder(
          id: 'x', sourceText: t, sender: 'BANK', source: RefundSource.sms);
      expect(parse('Your OTP for order 123456 is 998877'), isNull);
      expect(parse('Rs 500 debited from your a/c XX1234 on 12-05-24'), isNull);
      expect(parse('Refund of Rs 499 initiated for order 123456'), isNull);
    });

    test('websiteFromAddress strips subdomains and handles co.uk style', () {
      expect(OrderDetector.websiteFromAddress('no-reply@mail.flipkart.com'), 'flipkart.com');
      expect(OrderDetector.websiteFromAddress('a@orders.shop.co.uk'), 'shop.co.uk');
      expect(OrderDetector.websiteFromAddress('+919999999999'), isNull);
    });

    final order = OrderItem(
      id: 'o1',
      merchantName: 'Amazon',
      source: RefundSource.email,
      orderId: '402-1234567-8901234',
      amount: 1299,
      placedAt: DateTime(2026, 11, 20),
    );

    test('refund links to its order by order id and picks up the shop', () {
      final r = refund('r1', orderId: '402-1234567-8901234', sender: '+9199', amount: 100);
      final linked = OrderLinker.link([r], [order]);
      expect(linked.refunds.single.linkedOrderId, 'o1');
      expect(linked.orders.single.refundId, 'r1');
      expect(linked.refunds.single.refundIssuer, 'Amazon');
    });

    test('with no order id, links by shop + amount (partial refund allowed)', () {
      final r = refund('r2', amount: 499, at: DateTime(2026, 12, 1));
      expect(OrderLinker.match(r, [order])?.id, 'o1');
    });

    test('does not link a refund larger than the order, or a different shop', () {
      expect(OrderLinker.match(refund('r3', amount: 5000), [order]), isNull);
      final other = RefundItem(
          id: 'r4',
          merchantName: 'Flipkart',
          amount: 499,
          status: RefundStatus.processing,
          source: RefundSource.sms,
          detectedAt: DateTime(2026, 12, 1));
      expect(OrderLinker.match(other, [order]), isNull);
    });

    test('same order seen by SMS and email is stored once', () {
      final dup = OrderItem(
          id: 'o2',
          merchantName: 'Amazon',
          source: RefundSource.sms,
          orderId: '402-1234567-8901234',
          website: 'amazon.in');
      final merged = OrderMerger.merge([order], [dup], {});
      expect(merged, hasLength(1));
      expect(merged.single.website, 'amazon.in');
    });
  });

  group('RefundInsights', () {
    final now = DateTime(2026, 12, 10);

    test('pending totals are kept per currency', () {
      final usd = refund('u', amount: 10).copyWith(currency: '\$');
      final ins = RefundInsights([refund('i', amount: 500).copyWith(currency: '₹'), usd], now: now);
      expect(ins.pendingByCurrency, {'₹': 500.0, '\$': 10.0});
    });

    test('overdue refunds are detected and archived ones are ignored', () {
      final late = refund('l', at: DateTime.now().subtract(const Duration(days: 20)), estimatedDays: 5);
      final hidden = refund('h',
          at: DateTime.now().subtract(const Duration(days: 20)), estimatedDays: 5, archived: true);
      final ins = RefundInsights([late, hidden]);
      expect(ins.overdue.map((r) => r.id), ['l']);
    });

    test('next arrival is the soonest non-overdue pending refund', () {
      final soon = refund('s', at: DateTime.now().subtract(const Duration(days: 4)), estimatedDays: 5);
      final later = refund('t', at: DateTime.now().subtract(const Duration(days: 1)), estimatedDays: 9);
      expect(RefundInsights([later, soon]).nextArrival!.id, 's');
    });

    test('progress runs 0..1 and is 1 when completed', () {
      final r = refund('p', at: DateTime(2026, 12, 1), estimatedDays: 10);
      expect(RefundInsights.progress(r, DateTime(2026, 12, 6)), closeTo(0.5, 0.01));
      expect(RefundInsights.progress(r.copyWith(status: RefundStatus.completed), now), 1);
    });
  });
}
