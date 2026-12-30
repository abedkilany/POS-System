import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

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

  Future<void> authenticate(M03Fixture fixture) =>
      fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r18-a05-aux058-actor',
          fullName: 'R18 A05 shutdown actor',
          username: 'r18-a05-shutdown-actor',
          passwordHash: '',
          roleId: 'r18-a05-shutdown-role',
        ),
        currentRole: 'r18-a05-shutdown-role',
        permissions: {AppPermission.settingsManage},
        rememberLogin: false,
      );

  testWidgets(
    'AUX-058: overlapping close requests share one drain and injected store remains externally owned',
    (tester) async {
      final fixture = await tester.runAsync(M03Fixture.open);
      final readyToRelease = Completer<void>();
      final release = Completer<void>();
      final writerEntered = Completer<void>();
      final releaseWriter = Completer<void>();
      var pendingWriterCompleted = false;
      var writerCompletedAtAllowClose = false;
      var allowCloseCount = 0;
      addTearDown(() async {
        if (!release.isCompleted) release.complete();
        if (!releaseWriter.isCompleted) releaseWriter.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        await fixture!.close();
      });
      SqliteMigrationManager.useDatabaseForTesting(fixture!.database);
      await fixture!.database.customStatement(
        'CREATE TABLE graceful_close_probe (id TEXT PRIMARY KEY, value TEXT NOT NULL)',
      );
      await fixture!.database.customStatement(
        "INSERT INTO graceful_close_probe (id, value) VALUES ('committed', 'kept')",
      );
      await authenticate(fixture!);
      expect(fixture!.store.security.activeUser?.id, 'r18-a05-aux058-actor');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_windowLifecycle, (call) async {
        if (call.method == 'allowClose') {
          allowCloseCount++;
          writerCompletedAtAllowClose = pendingWriterCompleted;
          if (!readyToRelease.isCompleted) readyToRelease.complete();
          await release.future;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(_windowLifecycle, null),
      );

      await tester.pumpWidget(VentioApp(store: fixture!.store));
      await tester.pump();

      // Hold the same Drift connection inside a controllable write boundary,
      // then enqueue a real scalar write before asking the app to close. The
      // close path must let that writer finish before its final checkpoint and
      // native allowClose callback.
      final transaction = fixture!.database.transaction(() async {
        if (!writerEntered.isCompleted) writerEntered.complete();
        await releaseWriter.future;
      });
      await writerEntered.future;
      final pendingWrite = LocalDatabaseService.setString(
        'r18_aux058_pending_writer',
        'committed-before-close',
      ).then((_) => pendingWriterCompleted = true);
      final first = _nativeCall('requestClose');
      await tester.pump();
      expect(allowCloseCount, 0);
      expect(pendingWriterCompleted, isFalse);
      releaseWriter.complete();
      await transaction;
      await pendingWrite;
      await readyToRelease.future;
      final second = _nativeCall('requestClose');
      expect(allowCloseCount, 1);
      expect(writerCompletedAtAllowClose, isTrue);
      final committedWriter = await fixture!.database.customSelect(
        "SELECT value FROM local_key_values "
        "WHERE key = 'r18_aux058_pending_writer'",
      ).getSingle();
      expect(committedWriter.read<String>('value'), 'committed-before-close');
      release.complete();
      await first;
      await second;
      expect(allowCloseCount, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(fixture!.store.runtime.isReady, isTrue);
      expect(SqliteMigrationManager.database, isNull);
    },
  );

  testWidgets(
    'AUX-058 failure_atomicity: cancelled authenticated close preserves the mounted app and database',
    (tester) async {
      final fixture = await tester.runAsync(M03Fixture.open);
      var cancelCloseCount = 0;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await fixture!.close();
      });
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_windowLifecycle, (call) async {
        if (call.method == 'cancelClose') cancelCloseCount++;
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(_windowLifecycle, null),
      );
      await fixture!.database.customStatement(
        'CREATE TABLE graceful_close_probe (id TEXT PRIMARY KEY, value TEXT NOT NULL)',
      );
      await fixture!.database.customStatement(
        "INSERT INTO graceful_close_probe (id, value) VALUES ('committed', 'kept')",
      );
      await authenticate(fixture!);
      expect(fixture!.store.security.activeUser?.id, 'r18-a05-aux058-actor');

      await tester.pumpWidget(VentioApp(
        store: fixture!.store,
        exitGuard: () async => false,
      ));
      await tester.pump();
      await _nativeCall('requestClose');

      expect(cancelCloseCount, 1);
      expect(find.byType(MaterialApp), findsOneWidget);
      expect(fixture!.store.runtime.isReady, isTrue);
      final row = await fixture!.database.customSelect(
        "SELECT value FROM graceful_close_probe WHERE id = 'committed'",
      ).getSingle();
      expect(row.data['value'], 'kept');
      expect(identical(SqliteMigrationManager.database, fixture!.database), isTrue);
    },
  );

  testWidgets(
    'AUX-058 failure_atomicity: late checkpoint retry closes after retaining committed preimages',
    (tester) async {
      final directory = await Directory.systemTemp.createTemp('r18-aux058-');
      final file = File('${directory.path}/shutdown-checkpoint.sqlite');
      final secureValues = <String, String>{};
      var fixture = await tester.runAsync(
        () => M03Fixture.open(file: file, secureStorageValues: secureValues),
      );
      SqliteMigrationManager.useDatabaseForTesting(fixture!.database);
      var checkpointAttempts = 0;
      var injectedFailure = false;
      var allowCloseCount = 0;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await fixture!.close();
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_windowLifecycle, (call) async {
        if (call.method == 'allowClose') allowCloseCount++;
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(_windowLifecycle, null),
      );
      await fixture!.database.customStatement(
        'CREATE TABLE graceful_close_failure_probe '
        '(id TEXT PRIMARY KEY, value TEXT NOT NULL)',
      );
      await fixture!.database.customStatement(
        "INSERT INTO graceful_close_failure_probe (id, value) "
        "VALUES ('committed-before-checkpoint', 'retained')",
      );
      await LocalDatabaseService.setString(
        'r18_aux058_checkpoint_preimage',
        'durable-value',
      );
      await authenticate(fixture!);

      await tester.pumpWidget(VentioApp(
        store: fixture!.store,
        beforeSqliteCheckpoint: () async {
          checkpointAttempts++;
          if (checkpointAttempts == 1) {
            injectedFailure = true;
            throw StateError('R18 injected first checkpoint failure');
          }
        },
      ));
      await tester.pump();
      await tester.runAsync(() => _nativeCall('requestClose'));

      expect(checkpointAttempts, 2);
      expect(injectedFailure, isTrue);
      expect(allowCloseCount, 1);
      expect(SqliteMigrationManager.database, isNull);
      expect(fixture!.store.runtime.isReady, isTrue);
      await fixture!.close();
      fixture = await tester.runAsync(
        () => M03Fixture.open(
          file: file,
          secureStorageValues: secureValues,
          preserveExistingIdentity: true,
        ),
      );
      final row = await fixture!.database.customSelect(
        "SELECT value FROM graceful_close_failure_probe "
        "WHERE id = 'committed-before-checkpoint'",
      ).getSingle();
      expect(row.read<String>('value'), 'retained');
      final scalar = await fixture!.database.customSelect(
        "SELECT value FROM local_key_values "
        "WHERE key = 'r18_aux058_checkpoint_preimage'",
      ).getSingle();
      expect(scalar.read<String>('value'), 'durable-value');
      expect(fixture!.store.runtime.isReady, isTrue);
    },
  );
}
