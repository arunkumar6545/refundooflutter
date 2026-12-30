import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/order_item.dart';
import '../models/refund_item.dart';
import 'auth_service.dart';
import 'ml/refund_ml.dart';
import 'order_service.dart';
import 'refund_detection_service.dart';
import 'scan_result.dart';

/// Scans Gmail inbox for refund-related emails (last 30 days only).
/// Uses the Gmail REST API with the access token from Google Sign-In.
class EmailScannerService {
  static const _keyEmailEnabled    = 'email_sync_enabled';
  // List of approved emails stored as JSON — PII so encrypted
  static const _secKeyApprovedEmails = 'email_sync_accounts_v2';
  // Legacy single-account key kept for migration read
  static const _secKeyApprovedEmail  = 'email_sync_account_sec';
  static const _gmailBase = 'https://gmail.googleapis.com/gmail/v1/users/me';

  static const _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  final RefundDetectionService _detector = RefundDetectionService();
  final OrderDetector _orderDetector = OrderDetector();
  final AuthService _auth = AuthService();

  Future<bool> get isEnabled async {
    final accounts = await approvedAccounts;
    return accounts.isNotEmpty;
  }

  /// Returns all approved email addresses (migrates legacy single-account entry).
  Future<List<String>> get approvedAccounts async {
    final raw = await _secureStorage.read(key: _secKeyApprovedEmails);
    if (raw != null) {
      try {
        return List<String>.from(jsonDecode(raw) as List);
      } catch (_) {}
    }
    // Migrate old single-account entry
    final legacy = await _secureStorage.read(key: _secKeyApprovedEmail);
    if (legacy != null && legacy.isNotEmpty) {
      await _saveAccounts([legacy]);
      await _secureStorage.delete(key: _secKeyApprovedEmail);
      return [legacy];
    }
    return [];
  }

  Future<void> _saveAccounts(List<String> accounts) async {
    await _secureStorage.write(
      key: _secKeyApprovedEmails,
      value: jsonEncode(accounts),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyEmailEnabled, accounts.isNotEmpty);
  }

  Future<void> addApprovedAccount(String email) async {
    final accounts = await approvedAccounts;
    if (!accounts.contains(email)) {
      accounts.add(email);
      await _saveAccounts(accounts);
    }
  }

  Future<void> removeApprovedAccount(String email) async {
    final accounts = await approvedAccounts;
    accounts.remove(email);
    await _saveAccounts(accounts);
  }

  /// Legacy helper kept for backward compat.
  Future<void> setEnabled(bool value, {String? accountEmail}) async {
    if (!value) {
      await _saveAccounts([]);
    } else if (accountEmail != null) {
      await addApprovedAccount(accountEmail);
    }
  }

  /// Legacy single-account getter — returns first approved account or null.
  Future<String?> get approvedAccount async {
    final list = await approvedAccounts;
    return list.isEmpty ? null : list.first;
  }

  static const _refundQuery =
      '(refund OR "amount credited" OR "money returned" OR "refund initiated" OR "refund processed" OR "cashback")';
  static const _orderQuery =
      '("order confirmed" OR "order placed" OR "thank you for your order" OR "order confirmation" OR "your order" OR "booking confirmed")';

  /// Refunds only (kept for existing callers).
  Future<List<RefundItem>> scanInbox() async => (await scanAll()).refunds;

