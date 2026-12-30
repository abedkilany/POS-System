import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/startup_timing_service.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<String?> _readBackupMarker(M03Fixture fixture, String table) async {
  final tableName = switch (table) {
    'settings' => 'settings',
    'local_key_values' => 'local_key_values',
    _ => throw ArgumentError.value(table, 'table'),
  };
  final rows = await fixture.database.customSelect(
    'SELECT value FROM $tableName '
    "WHERE key = 'local_auto_backup_last_success_v1'",
  ).get();
  return rows.isEmpty ? null : rows.single.read<String>('value');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'AUX-010: authenticated VentioApp startup creates one verified durable daily backup',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('r18-a05-aux010-'),
      ))!;
      final secureStorageValues = <String, String>{};
      final databaseFile = File('${directory.path}/startup.sqlite');
      var fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureStorageValues,
        ),
      ))!;
      final root = Directory('${directory.path}/backups');
      final backupNow = DateTime(2026, 2, 11, 3);
      final priorBackupAttemptCount = StartupTimingService.snapshot()
          .where((record) =>
              record.label == 'ventio_app.run_local_backup_after_login')
          .length;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(fixture.close);
        await tester.runAsync(() async {
          if (await directory.exists()) await directory.delete(recursive: true);
        });
      });
      await tester.runAsync(
        () => LocalAutoBackupService.saveSettings(
          LocalAutoBackupSettings(
            enabled: true,
            locationPath: root.path,
            dailyCount: 7,
            weeklyCount: 4,
            monthlyCount: 3,
          ),
        ),
      );
      final archivedProduct = Product(
        id: 'r18-a05-aux010-archive-product',
        name: 'Startup backup archive product',
        code: 'R18-A05-AUX010',
        price: 19,
        cost: 8,
        stock: 6,
        category: 'R18 startup backup',
      );
      await tester.runAsync(
        () => fixture.store.catalog.addOrUpdateProduct(archivedProduct),
      );
      await tester.runAsync(() async {
        await LocalDatabaseService.setString(
          'tombstone_cleanup_verified_backup_v1',
          '{"receipt":"device-local"}',
        );
        await LocalDatabaseService.setString(
          'lan_sync_wipe_sqlite_completion_v1',
          '{"device":"old-host"}',
        );
      });
      expect(
        await tester.runAsync(() => _readBackupMarker(fixture, 'settings')),
        isNull,
      );
      expect(
        await tester.runAsync(
          () => _readBackupMarker(fixture, 'local_key_values'),
        ),
        isNull,
      );

      Future<void> mountAndAdvance() async {
        await tester.pumpWidget(VentioApp(
          store: fixture.store,
          afterLoginDelay: const Duration(milliseconds: 500),
          backupDelay: Duration.zero,
          backupNow: backupNow,
        ));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
      }

      Future<void> waitForBackupAttemptCount(int count) async {
        for (var attempt = 0; attempt < 500; attempt++) {
          final observed = StartupTimingService.snapshot()
              .where((record) =>
                  record.label == 'ventio_app.run_local_backup_after_login')
              .length;
          if (observed >= count) {
            expect(observed, count);
            return;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 10));
        }
        throw StateError('After-login backup callback did not complete.');
      }

      await mountAndAdvance();
      await waitForBackupAttemptCount(priorBackupAttemptCount + 1);
      await tester.pump(const Duration(seconds: 5));
      final day = backupNow;
      final daily = File(
        '${root.path}${Platform.pathSeparator}Daily${Platform.pathSeparator}'
        'ventio_daily_${day.year.toString().padLeft(4, '0')}_'
        '${day.month.toString().padLeft(2, '0')}_'
        '${day.day.toString().padLeft(2, '0')}.vtb',
      );
      final bytes = (await tester.runAsync(daily.readAsBytes))!;
      expect(bytes, isNotEmpty);
      final archive = ZipDecoder().decodeBytes(bytes, verify: true);
      final manifest = jsonDecode(
        utf8.decode(archive.findFile('manifest.json')!.content as List<int>),
      ) as Map<String, dynamic>;
      expect(manifest['reason'], 'auto');
      final encrypted = fixture.store.recovery
          .extractBackupJsonFromLocalBackupArchiveBytes(bytes);
      final clear = fixture.store.recovery.decryptBackupJson(
        encrypted,
        fixture.store.runtime.identity.recoveryKey,
      );
      expect(fixture.store.recovery.validateBackupJson(clear).isValid, isTrue);
      final archivedPayload = jsonDecode(clear) as Map<String, dynamic>;
      final archivedLocalEntries = Map<String, dynamic>.from(
        archivedPayload['localDatabaseEntries'] as Map,
      );
      expect(archivedLocalEntries.containsKey(
          'tombstone_cleanup_verified_backup_v1'), isFalse);
      expect(archivedLocalEntries.containsKey(
          'lan_sync_wipe_sqlite_completion_v1'), isFalse);
      final archivedProducts = (archivedPayload['products'] as List<dynamic>)
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .where((row) => row['id'] == archivedProduct.id)
          .toList(growable: false);
      expect(archivedProducts, hasLength(1));
      expect(archivedProducts.single['name'], archivedProduct.name);
      final firstMarker = LocalAutoBackupService.lastSuccessAt();
      expect(firstMarker, backupNow);
      final firstMarkerValue = firstMarker!.toIso8601String();
      expect(
        await tester.runAsync(() => _readBackupMarker(fixture, 'settings')),
        firstMarkerValue,
      );
      expect(
        await tester.runAsync(
          () => _readBackupMarker(fixture, 'local_key_values'),
        ),
        firstMarkerValue,
      );
      final firstStat = (await tester.runAsync(daily.stat))!;
      final recoveryKey = fixture.store.runtime.identity.recoveryKey;

      // A fresh parent with the same durable database must recognize the archive.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(fixture.close);
      fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureStorageValues,
        ),
      ))!;
      expect(fixture.store.runtime.identity.recoveryKey, recoveryKey);
      expect(LocalAutoBackupService.lastSuccessAt(), firstMarker);
      expect(
        await tester.runAsync(() => _readBackupMarker(fixture, 'settings')),
        firstMarkerValue,
      );
      expect(
        await tester.runAsync(
          () => _readBackupMarker(fixture, 'local_key_values'),
        ),
        firstMarkerValue,
      );
      await mountAndAdvance();
      await waitForBackupAttemptCount(priorBackupAttemptCount + 2);
      await tester.pump(const Duration(seconds: 5));
      final reopenedBytes = (await tester.runAsync(daily.readAsBytes))!;
      final reopenedStat = (await tester.runAsync(daily.stat))!;
      expect(reopenedBytes, bytes);
      expect(reopenedStat.size, firstStat.size);
      expect(reopenedStat.modified, firstStat.modified);
      expect(reopenedStat.changed, firstStat.changed);
      expect(LocalAutoBackupService.lastSuccessAt(), firstMarker);
      expect(
        await tester.runAsync(() => _readBackupMarker(fixture, 'settings')),
        firstMarkerValue,
      );
      expect(
        await tester.runAsync(
          () => _readBackupMarker(fixture, 'local_key_values'),
        ),
        firstMarkerValue,
      );
      expect(
        fixture.store.catalog.productById(archivedProduct.id)?.name,
        archivedProduct.name,
      );
      expect(fixture.store.runtime.isReady, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(fixture.store.runtime.isReady, isTrue);
    },
  );
}
