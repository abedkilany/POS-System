import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/contracts/application_session.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/sync_diagnostics_log.dart';
import 'package:ventio/features/suppliers/suppliers_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/supplier.dart';

class _SupplierTraceSession extends ChangeNotifier
    implements ApplicationSession, AppRuntimeDomainPort, CommerceDomainPort,
        SecurityDomainPort, AccountingDomainPort {
  final saveCalls = <Supplier>[];
  final _suppliers = <String, Supplier>{};
  String transport = 'direct';
  bool canManage = true;

  @override
  AppRuntimeDomainPort get runtime => this;
  @override
  CommerceDomainPort get commerce => this;
  @override
  SecurityDomainPort get security => this;
  @override
  AccountingDomainPort get accounting => this;
  @override
  bool get canViewSuppliers => true;
  @override
  bool get canManageSuppliers => canManage;
  @override
  bool hasAnyPermission(Iterable<String> permissions) => false;
  @override
  double accountBalance(String accountType, String accountId) => 0;
  @override
  List<Supplier> get suppliers => _suppliers.values.toList();
  @override
  int get suppliersRevision => saveCalls.length;
  @override
  AppIdentity get identity => AppIdentity(
        storeId: 'm01-trace-store',
        branchId: 'm01-trace-branch',
        deviceId: 'm01-trace-device',
        deviceName: 'M01 device',
        platform: AppPlatformType.windows,
        deviceRole: DeviceRole.host,
        appRole: AppRole.store,
        syncMode: SyncMode.localOnly,
        activeSyncTransport: transport,
        createdAt: DateTime.utc(2037, 1, 1),
        updatedAt: DateTime.utc(2037, 1, 1),
      );

  @override
  Future<void> addOrUpdateSupplier(Supplier supplier) async {
    saveCalls.add(supplier);
    _suppliers[supplier.id] = supplier;
    if (transport == 'direct') {
      SyncDiagnosticsLog.lines.value = [
        ...SyncDiagnosticsLog.lines.value,
        'Fixture trace for ${supplier.name}',
      ];
    }
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'supplier create and edit expose only their fresh Direct trace and copy the current artifact',
    (tester) async {
      final session = _SupplierTraceSession();
      addTearDown(session.dispose);
      addTearDown(SyncDiagnosticsLog.clear);
      tester.view.physicalSize = const Size(1440, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final clipboard = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard.add((call.arguments as Map<Object?, Object?>)['text']);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: Scaffold(body: SuppliersPage(store: session)),
      ));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SuppliersPage)));
      final dialog = find.byType(AlertDialog);
      Finder inDialog(Finder matching) =>
          find.descendant(of: dialog, matching: matching);

      Future<void> press(String key) async {
        final control = inDialog(find.text(tr.text(key)));
        expect(control, findsOneWidget);
        await tester.tap(control);
        await tester.pumpAndSettle();
      }

      Future<void> enterName(String name) async {
        await tester.enterText(inDialog(find.byType(TextFormField)).first, name);
        await press('save');
      }

      void expectTrace(String supplierName) {
        expect(
          inDialog(find.text(tr.format('direct_sync_trace', {'name': supplierName}))),
          findsOneWidget,
        );
        final trace = tester.widget<SelectableText>(
          inDialog(find.byType(SelectableText)),
        );
        expect(trace.data, 'Fixture trace for $supplierName');
      }

      SyncDiagnosticsLog.lines.value = ['Stale trace from a previous operation'];
      await tester.tap(find.text(tr.text('add_supplier')));
      await tester.pumpAndSettle();
      await press('save');
      expect(inDialog(find.text('Required')), findsOneWidget);
      expect(session.saveCalls, isEmpty);
      expect(clipboard, isEmpty);
      expect(SyncDiagnosticsLog.lines.value, ['Stale trace from a previous operation']);

      await enterName('M01 new supplier');
      expectTrace('M01 new supplier');
      expect(session.saveCalls.single.name, 'M01 new supplier');
      await press('copy_trace');
      expect(clipboard, ['Fixture trace for M01 new supplier']);
      await press('close');
      expect(dialog, findsNothing);

      await tester.tap(find.byTooltip(tr.text('edit')));
      await tester.pumpAndSettle();
      await enterName('M01 edited supplier');
      expectTrace('M01 edited supplier');
      expect(session.saveCalls, hasLength(2));
      expect(session.saveCalls.last.id, session.saveCalls.first.id);
      expect(session.suppliers.single.name, 'M01 edited supplier');
      await press('copy_trace');
      expect(clipboard, [
        'Fixture trace for M01 new supplier',
        'Fixture trace for M01 edited supplier',
      ]);
      await press('close');

      session.transport = 'local';
      await tester.tap(find.byTooltip(tr.text('edit')));
      await tester.pumpAndSettle();
      await enterName('M01 local edit');
      expect(dialog, findsNothing);
      expect(session.saveCalls, hasLength(3));
      expect(session.saveCalls.last.id, session.saveCalls.first.id);
      expect(session.suppliers.single.name, 'M01 local edit');
      expect(clipboard, hasLength(2));

      session.canManage = false;
      session.notifyListeners();
      await tester.pumpAndSettle();
      final addSupplier = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, tr.text('add_supplier')),
      );
      expect(addSupplier.onPressed, isNull);
      expect(session.saveCalls, hasLength(3));
      expect(clipboard, hasLength(2));
    },
  );
}
