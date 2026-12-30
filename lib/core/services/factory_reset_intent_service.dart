import 'dart:math';

import 'local_database_service.dart';

/// Keeps one confirmed local factory-reset intent stable until the caller
/// acknowledges its durable receipt. This lets an interrupted UI retry the
/// same reset after identity rotation or process restart.
class FactoryResetIntentService {
  FactoryResetIntentService._();

  static const String _pendingIntentKey =
      'factory_reset_pending_operation_v1';
  static const String _alphabet =
      'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';

  static Future<String> prepare() async {
    final pending =
        LocalDatabaseService.getString(_pendingIntentKey)?.trim() ?? '';
    if (pending.isNotEmpty) return pending;
    final random = Random.secure();
    final operationId =
        'factory-reset-${DateTime.now().toUtc().microsecondsSinceEpoch}-'
        '${List.generate(20, (_) => _alphabet[random.nextInt(_alphabet.length)]).join()}';
    await LocalDatabaseService.setString(_pendingIntentKey, operationId);
    return operationId;
  }

  static Future<void> complete(String operationId) async {
    final pending =
        LocalDatabaseService.getString(_pendingIntentKey)?.trim() ?? '';
    if (pending == operationId.trim()) {
      await LocalDatabaseService.deleteString(_pendingIntentKey);
    }
  }
}
