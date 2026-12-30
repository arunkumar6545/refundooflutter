import '../models/refund_item.dart';
import 'ml/refund_ml.dart';
import 'ml/refund_ml_engine.dart';

/// Detects refund-related content in raw SMS/email text.
/// Runs locally on device; no server storage.
class RefundDetectionService {
  /// [ml] overrides the app-wide on-device model (used by tests). When both are
  /// null the service behaves exactly like the original regex-only parser.
  RefundDetectionService({RefundMlEngine? ml}) : _ml = ml;

  final RefundMlEngine? _ml;
  RefundMlEngine? get _engine => _ml ?? RefundMl.instance;

  /// When the keyword list matches but the model is unsure, still accept the
  /// message if the model probability is at least this high. Tune with real data.
  static const double keywordAssistFloor = 0.35;

  static const _refundKeywords = [
    'refund',
    'refunded',
    'refunding',
    'reimbursement',
    'return processed',
    'money back',
    'credited back',
    'credit to your',
    'refund of',
    'refund has been',
    'refund initiated',
    'refund processed',
    'refund confirmation',
    'refund request approved',
  ];

  // Group 1 = currency prefix, Group 2 = numeric amount
  // Matches: $34.99 | Rs 499 | Rs.1,299.00 | INR 500 | ₹ 249 | €12 | £8.99 | ¥300
  static final _amountRegex = RegExp(
    r'(\$|Rs\.?\s*|INR\s*|₹\s*|€\s*|£\s*|¥\s*)(\d+(?:,\d{3})*(?:\.\d{2})?)',
    caseSensitive: false,
  );

  /// Mapping from raw detected prefix to a clean symbol.
  static String _normaliseCurrency(String raw) {
    final t = raw.trim().toUpperCase();
    if (t.startsWith('RS') || t == 'INR' || t == 'RUPEES' || t == '/-' || t == '₹') return '₹';
    if (t == '\$' || t == 'USD') return '\$';
    if (t == '€' || t == 'EUR') return '€';
    if (t == '£' || t == 'GBP') return '£';
    if (t == '¥') return '¥';
    return raw.trim();
  }

  /// Public wrapper: maps a raw currency token (`rs.`, `inr`, `usd`...) to a symbol.
  String normaliseCurrencyToken(String raw) => _normaliseCurrency(raw);

  static final _orderIdRegex = RegExp(
    r'(?:order|ref|reference|confirmation)\s*#?\s*(\d{4,})',
    caseSensitive: false,
  );

  // ── Bank name extraction ───────────────────────────────────────────────────
  static final _bankPatterns = <String, RegExp>{
    'HDFC Bank':    RegExp(r'\bhdfc\b',       caseSensitive: false),
    'SBI':          RegExp(r'\bsbi\b|\bstate bank\b', caseSensitive: false),
    'ICICI Bank':   RegExp(r'\bicici\b',       caseSensitive: false),
    'Axis Bank':    RegExp(r'\baxis\b',        caseSensitive: false),
    'Kotak Bank':   RegExp(r'\bkotak\b',       caseSensitive: false),
    'Yes Bank':     RegExp(r'\byes bank\b',    caseSensitive: false),
    'PNB':          RegExp(r'\bpnb\b|\bpunjab national\b', caseSensitive: false),
    'Canara Bank':  RegExp(r'\bcanara\b',      caseSensitive: false),
    'Union Bank':   RegExp(r'\bunion bank\b',  caseSensitive: false),
    'IDFC Bank':    RegExp(r'\bidfc\b',        caseSensitive: false),
    'Federal Bank': RegExp(r'\bfederal bank\b', caseSensitive: false),
    'RBL Bank':     RegExp(r'\brbl\b',         caseSensitive: false),
    'IndusInd Bank':RegExp(r'\bindusind\b',    caseSensitive: false),
    'Bank of Baroda':RegExp(r'\bbaroda\b|\bbob\b', caseSensitive: false),
    'Paytm Payments Bank': RegExp(r'\bpaytm payments bank\b', caseSensitive: false),
    'HSBC':         RegExp(r'\bhsbc\b',        caseSensitive: false),
    'Citi Bank':    RegExp(r'\bciti\b',        caseSensitive: false),
    'Chase':        RegExp(r'\bchase\b',       caseSensitive: false),
    'Bank of America': RegExp(r'\bbank of america\b|\bboa\b', caseSensitive: false),
    'Wells Fargo':  RegExp(r'\bwells fargo\b', caseSensitive: false),
    'Barclays':     RegExp(r'\bbarclays\b',    caseSensitive: false),
  };

