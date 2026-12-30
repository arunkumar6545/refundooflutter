import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import 'refund_ml_engine.dart';

/// Loads the bundled on-device model once and exposes it app-wide.
/// If loading fails (missing/incompatible asset) [instance] stays null and the
/// app silently falls back to the regex parser.
class RefundMl {
  RefundMl._();

  static const assetPath = 'assets/ml/refund_model.json';

  static RefundMlEngine? instance;
  static Future<void>? _loading;

  static Future<void> ensureLoaded({AssetBundle? bundle}) {
    if (instance != null) return Future.value();
    return _loading ??= _load(bundle ?? rootBundle).whenComplete(() => _loading = null);
  }

  static Future<void> _load(AssetBundle bundle) async {
    try {
      final raw = await bundle.loadString(assetPath);
      instance = RefundMlEngine.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (e) {
      debugPrint('RefundMl: model unavailable, using regex fallback ($e)');
    }
  }
}