  /// Scan Gmail (last 30 days) for refund emails and order confirmations.
  Future<ScanResult> scanAll() async {
    final account = _auth.currentUser;
    if (account == null) return ScanResult.empty;
    await RefundMl.ensureLoaded();

    try {
      final auth = await account.authentication;
      final token = auth.accessToken;
      if (token == null || token.isEmpty) return ScanResult.empty;

      final since = DateTime.now().subtract(const Duration(days: 30));
      final after =
          '${since.year}/${since.month.toString().padLeft(2, '0')}/${since.day.toString().padLeft(2, '0')}';

      final refunds = <RefundItem>[];
      final orders = <OrderItem>[];
      final seen = <String>{};

      for (final isOrderQuery in [false, true]) {
        final ids = await _listIds(
            token, Uri.encodeComponent('${isOrderQuery ? _orderQuery : _refundQuery} after:$after'));
        for (final id in ids) {
          if (!seen.add(id)) continue; // already handled by the other query
          final detail = await _fetch(token, id);
          if (detail == null) continue;

          // Cap body at 5 KB before passing to the parsers
          var body = _extractPlainText(detail);
          if (body.length > 5000) body = body.substring(0, 5000);
          if (body.isEmpty) continue;

          final dateMs = int.tryParse((detail['internalDate'] as String?) ?? '') ?? 0;
          final date =
              dateMs > 0 ? DateTime.fromMillisecondsSinceEpoch(dateMs) : DateTime.now();
          final senderAddr = _extractSender(detail);

          final refund = _detector.parseRefund(
            id: 'email_$id',
            sourceText: body,
            sender: senderAddr,
            senderAddress: senderAddr, // raw email address for deep-link
            source: RefundSource.email,
            date: date,
          );
          if (refund != null) {
            refunds.add(refund);
            continue;
          }
          final order = _orderDetector.parseOrder(
            id: 'email_order_$id',
            sourceText: body,
            sender: senderAddr,
            senderAddress: senderAddr,
            source: RefundSource.email,
            date: date,
          );
          if (order != null) orders.add(order);
        }
      }
      return ScanResult(refunds: refunds, orders: orders);
    } on http.ClientException {
      return ScanResult.empty;
    } catch (_) {
      return ScanResult.empty;
    }
  }

  /// Message ids matching [encodedQuery]; empty on any API problem.
  Future<List<String>> _listIds(String token, String encodedQuery) async {
    final resp = await http.get(
      Uri.parse('$_gmailBase/messages?q=$encodedQuery&maxResults=50'),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (resp.statusCode != 200) return []; // 401: token expired - user must re-auth
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final out = <String>[];
    for (final msg in (data['messages'] as List<dynamic>?) ?? const []) {
      final raw = msg['id'];
      if (raw is! String) continue;
      // Only accept well-formed alphanumeric message IDs from the API
      final id = raw.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '');
      if (id.isNotEmpty && id.length <= 64) out.add(id);
    }
    return out;
  }

  Future<Map<String, dynamic>?> _fetch(String token, String id) async {
    final resp = await http.get(
      Uri.parse('$_gmailBase/messages/$id?format=full'),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (resp.statusCode != 200) return null;
    try {
      return jsonDecode(resp.body) as Map<String, dynamic>;
    } on FormatException {
      return null;
    }
  }

  /// Extract plain-text body from a Gmail message payload.
  String _extractPlainText(Map<String, dynamic> message) {
    try {
      final payload = message['payload'] as Map<String, dynamic>?;
      if (payload == null) return '';

      // Check direct body
      final directData =
          (payload['body'] as Map<String, dynamic>?)?['data'] as String?;
      if (directData != null && directData.isNotEmpty) {
        return _decodeBase64(directData);
      }

      // Walk parts with depth limit to prevent stack-overflow via crafted payloads
      final parts = payload['parts'] as List<dynamic>? ?? [];
      return _walkParts(parts, depth: 0);
    } catch (_) {
      return '';
    }
  }

  String _walkParts(List<dynamic> parts, {required int depth}) {
    // Guard against deeply nested MIME structures (malicious or malformed emails)
    if (depth > 6) return '';
    for (final part in parts) {
      if (part is! Map<String, dynamic>) continue;
      final mime = part['mimeType'] as String? ?? '';
      if (mime == 'text/plain') {
        final data =
            (part['body'] as Map<String, dynamic>?)?['data'] as String?;
        if (data != null && data.isNotEmpty) return _decodeBase64(data);
      }
      // Recurse into multipart
      final subParts = part['parts'] as List<dynamic>?;
      if (subParts != null) {
        final result = _walkParts(subParts, depth: depth + 1);
        if (result.isNotEmpty) return result;
      }
    }
    return '';
  }

  String _decodeBase64(String data) {
    try {
      return utf8.decode(base64Url.decode(data));
    } on FormatException {
      return '';
    } catch (_) {
      return '';
    }
  }

  String _extractSender(Map<String, dynamic> message) {
    try {
      final headers =
          (message['payload']?['headers'] as List<dynamic>?) ?? [];
      for (final h in headers) {
        if (h is! Map<String, dynamic>) continue;
        if ((h['name'] as String?)?.toLowerCase() == 'from') {
          final raw = h['value'] as String? ?? '';
          // Strip display-name portion, keep only the email address part
          final emailMatch =
              RegExp(r'<([^>]+)>').firstMatch(raw);
          if (emailMatch != null) return emailMatch.group(1)!.trim();
          return raw.trim();
        }
      }
    } catch (_) {}
    return 'Email';
  }
}
