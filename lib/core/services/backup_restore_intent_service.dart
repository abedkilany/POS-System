import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'local_database_service.dart';

/// Persists one user-confirmed archive/section selection until the restore
/// boundary acknowledges its durable receipt.
class BackupRestoreIntentService {
  BackupRestoreIntentService._();

  static const String pendingKey = 'backup_restore_pending_intent_v1';
  static const String receiptKey = 'backup_restore_completed_intents_v1';
  static const String _alphabet =
      'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';

  static String fingerprint(
    String rawJson,
    Set<String>? selectedSectionIds,
  ) {
    List<String>? sections;
    if (selectedSectionIds != null) {
      sections = selectedSectionIds.toList()..sort();
    }
    return sha256
        .convert(utf8.encode(jsonEncode(<Object?>[rawJson, sections])))
        .toString();
  }

  static Future<String> prepare(
    String rawJson,
    Set<String>? selectedSectionIds,
  ) async {
    final digest = fingerprint(rawJson, selectedSectionIds);
    List<String>? sections;
    if (selectedSectionIds != null) {
      sections = selectedSectionIds.toList()..sort();
    }
    final pendingRaw = LocalDatabaseService.getString(pendingKey) ?? '';
    if (pendingRaw.isNotEmpty) {
      try {
        final pending = jsonDecode(pendingRaw) as Map<String, dynamic>;
        if (pending['fingerprint'] == digest &&
            jsonEncode(pending['sections']) == jsonEncode(sections)) {
          final id = pending['id']?.toString().trim() ?? '';
          if (id.isNotEmpty) return id;
        }
      } catch (_) {
        // Replace malformed pending intent metadata with a fresh scoped intent.
      }
    }

    final random = Random.secure();
    final id = 'restore-${DateTime.now().toUtc().microsecondsSinceEpoch}-'
        '${List.generate(20, (_) => _alphabet[random.nextInt(_alphabet.length)]).join()}';
    await LocalDatabaseService.setString(
      pendingKey,
      jsonEncode(<String, Object?>{
        'id': id,
        'fingerprint': digest,
        'sections': sections,
      }),
    );
    return id;
  }

  static Future<void> complete(String intentId) async {
    final pendingRaw = LocalDatabaseService.getString(pendingKey) ?? '';
    if (pendingRaw.isEmpty) return;
    try {
      final pending = jsonDecode(pendingRaw) as Map<String, dynamic>;
      if (pending['id']?.toString().trim() == intentId.trim()) {
        await LocalDatabaseService.deleteString(pendingKey);
      }
    } catch (_) {
      // A malformed pending intent remains available for explicit replacement.
    }
  }
}
