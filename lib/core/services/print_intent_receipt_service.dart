import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'local_database_service.dart';
import 'print_service.dart';

/// Stores request identity and dispatch receipts in the local database. Physical printer completion remains outside the app's guarantee.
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
  /// explicit fresh intent is requested. Accepted commands retain their
  /// identity so reopening the caller can offer an explicit new print.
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
    final pending = _pendingRequestIds[key];
    if (!freshIntent && pending != null) return pending;
    final created = freshIntent
        ? _replaceRequestId(key, pending)
        : _loadOrCreateRequestId(key);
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
    await LocalDatabaseService.deleteString(key);
  }

  static bool isAccepted({
    required Map<String, String> scope,
    required String requestId,
    required String fingerprint,
  }) =>
      _matchingState(_receiptKey(scope, requestId.trim()), fingerprint) ==
      'accepted';

  static String _receiptKey(Map<String, String> scope, String cleanRequestId) {
    final canonicalScope = jsonEncode(<Object?>[
      for (final key in scope.keys.toList()..sort()) <String>[key, scope[key]!],
      cleanRequestId,
    ]);
    return
        'print_dispatch_receipt_v1_${sha256.convert(utf8.encode(canonicalScope))}';
  }

  static String? _matchingState(String key, String fingerprint) {
    final raw = LocalDatabaseService.getString(key);
    if (raw == null) return null;
    try {
      final receipt = jsonDecode(raw) as Map<String, dynamic>;
      if (receipt['version'] == 1 && receipt['fingerprint'] == fingerprint) {
        return receipt['state'] as String? ?? 'unknown';
      }
    } catch (_) {
      // Corrupt receipts leave dispatch outcome uncertain.
    }
    return 'unknown';
  }

  static bool isAccepted({
    required Map<String, String> scope,
    required String requestId,
    required String fingerprint,
  }) =>
      _matchingState(_receiptKey(scope, requestId.trim()), fingerprint) ==
      'accepted';

  static String _receiptKey(Map<String, String> scope, String cleanRequestId) {
    final canonicalScope = jsonEncode(<Object?>[
      for (final key in scope.keys.toList()..sort()) <String>[key, scope[key]!],
      cleanRequestId,
    ]);
    return
        'print_dispatch_receipt_v1_${sha256.convert(utf8.encode(canonicalScope))}';
  }

  static String? _matchingState(String key, String fingerprint) {
    final raw = LocalDatabaseService.getString(key);
    if (raw == null) return null;
    try {
      final receipt = jsonDecode(raw) as Map<String, dynamic>;
      if (receipt['version'] == 1 && receipt['fingerprint'] == fingerprint) {
        return receipt['state'] as String? ?? 'unknown';
      }
    } catch (_) {
      // Corrupt receipts leave dispatch outcome uncertain.
    }
    return 'unknown';
  }

  static Future<PrintDispatchOutcome> dispatch({
    required Map<String, String> scope,
    required String requestId,
    required String fingerprint,
    required Future<PrintDispatchOutcome> Function() send,
    bool classifySendExceptionsAsPreflight = false,
  }) async {
    final cleanRequestId = requestId.trim();
    if (cleanRequestId.isEmpty) {
      throw ArgumentError.value(requestId, 'requestId', 'Must not be empty.');
    }
    final receiptKey = _receiptKey(scope, cleanRequestId);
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
      send: send,
      classifySendExceptionsAsPreflight: classifySendExceptionsAsPreflight,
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
    required Future<PrintDispatchOutcome> Function() send,
    required bool classifySendExceptionsAsPreflight,
  }) async {
    final state = _matchingState(receiptKey, fingerprint);
    if (state != null) {
      return state == 'accepted'
          ? PrintDispatchOutcome.accepted
          : PrintDispatchOutcome.unknown;
    }

    try {
      await _writeReceipt(receiptKey, fingerprint, 'dispatching');
    } catch (_) {
      return PrintDispatchOutcome.unknown;
    }
    var sendReturned = false;
    try {
      final outcome = await send();
      sendReturned = true;
      if (outcome == PrintDispatchOutcome.rejected) {
        await LocalDatabaseService.deleteString(receiptKey);
        return outcome;
      }
      await _writeReceipt(
        receiptKey,
        fingerprint,
        outcome == PrintDispatchOutcome.accepted ? 'accepted' : 'unknown',
      );
      return outcome;
    } on PrintDispatchUnknown {
      await _writeUnknownReceipt(receiptKey, fingerprint);
      return PrintDispatchOutcome.unknown;
    } catch (_) {
      if (!sendReturned && classifySendExceptionsAsPreflight) {
        try {
          await LocalDatabaseService.deleteString(receiptKey);
        } catch (_) {
          return PrintDispatchOutcome.unknown;
        }
        rethrow;
      }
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
    final stored = LocalDatabaseService.getString(key);
    if (stored != null && stored.trim().isNotEmpty) return stored.trim();

    final preferences = await SharedPreferences.getInstance();
    final legacy = preferences.getString(key)?.trim();
    return _persistRequestId(
      key,
      legacy == null || legacy.isEmpty ? _newRequestId() : legacy,
    );
  }

  static Future<String> _replaceRequestId(
    String key,
    Future<String>? pending,
  ) async {
    if (pending != null) await pending;
    return _persistRequestId(key, _newRequestId());
  }

  static Future<String> _persistRequestId(String key, String requestId) async {
    await LocalDatabaseService.setString(key, requestId);
    if (LocalDatabaseService.getString(key) != requestId) {
      throw StateError('Could not persist the print request intent.');
    }
    return requestId;
  }

  static String _newRequestId() =>
      'print-${DateTime.now().microsecondsSinceEpoch}-${_random.nextInt(1 << 32).toRadixString(16)}';
}
