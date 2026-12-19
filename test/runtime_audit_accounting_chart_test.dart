import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

Future<VentioDriftDatabase> _db() async {
  final db = VentioDriftDatabase(NativeDatabase.memory());
  await db.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(db);
  return db;
}

void main() {
  late VentioDriftDatabase db;

  setUp(() async {
    db = await _db();
  });

  tearDown(() async {
    await SqliteMigrationManager.resetForTesting();
  });

  test(
    'ledger account edit persists fields, rejects duplicate codes, and prevents hierarchy cycles',
    () async {
      final account = await AccountingService.createAccount(
        code: '6993',
        name: 'حساب قبل التعديل',
        type: 'expense',
        normalBalance: 'debit',
        parentId: 'acc_expenses',
      );
      final child = await AccountingService.createAccount(
        code: '6994',
        name: 'حساب فرعي',
        type: 'expense',
        normalBalance: 'debit',
        parentId: account.id,
      );
      final duplicateCode = await AccountingService.createAccount(
        code: '6995',
        name: 'حساب آخر',
        type: 'expense',
        normalBalance: 'debit',
      );

      await AccountingService.updateAccount(
        accountId: account.id,
        code: '6996',
        name: 'حساب بعد التعديل',
        type: 'expense',
        normalBalance: 'debit',
        parentId: 'acc_rent_expense',
        currency: 'lbp',
        description: '  وصف معدّل  ',
        isPostable: false,
      );

      var saved = (await AccountingService.listAccounts(activeOnly: false))
          .firstWhere((row) => row.id == account.id);
      expect(saved.code, '6996');
      expect(saved.name, 'حساب بعد التعديل');
      expect(saved.parentId, 'acc_rent_expense');
      expect(saved.currency, 'LBP');
      expect(saved.description, 'وصف معدّل');
      expect(saved.isPostable, isFalse);

      await expectLater(
        AccountingService.updateAccount(
          accountId: account.id,
          code: duplicateCode.code,
          name: 'يجب ألا يُحفظ',
          type: 'expense',
          normalBalance: 'debit',
          parentId: 'acc_rent_expense',
        ),
        throwsA(isA<StateError>()),
      );

      await expectLater(
        AccountingService.updateAccount(
          accountId: account.id,
          code: '6996',
          name: 'يجب ألا يُحفظ',
          type: 'expense',
          normalBalance: 'debit',
          parentId: child.id,
        ),
        throwsA(isA<StateError>()),
      );

      saved = (await AccountingService.listAccounts(activeOnly: false))
          .firstWhere((row) => row.id == account.id);
      expect(saved.code, '6996');
      expect(saved.name, 'حساب بعد التعديل');
      expect(saved.parentId, 'acc_rent_expense');
    },
  );
}