  // ── Destination type extraction ────────────────────────────────────────────
  static final _destPatterns = <RefundDestination, RegExp>{
    RefundDestination.upi:         RegExp(r'\bupi\b|\bvpa\b|\bupi id\b', caseSensitive: false),
    RefundDestination.wallet:      RegExp(r'\bwallet\b|\bpaytm\b|\bphonepe\b|\bgpay\b|\bgoogle pay\b|\bamazon pay\b|\bmobikwik\b', caseSensitive: false),
    RefundDestination.creditCard:  RegExp(r'\bcredit card\b|\bcc\b', caseSensitive: false),
    RefundDestination.debitCard:   RegExp(r'\bdebit card\b|\bdc\b', caseSensitive: false),
    RefundDestination.bankAccount: RegExp(r'\bbank account\b|\bsavings account\b|\bcurrent account\b|\bneft\b|\bimps\b|\brtgs\b|\baccount ending\b|\baccount no\b', caseSensitive: false),
  };

  // ── Issuer / company extraction ────────────────────────────────────────────
  static const _issuers = [
    'Amazon', 'Flipkart', 'Myntra', 'Meesho', 'Nykaa', 'Ajio',
    'Zomato', 'Swiggy', 'Blinkit', 'BigBasket',
    'Ola', 'Uber', 'Rapido',
    'MakeMyTrip', 'GoIbibo', 'IRCTC', 'IndiGo', 'Air India',
    'BookMyShow', 'Netflix', 'Hotstar', 'Zee5', 'SonyLIV',
    'Jio', 'Airtel', 'Vi', 'BSNL',
    'Croma', 'Reliance Digital',
    'Paytm', 'PhonePe', 'Google Pay',
    'Apple', 'Google', 'Microsoft',
  ];

  String? extractBankName(String text) {
    for (final entry in _bankPatterns.entries) {
      if (entry.value.hasMatch(text)) return entry.key;
    }
    return null;
  }

  RefundDestination extractDestination(String text) {
    for (final entry in _destPatterns.entries) {
      if (entry.value.hasMatch(text)) return entry.key;
    }
    return RefundDestination.unknown;
  }

  String? extractIssuer(String sender, String body) {
    final combined = '$sender $body';
    for (final issuer in _issuers) {
      if (combined.toLowerCase().contains(issuer.toLowerCase())) return issuer;
    }
    // Fall back to sender cleaned up (remove country codes, digits, dashes)
    final cleaned = sender.replaceAll(RegExp(r'[^a-zA-Z\s]'), '').trim();
    if (cleaned.length >= 3) return cleaned;
    return null;
  }

  /// Returns true if the text likely describes a refund.
  bool looksLikeRefund(String text) {
    final lower = text.toLowerCase();
    return _refundKeywords.any((k) => lower.contains(k));
  }

  /// Tries to extract a refund amount from text. Returns null if none found.
  double? extractAmount(String text) {
    final match = _amountRegex.firstMatch(text);
    if (match == null) return null;
    final amountStr = match.group(2)?.replaceAll(',', '') ?? '';
    return double.tryParse(amountStr);
  }

  /// Detects the currency symbol from text. Returns '₹' as fallback.
  String extractCurrency(String text) {
    final match = _amountRegex.firstMatch(text);
    if (match == null) return '₹';
    return _normaliseCurrency(match.group(1) ?? '₹');
  }

