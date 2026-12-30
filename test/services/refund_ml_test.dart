import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:refundoo/models/refund_item.dart';
import 'package:refundoo/services/ml/refund_ml_engine.dart';
import 'package:refundoo/services/refund_detection_service.dart';

/// The Python reference output (tools/ml/train.py) is the source of truth.
/// If these fail after changing features.py or refund_ml_engine.dart, the two
/// implementations have drifted apart.
void main() {
  final model = jsonDecode(File('assets/ml/refund_model.json').readAsStringSync())
      as Map<String, dynamic>;
  final parity = jsonDecode(File('test/fixtures/ml_parity.json').readAsStringSync())
      as Map<String, dynamic>;
  final cases = (parity['cases'] as List).cast<Map<String, dynamic>>();
  final engine = RefundMlEngine.fromJson(model);

  group('feature parity with Python', () {
    for (final c in cases) {
      final text = c['text'] as String;
      final label = text.length > 40 ? text.substring(0, 40) : text;

      test('doc features: $label', () {
        expect(RefundFeatures.docFeatures(text, engine.lexicon), (c['doc_idx'] as List).cast<int>());
      });

      test('amount candidates: $label', () {
        final cands = RefundFeatures.amountCandidates(text);
        final exp = (c['amount_cands'] as List).cast<Map<String, dynamic>>();
        expect(cands.length, exp.length);
        for (var i = 0; i < cands.length; i++) {
          expect(cands[i].start, exp[i]['start']);
          expect(cands[i].end, exp[i]['end']);
          expect(cands[i].value, closeTo((exp[i]['value'] as num).toDouble(), 1e-9));
          expect(RefundFeatures.amountFeatures(text, cands, i),
              (exp[i]['idx'] as List).cast<int>());
        }
      });

      test('order candidates: $label', () {
        final amounts = RefundFeatures.amountCandidates(text);
        final cands = RefundFeatures.orderCandidates(text, amounts);
        final exp = (c['order_cands'] as List).cast<Map<String, dynamic>>();
        expect(cands.map((e) => e.text).toList(), exp.map((e) => e['text']).toList());
        for (var i = 0; i < cands.length; i++) {
          expect(RefundFeatures.orderFeatures(text, cands, i),
              (exp[i]['idx'] as List).cast<int>());
        }
      });

      test('prediction: $label', () {
        final p = engine.predict(text);
        expect(p.refundProbability, closeTo((c['p_refund'] as num).toDouble(), 1e-4));
        expect(p.amount?.value, c['amount'] == null ? isNull : closeTo((c['amount'] as num).toDouble(), 1e-9));
        expect(p.orderId, c['order']);
      });
    }
  });

  group('RefundDetectionService with ML', () {
    final withMl = RefundDetectionService(ml: engine);
    final regexOnly = RefundDetectionService();

    RefundItem? parse(RefundDetectionService s, String text) => s.parseRefund(
          id: 't',
          sourceText: text,
          sender: 'AMAZON',
          source: RefundSource.sms,
        );

    test('picks the refund amount, not the first amount in the message', () {
      const text = 'Order total was Rs 1,999. Refund amount: Rs 1,499.50 credited to your card.';
      expect(parse(regexOnly, text)?.amount, 1999.0); // old behaviour: wrong
      expect(parse(withMl, text)?.amount, 1499.5);
    });

    test('Indian digit grouping', () {
      final item = parse(withMl, 'Refund of ₹1,29,999.00 for order OD123456789012 is processed.');
      expect(item?.amount, 129999.0);
      expect(item?.orderId, 'OD123456789012');
    });

    test('alphanumeric order ids', () {
      final item = parse(withMl, 'Refund initiated for order ORD-2025-9981. Amount INR 799.');
      expect(item?.orderId, 'ORD-2025-9981');
      expect(item?.amount, 799.0);
    });

    test('still rejects OTP messages', () {
      expect(parse(withMl, 'Your OTP is 123456. Do not share.'), isNull);
    });

    test('without a model behaves exactly like the regex parser', () {
      final item = parse(regexOnly, 'Your refund of Rs 499 has been processed.');
      expect(item?.amount, 499.0);
    });
  });
}
