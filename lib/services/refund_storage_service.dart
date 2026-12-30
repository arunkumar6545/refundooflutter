import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/refund_item.dart';
import 'refund_merge.dart';

/// Persists all refund tracking data using encrypted storage (Android Keystore).
/// Nothing is sent to any server. All data stays on this device.
class RefundStorageService {
  static const String _keyRefunds    = 'refundoo_refund_items_v2';
  /// Tombstone set: IDs that were explicitly deleted by the user.
  /// mergeAndSave will never re-import items whose ID is in this set,
  /// so SMS/email false-positives do not resurface after deletion.
  static const String _keyDismissed  = 'refundoo_dismissed_ids_v1';

  // Use EncryptedSharedPreferences on Android (backed by Android Keystore).
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  Future<List<RefundItem>> loadRefunds() async {
    final jsonStr = await _storage.read(key: _keyRefunds);
    if (jsonStr == null || jsonStr.isEmpty) return [];
    try {
      final list = jsonDecode(jsonStr) as List<dynamic>;
      return list
          .map((e) => RefundItem.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveRefunds(List<RefundItem> items) async {
    final list = items.map((e) => e.toJson()).toList();
    await _storage.write(key: _keyRefunds, value: jsonEncode(list));
  }

  // Serialises read-modify-write cycles (splash scan + dashboard scan can overlap).
  static Future<void> _lock = Future.value();
  static Future<T> locked<T>(Future<T> Function() fn) {
    final run = _lock.then((_) => fn());
    _lock = run.then((_) {}, onError: (_) {});
    return run;
  }

  /// Merges freshly scanned items into storage and returns the updated list.
  /// See [RefundMerger]: user edits (notes, archive, manual completion) are never
  /// overwritten, status only moves forward, duplicates across SMS/email are
  /// folded together, and dismissed ids never come back.
  Future<List<RefundItem>> mergeAndSave(List<RefundItem> newItems) => locked(() async {
        final merged = RefundMerger.merge(
          await loadRefunds(),
          newItems,
          await loadDismissedIds(),
        );
        await saveRefunds(merged);
        return merged;
      });

  Future<RefundItem?> getRefundById(String id) async {
    final list = await loadRefunds();
    try {
      return list.firstWhere((r) => r.id == id);
    } catch (_) {
      return null;
    }
  }

  // ── Dismissed-ID tombstone ────────────────────────────────────────────────

  Future<Set<String>> loadDismissedIds() async {
    final raw = await _storage.read(key: _keyDismissed);
    if (raw == null || raw.isEmpty) return {};
    try {
      return Set<String>.from(jsonDecode(raw) as List<dynamic>);
    } catch (_) {
      return {};
    }
  }

  /// Marks [id] as permanently dismissed so mergeAndSave will never
  /// re-import it from SMS/email scans.
  Future<void> dismissRefund(String id) async {
    final ids = await loadDismissedIds();
    ids.add(id);
    await _storage.write(key: _keyDismissed, value: jsonEncode(ids.toList()));
  }

  /// Removes [id] from the dismissed set (lets it be re-scanned / re-added).
  Future<void> undismissRefund(String id) async {
    final ids = await loadDismissedIds();
    ids.remove(id);
    await _storage.write(key: _keyDismissed, value: jsonEncode(ids.toList()));
  }

  // ── Archive ───────────────────────────────────────────────────────────────

  /// Marks a single item as archived (right-swipe action).
  Future<void> archiveRefund(String id) async {
    final all = await loadRefunds();
    final updated = all
        .map((r) => r.id == id ? r.copyWith(archived: true) : r)
        .toList();
    await saveRefunds(updated);
  }

  /// Automatically archives any completed item whose [completedAt] is ≥ 1 day
  /// ago. Call this once on app launch / dashboard load.
  /// Returns the full updated list so callers can refresh their state.
  Future<List<RefundItem>> autoArchiveCompleted() async {
    final all = await loadRefunds();
    final now = DateTime.now();
    bool changed = false;
    final updated = all.map((r) {
      if (!r.archived &&
          r.status == RefundStatus.completed &&
          r.completedAt != null &&
          now.difference(r.completedAt!).inHours >= 24) {
        changed = true;
        return r.copyWith(archived: true);
      }
      return r;
    }).toList();
    if (changed) await saveRefunds(updated);
    return updated;
  }
}