  /// Tries to extract an order/reference ID.
  String? extractOrderId(String text) {
    final match = _orderIdRegex.firstMatch(text);
    return match?.group(1);
  }

  static final _futureCue = RegExp(
    r'will be|will reflect|will get|will come|will arrive|will reach|shortly|'
    r'expect|within\s+\d|in\s+\d+(?:\s*-\s*\d+)?\s+(?:business |working )?days|'
    r'eta\b|initiated|pending|approved and|being (?:processed|sent)|on its way|'
    r'once the item|if you',
    caseSensitive: false,
  );
  static final _doneCue = RegExp(
    r'has been (?:successfully )?(?:credited|refunded|reversed|returned|added)|'
    r'have been (?:credited|refunded|reversed)|was (?:credited|refunded|reversed)|'
    r'(?:successfully|already) (?:credited|refunded|reversed)|credited back|'
    r'refund (?:is )?(?:complete|completed)|credit alert|received from|'
    r'you have been refunded|we(?:.ve| have) (?:refunded|reversed|returned|credited)',
    caseSensitive: false,
  );

  /// Completed only when the message states the money has arrived and does not
  /// also promise it for later ("has been initiated ... will be credited").
  RefundStatus inferStatus(String text) {
    if (_doneCue.hasMatch(text) && !_futureCue.hasMatch(text)) {
      return RefundStatus.completed;
    }
    return RefundStatus.processing;
  }

  static final _etaRange = RegExp(
    r'(\d{1,2})\s*(?:-|–|to)\s*(\d{1,2})\s*(business|working)?\s*days?',
    caseSensitive: false,
  );
  static final _etaSingle = RegExp(
    r'(?:within|in|by|after|upto|up to|takes?)\s+(\d{1,2})\s*(business|working)?\s*days?',
    caseSensitive: false,
  );

  /// Parses promised timelines such as "within 5-7 business days" into calendar
  /// days (business days x 7/5, rounded up). Null when nothing is stated.
  int? extractEstimatedDays(String text) {
    final r = _etaRange.firstMatch(text);
    int? n;
    var business = false;
    if (r != null) {
      final a = int.parse(r.group(1)!), b = int.parse(r.group(2)!);
      n = a > b ? a : b;
      business = r.group(3) != null;
    } else {
      final m = _etaSingle.firstMatch(text);
      if (m != null) {
        n = int.parse(m.group(1)!);
        business = m.group(2) != null;
      }
    }
    if (n == null || n <= 0 || n > 60) return null;
    return business ? (n * 7 / 5).ceil() : n;
  }

  /// Infers category from sender or content (best-effort).
  RefundCategory? inferCategory(String sender, String body) {
    final combined = '${sender.toLowerCase()} ${body.toLowerCase()}';
    if (combined.contains('flight') ||
        combined.contains('airline') ||
        combined.contains('hotel') ||
        combined.contains('travel') ||
        combined.contains('delta') ||
        combined.contains('irctc') ||
        combined.contains('train') ||
        combined.contains('indigo') ||
        combined.contains('makemytrip') ||
        combined.contains('booking')) {
      return RefundCategory.travel;
    }
    if (combined.contains('amazon') ||
        combined.contains('flipkart') ||
        combined.contains('myntra') ||
        combined.contains('meesho') ||
        combined.contains('nykaa') ||
        combined.contains('retail') ||
        combined.contains('store') ||
        combined.contains('shipping') ||
        combined.contains('order')) {
      return RefundCategory.retail;
    }
    if (combined.contains('subscription') ||
        combined.contains('service') ||
        combined.contains('support') ||
        combined.contains('invoice') ||
        combined.contains('jio') ||
        combined.contains('airtel') ||
        combined.contains('recharge')) {
      return RefundCategory.services;
    }
    if (combined.contains('restaurant') ||
        combined.contains('delivery') ||
        combined.contains('food') ||
        combined.contains('zomato') ||
        combined.contains('swiggy') ||
        combined.contains('doordash') ||
        combined.contains('ubereats') ||
        combined.contains('grubhub')) {
      return RefundCategory.foodDining;
    }
    if (combined.contains('electronics') ||
        combined.contains('laptop') ||
        combined.contains('mobile') ||
        combined.contains('croma') ||
        combined.contains('reliance digital') ||
        combined.contains('tech') ||
        combined.contains('best buy')) {
      return RefundCategory.electronics;
    }
    if (combined.contains('ticket') ||
        combined.contains('movie') ||
        combined.contains('bookmyshow') ||
        combined.contains('streaming') ||
        combined.contains('netflix') ||
        combined.contains('hotstar') ||
        combined.contains('prime video') ||
        combined.contains('event') ||
        combined.contains('concert')) {
      return RefundCategory.entertainment;
    }
    return null;
  }

