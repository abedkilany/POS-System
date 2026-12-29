import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

const MethodChannel _windowLifecycle = MethodChannel('ventio/window_lifecycle');
const StandardMethodCodec _codec = StandardMethodCodec();

Future<ByteData?> _nativeCall(String method) =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      _windowLifecycle.name,
      _codec.encodeMethodCall(MethodCall(method)),
      null,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'failed shutdown checkpoint still releases native close and preserves committed WAL data',
    (tester) async {
      final directory =
          await Directory.systemTemp.createTemp('audit-r17-a06-aux058-failure-');
      final databaseFile = File('${directory.path}/window-close.sqlite');
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      final reader = VentioDriftDatabase(NativeDatabase(databaseFile));
      var readerTransactionOpen = false;
      var fixtureClosed = false;
      addTearDown(() async {
        if (readerTransactionOpen) {
          try {
            await reader.customStatement('ROLLBACK');
          } catch (_) {
            // The test may already have released the reader before teardown.
          }
        }
        await reader.close();
        if (!fixtureClosed) await fixture.close();
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });

      await LocalDatabaseService.setString(
        'r17_a06_aux058_checkpoint_fixture',
        'before-reader-snapshot',
      );
      await reader.initializeFoundation();
      await reader.customStatement('BEGIN DEFERRED TRANSACTION');
      readerTransactionOpen = true;
      final snapshot = await reader.customSelect(
        "SELECT value FROM settings WHERE key = 'r17_a06_aux058_checkpoint_fixture'",
      ).getSingle();
      expect(snapshot.read<String>('value'), 'before-reader-snapshot');

      await LocalDatabaseService.setString(
        'r17_a06_aux058_checkpoint_fixture',
        'committed-in-wal-before-close',
      );
      final committed = await fixture.database.customSelect(
        "SELECT value FROM settings WHERE key = 'r17_a06_aux058_checkpoint_fixture'",
      ).getSingle();
      expect(committed.read<String>('value'), 'committed-in-wal-before-close');

      SqliteMigrationManager.useDatabaseForTesting(fixture.database);
      var allowCloseRequests = 0;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_windowLifecycle, (call) async {
        if (call.method == 'allowClose') allowCloseRequests++;
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(_windowLifecycle, null),
      );

      await tester.pumpWidget(const VentioApp());
      await tester.pumpAndSettle();
      await _nativeCall('requestClose');

      expect(allowCloseRequests, 1);
      expect(SqliteMigrationManager.database, isNull);
      expect(SqliteMigrationManager.lastError, isA<StateError>());

      await reader.customStatement('ROLLBACK');
      readerTransactionOpen = false;
      await tester.pumpWidget(const SizedBox.shrink());
      await LocalDatabaseService.resetForTesting();
      fixtureClosed = true;

      final reopened = VentioDriftDatabase(NativeDatabase(databaseFile));
      try {
        await reopened.initializeFoundation();
        final durable = await reopened.customSelect(
          "SELECT value FROM settings WHERE key = 'r17_a06_aux058_checkpoint_fixture'",
        ).getSingle();
        expect(durable.read<String>('value'), 'committed-in-wal-before-close');
        final integrity = await reopened.customSelect('PRAGMA integrity_check')
            .getSingle();
        expect(integrity.data.values.single, 'ok');
      } finally {
        await reopened.close();
      }
    },
  );
}
