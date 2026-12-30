import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'local_database_service.dart';
import 'print_service.dart';

/// Stores request identity in preferences and dispatch receipts in business
/// SQLite. Physical printer completion remains outside the app's guarantee.
class PrintIntentReceiptService {
  static final Random _random = Random.secure();
  static final Map<String, Future<String>> _pendingRequestIds =
      <String, Future<String>>{};
  static final Map<String, Future<PrintDispatchOutcome>> _pendingDispatches =
      <String, Future<PrintDispatchOutcome>>{};
  static final Map<String, String> _pendingDispatchFingerprints =
      <String, String>{};

  static String fingerprintFor(Object? payload) =>
      sha256.convert(utf8.encode(jsonEncode(payload))).toString();

  static String _scopeKey(Map<String, String> scope) {
    final canonical = <String, String>{
      for (final key in scope.keys.toList()..sort()) key: scope[key]!,
    };
    return 'print_intent_v1_${sha256.convert(utf8.encode(jsonEncode(canonical)))}';
  }

  /// Reuses identity for the immutable action scope. The receipt separately
  /// binds the payload fingerprint, so changed content fails closed until an
  /// explicit fresh intent is requested.
  static Future<String> requestId({
    required Map<String, String> scope,
    required String fingerprint,
    bool freshIntent = false,
  }) async {
    if (fingerprint.trim().isEmpty) {
      throw ArgumentError.value(
        fingerprint,
        'fingerprint',
        'Must not be empty.',
      );
    }
    final key = _scopeKey(scope);
    if (freshIntent) {
      _pendingRequestIds.remove(key);
      final preferences = await SharedPreferences.getInstance();
      final requestId = _newRequestId();
      final stored = await preferences.setString(key, requestId);
      if (!stored) throw StateError('Could not persist the print request intent.');
      return requestId;
    }
    final pending = _pendingRequestIds[key];
    if (pending != null) return pending;
    final created = _loadOrCreateRequestId(key);
    _pendingRequestIds[key] = created;
    try {
      return await created;
    } finally {
      if (identical(_pendingRequestIds[key], created)) {
        _pendingRequestIds.remove(key);
      }
    }
  }

  static Future<void> clearRequestId({
    required Map<String, String> scope,
    required String fingerprint,
  }) async {
    if (fingerprint.trim().isEmpty) {
      throw ArgumentError.value(
        fingerprint,
        'fingerprint',
        'Must not be empty.',
      );
    }
    final key = _scopeKey(scope);
    final pending = _pendingRequestIds[key];
    if (pending != null) await pending;
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(key);
  }

  static Future<PrintDispatchOutcome> dispatch({
    required Map<String, String> scope,
    required String requestId,
    required String fingerprint,
    required Future<PrintDispatchOutcome> Function() send,
  }) async {
    final cleanRequestId = requestId.trim();
    if (cleanRequestId.isEmpty) {
      throw ArgumentError.value(requestId, 'requestId', 'Must not be empty.');
    }
    final canonicalScope = jsonEncode(<Object?>[
      for (final key in scope.keys.toList()..sort()) <String>[key, scope[key]!],
      cleanRequestId,
    ]);
    final receiptKey =
        'print_dispatch_receipt_v1_${sha256.convert(utf8.encode(canonicalScope))}';
    final requestScopeKey = _scopeKey(scope);
    final pending = _pendingDispatches[receiptKey];
    if (pending != null) {
      if (_pendingDispatchFingerprints[receiptKey] != fingerprint) {
        return PrintDispatchOutcome.unknown;
      }
      return pending;
    }
    _pendingDispatchFingerprints[receiptKey] = fingerprint;
    final operation = _dispatchWithReceipt(
      receiptKey: receiptKey,
      fingerprint: fingerprint,
      requestScopeKey: requestScopeKey,
      requestId: cleanRequestId,
      send: send,
    );
    _pendingDispatches[receiptKey] = operation;
    try {
      return await operation;
    } finally {
      if (identical(_pendingDispatches[receiptKey], operation)) {
        _pendingDispatches.remove(receiptKey);
        _pendingDispatchFingerprints.remove(receiptKey);
      }
    }
  }

  static Future<PrintDispatchOutcome> _dispatchWithReceipt({
    required String receiptKey,
    required String fingerprint,
    required String requestScopeKey,
    required String requestId,
    required Future<PrintDispatchOutcome> Function() send,
  }) async {
    final persisted = LocalDatabaseService.getString(receiptKey);
    if (persisted != null) {
      Map<String, dynamic> decoded;
      try {
        decoded = jsonDecode(persisted) as Map<String, dynamic>;
      } catch (_) {
        return PrintDispatchOutcome.unknown;
      }
      if (decoded['version'] != 1 || decoded['fingerprint'] != fingerprint) {
        return PrintDispatchOutcome.unknown;
      }
      switch (decoded['state']) {
        case 'accepted':
          await _clearRequestIdByKey(requestScopeKey, requestId);
          return PrintDispatchOutcome.accepted;
        case 'dispatching':
        case 'unknown':
          return PrintDispatchOutcome.unknown;
        default:
          return PrintDispatchOutcome.unknown;
      }
    }

    try {
      await _writeReceipt(receiptKey, fingerprint, 'dispatching');
    } catch (_) {
      return PrintDispatchOutcome.unknown;
    }
    try {
      final outcome = await send();
      if (outcome == PrintDispatchOutcome.rejected) {
        await LocalDatabaseService.deleteString(receiptKey);
        return outcome;
      }
      await _writeReceipt(
        receiptKey,
        fingerprint,
        outcome == PrintDispatchOutcome.accepted ? 'accepted' : 'unknown',
      );
      if (outcome == PrintDispatchOutcome.accepted) {
        await _clearRequestIdByKey(requestScopeKey, requestId);
      }
      return outcome;
    } on PrintDispatchUnknown {
      await _writeUnknownReceipt(receiptKey, fingerprint);
      return PrintDispatchOutcome.unknown;
    } catch (_) {
      await _writeUnknownReceipt(receiptKey, fingerprint);
      return PrintDispatchOutcome.unknown;
    }
  }

  static Future<void> _writeReceipt(
    String receiptKey,
    String fingerprint,
    String state,
  ) async {
    final value = jsonEncode(<String, Object>{
      'version': 1,
      'fingerprint': fingerprint,
      'state': state,
    });
    await LocalDatabaseService.setString(receiptKey, value);
    if (LocalDatabaseService.getString(receiptKey) != value) {
      throw StateError('Could not persist the print dispatch receipt.');
    }
  }

  static Future<void> _writeUnknownReceipt(
    String receiptKey,
    String fingerprint,
  ) async {
    try {
      await _writeReceipt(receiptKey, fingerprint, 'unknown');
    } catch (_) {
      // A durable dispatching marker remains fail-closed.
    }
  }

  static Future<String> _loadOrCreateRequestId(String key) async {
    final preferences = await SharedPreferences.getInstance();
    final existing = preferences.getString(key);
    if (existing?.trim().isNotEmpty == true) return existing!.trim();
    final requestId = _newRequestId();
    final stored = await preferences.setString(key, requestId);
    if (!stored) throw StateError('Could not persist the print request intent.');
    return requestId;
  }

  static String _newRequestId() =>
      'print-${DateTime.now().microsecondsSinceEpoch}-${_random.nextInt(1 << 32).toRadixString(16)}';

  static Future<void> _clearRequestIdByKey(
    String key,
    String expectedRequestId,
  ) async {
    final preferences = await SharedPreferences.getInstance();
    if (preferences.getString(key) == expectedRequestId) {
      await preferences.remove(key);
    }
  }
}