  /// Sanitizes a raw snippet before storage:
  /// - Removes OTP/CVV patterns (3–8 digit standalone numbers preceded by keywords)
  /// - Masks anything that looks like a full card/account number (12+ consecutive digits)
  /// - Truncates to 200 characters
  static String sanitizeSnippet(String raw) {
    var s = raw;
    // Mask long digit runs (card numbers, account numbers: 12–19 digits)
    s = s.replaceAllMapped(
      RegExp(r'\b(\d{12,19})\b'),
      (m) {
        final digits = m.group(1)!;
        return '${digits.substring(0, 4)}****${digits.substring(digits.length - 4)}';
      },
    );
    // Mask OTP context: "OTP is 123456" → "OTP is ****"
    s = s.replaceAll(
      RegExp(r'(?:otp|pin|password|passcode)\s*(?:is|:)?\s*\d{4,8}',
          caseSensitive: false),
      'OTP ****',
    );
    // Truncate
    if (s.length > 200) s = '${s.substring(0, 200)}...';
    return s;
  }

  /// Builds a RefundItem from raw message content (SMS or email body).
  /// [sender] is the display name / cleaned address.
  /// [senderAddress] is the raw address (phone number, short code, or email)
  /// used to deep-link back to the original message thread.
  RefundItem? parseRefund({
    required String id,
    required String sourceText,
    String? sender,
    String? senderAddress,
    required RefundSource source,
    DateTime? date,
  }) {
    final ml = _engine;
    final keyword = looksLikeRefund(sourceText);
    final bool isRefund;
    if (ml == null) {
      isRefund = keyword;
    } else {
      final p = ml.refundProbability(sourceText);
      isRefund = p >= ml.docThreshold || (keyword && p >= keywordAssistFloor);
    }
    if (!isRefund) return null;

    // ML picks the refund amount / order id out of several candidates using
    // surrounding context; regex remains the fallback when it is unsure.
    final mlAmount = ml?.extractAmount(sourceText);
    final amount = mlAmount?.value ?? extractAmount(sourceText);
    if (amount == null || amount <= 0 || amount > 9999999) return null;
    final currency = mlAmount != null
        ? _normaliseCurrency(mlAmount.currency)
        : extractCurrency(sourceText);
    final orderId = ml?.extractOrderId(sourceText) ?? extractOrderId(sourceText);
    final status = inferStatus(sourceText);
    final merchant = sender ?? 'Unknown';
    final category = inferCategory(merchant, sourceText);
    final bankName = extractBankName(sourceText);
    final destination = extractDestination(sourceText);
    final issuer = extractIssuer(merchant, sourceText);
    return RefundItem(
      id: id,
      merchantName: merchant,
      amount: amount,
      status: status,
      estimatedDays: extractEstimatedDays(sourceText),
      source: source,
      currency: currency,
      orderId: orderId,
      category: category,
      rawSnippet: sanitizeSnippet(sourceText),
      detectedAt: date ?? DateTime.now(),
      bankName: bankName,
      refundDestination: destination,
      refundIssuer: issuer,
      senderAddress: senderAddress ?? sender,
    );
  }
}
