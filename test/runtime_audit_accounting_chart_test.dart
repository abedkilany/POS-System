import 'package:drift/drift.dart';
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

  test(
    'replaying an unchanged ledger account edit does not write a second version or audit entry',
    () async {
      final account = await AccountingService.createAccount(
        code: '6997',
        name: 'حساب ثابت عند إعادة المحاولة',
        type: 'expense',
        normalBalance: 'debit',
        description: 'وصف محفوظ',
      );
      const edit = <String, Object>{
        'code': '6998',
        'name': 'حساب بعد التعديل',
        'type': 'expense',
        'normalBalance': 'debit',
        'parentId': 'acc_rent_expense',
        'currency': 'lbp',
        'description': '  وصف معدّل  ',
        'isPostable': false,
      };

      Future<void> applyEdit() => AccountingService.updateAccount(
            accountId: account.id,
            code: edit['code']! as String,
            name: edit['name']! as String,
            type: edit['type']! as String,
            normalBalance: edit['normalBalance']! as String,
            parentId: edit['parentId']! as String,
            currency: edit['currency']! as String,
            description: edit['description']! as String,
            isPostable: edit['isPostable']! as bool,
          );

      await applyEdit();
      final afterFirstEdit = await db.customSelect(
        'SELECT version, updated_at FROM accounts WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(account.id)],
      ).getSingle();
      final firstEditLogCount = await db.customSelect(
        "SELECT COUNT(*) AS count FROM accounting_audit_log WHERE entity_type = 'account' AND entity_id = ? AND action = 'update_account'",
        variables: <Variable<Object>>[Variable<String>(account.id)],
      ).getSingle();

      await applyEdit();

      final afterReplay = await db.customSelect(
        'SELECT version, updated_at FROM accounts WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(account.id)],
      ).getSingle();
      final replayLogCount = await db.customSelect(
        "SELECT COUNT(*) AS count FROM accounting_audit_log WHERE entity_type = 'account' AND entity_id = ? AND action = 'update_account'",
        variables: <Variable<Object>>[Variable<String>(account.id)],
      ).getSingle();

      expect(afterReplay.read<int>('version'), afterFirstEdit.read<int>('version'));
      expect(
        afterReplay.read<String>('updated_at'),
        afterFirstEdit.read<String>('updated_at'),
      );
      expect(replayLogCount.read<int>('count'), firstEditLogCount.read<int>('count'));
      expect(firstEditLogCount.read<int>('count'), 1);
    },
  );
}
