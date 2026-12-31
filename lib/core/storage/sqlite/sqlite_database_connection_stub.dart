import 'package:drift/drift.dart';

QueryExecutor openVentioSqliteConnection() {
  throw UnsupportedError(
      'SQLite/Drift local storage is not available on this platform yet.');
}

Future<String> captureNativeRecoveryCheckpoint(
    String operation, {required String sourcePath, Map<String, Object?> context = const {}}) async =>
    throw UnsupportedError('Physical SQLite recovery requires native storage.');

String? pendingFoundationRecoveryReceipt(String sourcePath) => null;
void acknowledgeFoundationRecoveryReceipt(String sourcePath, String captureId) {}
