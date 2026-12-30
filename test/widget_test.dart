import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refundoo/features/dashboard/tracking_insights.dart';
import 'package:refundoo/models/refund_item.dart';
import 'package:refundoo/services/refund_insights.dart';

RefundItem _r(String id, int ageDays, int eta) => RefundItem(
      id: id,
      merchantName: 'Amazon',
      amount: 499,
      status: RefundStatus.processing,
      source: RefundSource.sms,
      detectedAt: DateTime.now().subtract(Duration(days: ageDays)),
      estimatedDays: eta,
    );

Widget _host(List<RefundItem> items, {VoidCallback? onOverdue}) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: TrackingInsights(
            insights: RefundInsights(items),
            onOpen: (_) {},
            onShowOverdue: onOverdue ?? () {},
          ),
        ),
      ),
    );

void main() {
  testWidgets('shows next arrival and animates the ring to its value', (tester) async {
    await tester.pumpWidget(_host([_r('a', 2, 4)]));
    await tester.pumpAndSettle();
    expect(find.text('NEXT TO ARRIVE'), findsOneWidget);
    expect(find.textContaining('Amazon'), findsWidgets);
    expect(find.textContaining('due in 2 days'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
  });

  testWidgets('overdue banner appears and is tappable', (tester) async {
    var tapped = false;
    await tester.pumpWidget(_host([_r('late', 20, 5)], onOverdue: () => tapped = true));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('late'), findsWidgets);
    await tester.tap(find.textContaining('Tap to follow up'));
    expect(tapped, isTrue);
  });

  testWidgets('renders nothing when there is nothing to track', (tester) async {
    await tester.pumpWidget(_host([]));
    expect(find.text('NEXT TO ARRIVE'), findsNothing);
  });

  testWidgets('reduced motion renders the final state immediately', (tester) async {
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: _host([_r('a', 2, 4)]),
    ));
    await tester.pump();
    expect(find.text('50%'), findsOneWidget);
  });
}
