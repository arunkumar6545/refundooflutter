import 'dart:io';

import 'package:permission_handler/permission_handler.dart';
import 'package:telephony/telephony.dart';

import '../models/order_item.dart';
import '../models/refund_item.dart';
import 'ml/refund_ml.dart';
import 'order_service.dart';
import 'scan_result.dart';
import 'refund_detection_service.dart';

/// Scans SMS inbox for refund-related messages.
/// Android only; iOS does not allow reading SMS.
class SmsScannerService {
  final RefundDetectionService _detection = RefundDetectionService();
  final OrderDetector _orders = OrderDetector();
  final Telephony _telephony = Telephony.instance;

  /// Only look this far back; refunds and orders older than this are not useful
  /// and scanning a whole multi-year inbox makes launch slow.
  static const Duration lookback = Duration(days: 180);

  Future<bool> requestPermission() async {
    if (!Platform.isAndroid) return false;
    final status = await Permission.sms.status;
    if (status.isGranted) return true;
    return await Permission.sms.request().isGranted;
  }

  Future<bool> get hasPermission async {
    if (!Platform.isAndroid) return false;
    return await Permission.sms.isGranted;
  }

  /// Refunds only (kept for existing callers).
  Future<List<RefundItem>> scanInbox() async => (await scanAll()).refunds;

  /// Scans the last [lookback] of SMS for refunds and order confirmations.
  Future<ScanResult> scanAll() async {
    if (!Platform.isAndroid) return ScanResult.empty;
    final granted = await requestPermission();
    if (!granted) return ScanResult.empty;
    await RefundMl.ensureLoaded();

    final refunds = <RefundItem>[];
    final orders = <OrderItem>[];
    try {
      final since = DateTime.now().subtract(lookback).millisecondsSinceEpoch;
      final messages = await _telephony.getInboxSms(
        columns: [SmsColumn.ID, SmsColumn.ADDRESS, SmsColumn.BODY, SmsColumn.DATE],
        filter: SmsFilter.where(SmsColumn.DATE).greaterThan(since.toString()),
        sortOrder: [OrderBy(SmsColumn.DATE, sort: Sort.DESC)],
      );
      for (final msg in messages) {
        final body = msg.body ?? '';
        if (body.isEmpty) continue;
        final sender = msg.address ?? 'Unknown';
        final id = msg.id ?? msg.date ?? body.hashCode;
        final date = msg.date != null
            ? DateTime.fromMillisecondsSinceEpoch(msg.date!)
            : DateTime.now();
        final refund = _detection.parseRefund(
          id: 'sms_$id',
          sourceText: body,
          sender: sender,
          senderAddress: msg.address, // raw phone / short-code for deep-link
          source: RefundSource.sms,
          date: date,
        );
        if (refund != null) {
          refunds.add(refund);
          continue; // a refund message is never also an order
        }
        final order = _orders.parseOrder(
          id: 'sms_order_$id',
          sourceText: body,
          sender: sender,
          senderAddress: msg.address,
          source: RefundSource.sms,
          date: date,
        );
        if (order != null) orders.add(order);
      }
    } catch (_) {
      // SMS read failed silently - user will see 0 new results
    }
    return ScanResult(refunds: refunds, orders: orders);
  }
}
