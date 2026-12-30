import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists non-secret request identity metadata so an admin action can replay
/// the same idempotency key after the page or process is reopened.
class AdminMutationIntentStore {
  static final Random _random = Random.secure();
  static final Map<String, Future<String>> _pendingRequestIds =
      <String, Future<String>>{};

  static String fingerprintFor(Object? payload) =>
      sha256.convert(utf8.encode(jsonEncode(payload))).toString();

  static String _storageKey({
    required String adminAccountId,
    required String operation,
    required String targetAccountId,
    required String payloadFingerprint,
  }) {
    final scope = jsonEncode(<String>[
      adminAccountId.trim(),
      operation.trim(),
      targetAccountId.trim(),
      payloadFingerprint.trim(),
    ]);
    return 'admin_mutation_intent_v1_${sha256.convert(utf8.encode(scope))}';
  }

  static Future<String> requestId({
    required String adminAccountId,
    required String operation,
    required String targetAccountId,
    required String payloadFingerprint,
  }) async {
    if (adminAccountId.trim().isEmpty ||
        operation.trim().isEmpty ||
        targetAccountId.trim().isEmpty ||
        payloadFingerprint.trim().isEmpty) {
      throw ArgumentError('Admin request intent scope must be complete.');
    }
    final key = _storageKey(
      adminAccountId: adminAccountId,
      operation: operation,
      targetAccountId: targetAccountId,
      payloadFingerprint: payloadFingerprint,
    );
    final pending = _pendingRequestIds[key];
    if (pending != null) return pending;
    final created = _loadOrCreate(key);
    _pendingRequestIds[key] = created;
    try {
      return await created;
    } finally {
      if (identical(_pendingRequestIds[key], created)) {
        _pendingRequestIds.remove(key);
      }
    }
  }

  static Future<void> clear({
    required String adminAccountId,
    required String operation,
    required String targetAccountId,
    required String payloadFingerprint,
  }) async {
    if (adminAccountId.trim().isEmpty ||
        operation.trim().isEmpty ||
        targetAccountId.trim().isEmpty ||
        payloadFingerprint.trim().isEmpty) {
      return;
    }
    final key = _storageKey(
      adminAccountId: adminAccountId,
      operation: operation,
      targetAccountId: targetAccountId,
      payloadFingerprint: payloadFingerprint,
    );
    final pending = _pendingRequestIds[key];
    if (pending != null) await pending;
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(key);
  }

  static Future<String> _loadOrCreate(String key) async {
    final preferences = await SharedPreferences.getInstance();
    final existing = preferences.getString(key);
    if (existing?.trim().isNotEmpty == true) return existing!.trim();
    final requestId =
        'adm-${DateTime.now().microsecondsSinceEpoch}-${_random.nextInt(1 << 32).toRadixString(16)}';
    final stored = await preferences.setString(key, requestId);
    if (!stored) {
      throw StateError('Could not persist the admin request intent.');
    }
    return requestId;
  }
}
