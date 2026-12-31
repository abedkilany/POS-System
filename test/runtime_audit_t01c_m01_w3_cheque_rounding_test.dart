import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'phase5_manufacturing_transfer_test.dart' as phase5;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('cheque amount rounding follows the cent boundary on both sides',
      () async {
    await phase5.readyPhase5SqliteStore();
    addTearDown(phase5.shutdownPhase5SqliteStoreForTesting);
    final db = SqliteMigrationManager.database!;
    const cases = <({String chequeNo, double input, double expected})>[
      (chequeNo: 'M01W3-ROUND-BELOW', input: 12.344, expected: 12.34),
      (chequeNo: 'M01W3-ROUND-HALF', input: 12.345, expected: 12.35),
      (chequeNo: 'M01W3-ROUND-ABOVE', input: 12.346, expected: 12.35),
    ];

    for (final item in cases) {
      await AccountingService.createCheque(
        chequeNo: item.chequeNo,
        direction: 'issued',
        partyType: 'supplier',
        partyId: 'm01w3-rounding-supplier',
        partyName: 'M01 W3 Rounding Supplier',
        bankName: 'M01 W3 Test Bank',
        dueDate: DateTime.utc(2026, 8, 24),
        amount: item.input,
      );
      final row = await db.customSelect(
        'SELECT amount, status FROM cheques WHERE cheque_no = ?',
        variables: <Variable<Object>>[Variable<String>(item.chequeNo)],
      ).getSingle();
      expect(row.read<double>('amount'), item.expected);
      expect(row.read<String>('status'), 'pending');
    }
  });
}
