import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/order_item.dart';
import '../models/refund_item.dart';
import 'order_service.dart';
import 'refund_storage_service.dart';

/// Persists tracked orders (encrypted, on device) and links them to refunds.
class OrderStorageService {
  static const _keyOrders = 'refundoo_orders_v1';

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  final RefundStorageService _refunds = RefundStorageService();

  Future<List<OrderItem>> loadOrders() async {
    final raw = await _storage.read(key: _keyOrders);
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => OrderItem.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveOrders(List<OrderItem> orders) =>
      _storage.write(key: _keyOrders, value: jsonEncode(orders.map((o) => o.toJson()).toList()));

  Future<OrderItem?> getById(String id) async {
    for (final o in await loadOrders()) {
      if (o.id == id) return o;
    }
    return null;
  }

  Future<void> add(OrderItem order) => mergeAndLink([order]);

  Future<void> archive(String id) => RefundStorageService.locked(() async {
        final all = await loadOrders();
        await saveOrders([for (final o in all) o.id == id ? o.copyWith(archived: true) : o]);
      });

  /// Merges scanned orders, then (re)links every refund to its order so that
  /// refunds pick up where they were bought and orders show their refund.
  /// Returns the stored orders.
  Future<List<OrderItem>> mergeAndLink(List<OrderItem> incoming) =>
      RefundStorageService.locked(() async {
        final merged = OrderMerger.merge(await loadOrders(), incoming, const {});
        final refunds = await _refunds.loadRefunds();
        final linked = OrderLinker.link(refunds, merged);
        await saveOrders(linked.orders);
        final changed = !_sameLinks(refunds, linked.refunds);
        if (changed) await _refunds.saveRefunds(linked.refunds);
        return linked.orders;
      });

  static bool _sameLinks(List<RefundItem> a, List<RefundItem> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].linkedOrderId != b[i].linkedOrderId ||
          a[i].orderId != b[i].orderId ||
          a[i].refundIssuer != b[i].refundIssuer) {
        return false;
      }
    }
    return true;
  }
}
