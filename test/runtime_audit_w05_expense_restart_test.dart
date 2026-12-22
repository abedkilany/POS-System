import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/user_role.dart';
import 'support/test_business_session_context.dart';

Future<AppStore> _openStore(File file, {bool provision = false}) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(const <String,Object>{});
  const channel=MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final secure=<String,String>{};
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel,(call) async {
    switch(call.method) {
      case 'read': return secure[call.arguments['key'] as String];
      case 'write': secure[call.arguments['key'] as String]=call.arguments['value'] as String? ?? ''; return null;
      case 'delete': secure.remove(call.arguments['key'] as String); return null;
      case 'containsKey': return secure.containsKey(call.arguments['key'] as String);
      case 'readAll': return secure;
      case 'deleteAll': secure.clear(); return null;
      default: return null;
    }
  });
  final db=VentioDriftDatabase(NativeDatabase(file));
  await db.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(db);
  await LocalDatabaseService.useSqliteDatabaseForTesting(db);
  await LocalDatabaseService.initialize();
  final store=AppStore();
  await store.runtime.initialize();
  if (provision) {
    await store.security.recoverOnlineStoreOwnerIdentity(storeId:'ST-W05-RESTART',branchId:'BR-W05',storeName:'W05 Restart',
      username:'owner',password:'OwnerPass123',deviceRole:DeviceRole.host,syncMode:SyncMode.localOnly);
  }
  expect(await store.security.login('owner','OwnerPass123'),isTrue);
  await store.security.applySessionUser(activeUser:store.security.activeUser!,currentRole:'Admin',
    permissions:Set<String>.from(AppPermission.all),rememberLogin:true);
  await store.runtime.ensureHeavyDataLoaded(failOnError:true);
  return store;
}

Future<void> _closeStore(AppStore store) async {
  await store.runtime.prepareForShutdown(); store.dispose();
  await LocalDatabaseService.flushPendingWrites();
  await LocalDatabaseService.resetForTesting();
}

Expense _draft(AppStore store,String id,{double amount=80}) {
  final now=DateTime.utc(2026,9,9,12);
  return Expense(id:id,title:'Restart expense',category:'Office',amount:amount,date:now,notes:'restart fixture',status:'Draft',
    createdAt:now,updatedAt:now,deviceId:store.runtime.identity.deviceId,storeId:store.runtime.identity.storeId,
    branchId:store.runtime.identity.branchId,lastModifiedByDeviceId:store.runtime.identity.deviceId);
}

Future<int> _count(String sql) async => (await SqliteMigrationManager.database!.customSelect(sql).getSingle()).read<int>('n');

void main() {
  tearDown(() async { await LocalDatabaseService.resetForTesting(); });

  test('[AUD-T01C-W05-065] created expense draft survives a fresh Store and SQLite reopen', () async {
    final dir=await Directory.systemTemp.createTemp('w05-exp-create-restart-');
    addTearDown(() async {if(await dir.exists()) await dir.delete(recursive:true);});
    final file=File('${dir.path}/business.sqlite');
    final first=await _openStore(file,provision:true);
    await first.commerce.addOrUpdateExpense(_draft(first,'w05-create-restart',amount:83.5));
    await _closeStore(first);
    final reopened=await _openStore(file);
    addTearDown(()=>_closeStore(reopened));
    expect(await _count("SELECT COUNT(*) n FROM expenses WHERE id='w05-create-restart' AND expense_status='Draft' AND amount=83.5"),1);
    expect(reopened.commerce.expenses.singleWhere((e)=>e.id=='w05-create-restart').amount,83.5);
  });

  test('[AUD-T01C-W05-066] edited expense draft survives a fresh Store and SQLite reopen', () async {
    final dir=await Directory.systemTemp.createTemp('w05-exp-edit-restart-'); addTearDown(() async {if(await dir.exists()) await dir.delete(recursive:true);});
    final file=File('${dir.path}/business.sqlite'); final first=await _openStore(file,provision:true);
    await first.commerce.addOrUpdateExpense(_draft(first,'w05-edit-restart',amount:80));
    await first.commerce.addOrUpdateExpense(_draft(first,'w05-edit-restart',amount:91.25)); await _closeStore(first);
    final reopened=await _openStore(file); addTearDown(()=>_closeStore(reopened));
    expect(await _count("SELECT COUNT(*) n FROM expenses WHERE id='w05-edit-restart' AND expense_status='Draft' AND amount=91.25"),1);
  });

  test('[AUD-T01C-W05-067] deleted expense draft remains a tombstone after reopening', () async {
    final dir=await Directory.systemTemp.createTemp('w05-exp-delete-restart-'); addTearDown(() async {if(await dir.exists()) await dir.delete(recursive:true);});
    final file=File('${dir.path}/business.sqlite'); final first=await _openStore(file,provision:true);
    await first.commerce.addOrUpdateExpense(_draft(first,'w05-delete-restart'));
    await first.commerce.deleteDraftExpense('w05-delete-restart'); await _closeStore(first);
    final reopened=await _openStore(file); addTearDown(()=>_closeStore(reopened));
    expect(await _count("SELECT COUNT(*) n FROM expenses WHERE id='w05-delete-restart' AND deleted_at<>''"),1);
    expect(await _count("SELECT COUNT(*) n FROM journal_entries WHERE reference_type='expense' AND reference_id='w05-delete-restart'"),0);
  });

  test('[AUD-T01C-W05-068] bulk expense posts survive a fresh Store and SQLite reopen', () async {
    final dir=await Directory.systemTemp.createTemp('w05-exp-bulk-restart-'); addTearDown(() async {if(await dir.exists()) await dir.delete(recursive:true);});
    final file=File('${dir.path}/business.sqlite'); final first=await _openStore(file,provision:true);
    await first.commerce.createAndPostExpensesBulk(<Expense>[_draft(first,'w05-bulk-restart-a',amount:12),_draft(first,'w05-bulk-restart-b',amount:18)]);
    await _closeStore(first); final reopened=await _openStore(file); addTearDown(()=>_closeStore(reopened));
    expect(await _count("SELECT COUNT(*) n FROM expenses WHERE id IN ('w05-bulk-restart-a','w05-bulk-restart-b') AND expense_status='Posted'"),2);
    expect(await _count("SELECT COUNT(*) n FROM journal_entries WHERE reference_type='expense' AND reference_id IN ('w05-bulk-restart-a','w05-bulk-restart-b') AND status='posted'"),2);
  });

  test('[AUD-T01C-W05-069] posted edit revision survives a fresh Store and SQLite reopen', () async {
    final dir=await Directory.systemTemp.createTemp('w05-exp-postedit-restart-'); addTearDown(() async {if(await dir.exists()) await dir.delete(recursive:true);});
    final file=File('${dir.path}/business.sqlite'); final first=await _openStore(file,provision:true);
    await first.commerce.addOrUpdateExpense(_draft(first,'w05-edit-post-restart',amount:80));
    await first.commerce.postExpense('w05-edit-post-restart',paidInCash:false);
    await first.commerce.editPostedExpense(expenseId:'w05-edit-post-restart',expectedVersion:1,amount:95);
    await _closeStore(first); final reopened=await _openStore(file); addTearDown(()=>_closeStore(reopened));
    expect(await _count("SELECT COUNT(*) n FROM expenses WHERE id='w05-edit-post-restart' AND expense_status='Posted' AND amount=95 AND version=2"),1);
    expect(await _count("SELECT COUNT(*) n FROM journal_entries WHERE reference_type='expense' AND reference_id='w05-edit-post-restart:expense_edit:v2' AND status='posted'"),1);
  });

  test('[AUD-T01C-W05-070] posted cancellation status and inverse survive a fresh Store and SQLite reopen', () async {
    final dir=await Directory.systemTemp.createTemp('w05-exp-cancel-restart-'); addTearDown(() async {if(await dir.exists()) await dir.delete(recursive:true);});
    final file=File('${dir.path}/business.sqlite'); final first=await _openStore(file,provision:true);
    await first.commerce.addOrUpdateExpense(_draft(first,'w05-cancel-restart',amount:80));
    await first.commerce.postExpense('w05-cancel-restart',paidInCash:false);
    await first.commerce.cancelExpense('w05-cancel-restart',reason:'restart cancellation');
    await _closeStore(first); final reopened=await _openStore(file); addTearDown(()=>_closeStore(reopened));
    expect(await _count("SELECT COUNT(*) n FROM expenses WHERE id='w05-cancel-restart' AND expense_status='Cancelled'"),1);
    expect(await _count("SELECT COUNT(*) n FROM journal_entries WHERE reversed_entry_id IN (SELECT id FROM journal_entries WHERE reference_type='expense' AND reference_id='w05-cancel-restart') AND status='posted'"),1);
  });

  test('[AUD-T01C-W05-071] credit expense settlement balance and operation survive SQLite reopen', () async {
    final dir=await Directory.systemTemp.createTemp('w05-exp-settle-restart-'); addTearDown(() async {if(await dir.exists()) await dir.delete(recursive:true);});
    final file=File('${dir.path}/business.sqlite'); final first=await _openStore(file,provision:true);
    final db=SqliteMigrationManager.database!; final now=DateTime.utc(2026,9,9,12).toIso8601String();
    final identity=first.runtime.identity;
    await db.customInsert("INSERT INTO cash_locations (id,code,name,type,account_id,current_balance,created_at,updated_at,store_id,branch_id,device_id) VALUES ('w05-settle-restart-drawer','W05-SR','Restart drawer','cash_drawer','acc_cash',100,?,?,?,? ,?)",
      variables:<Variable<Object>>[Variable<String>(now),Variable<String>(now),Variable<String>(identity.storeId),Variable<String>(identity.branchId),Variable<String>(identity.deviceId)]);
    await db.customInsert("INSERT INTO cash_drawer_sessions (id,drawer_no,cash_location_id,opened_at,status,opening_balance,expected_cash,store_id,branch_id) VALUES ('w05-settle-restart-shift','W05-SRS','w05-settle-restart-drawer',?,'open',100,100,?,?)",
      variables:<Variable<Object>>[Variable<String>(now),Variable<String>(identity.storeId),Variable<String>(identity.branchId)]);
    await first.commerce.addOrUpdateExpense(_draft(first,'w05-settle-restart',amount:80));
    await first.commerce.postExpense('w05-settle-restart',paidInCash:false);
    final payable=await AccountingService.resolveCreditExpensePayableAccount('w05-settle-restart');
    await CashOperationService(db,authorization:TestBusinessSessionContext()).withdrawal(cashLocationId:'w05-settle-restart-drawer',cashDrawerSessionId:'w05-settle-restart-shift',
      counterpartAccountId:payable,amount:15,notes:'restart settlement',createdBy:'tester',createdByUserId:'user-1',deviceId:identity.deviceId,
      branchId:identity.branchId,storeId:identity.storeId,idempotencyKey:'w05-settle-restart-key');
    await _closeStore(first); final reopened=await _openStore(file); addTearDown(()=>_closeStore(reopened));
    final cash=await SqliteMigrationManager.database!.customSelect("SELECT current_balance FROM cash_locations WHERE id='w05-settle-restart-drawer'").getSingle();
    expect((cash.data['current_balance'] as num).toDouble(),85);
    expect(await AccountingService.readOutstandingCreditExpenseBalances(),containsPair('w05-settle-restart',65));
    expect(await _count("SELECT COUNT(*) n FROM cash_operations WHERE idempotency_key='w05-settle-restart-key'"),1);
  });
}
