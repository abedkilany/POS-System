import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/invoice_pdf_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/store_profile.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

int _indexOfBytes(List<int> bytes, List<int> needle, int start) {
  for (var index = start; index <= bytes.length - needle.length; index++) {
    var matches = true;
    for (var offset = 0; offset < needle.length; offset++) {
      if (bytes[index + offset] != needle[offset]) {
        matches = false;
        break;
      }
    }
    if (matches) return index;
  }
  return -1;
}

int _lastIndexOfBytes(List<int> bytes, List<int> needle, int before) {
  for (var index = before - needle.length; index >= 0; index--) {
    var matches = true;
    for (var offset = 0; offset < needle.length; offset++) {
      if (bytes[index + offset] != needle[offset]) {
        matches = false;
        break;
      }
    }
    if (matches) return index;
  }
  return -1;
}

String _extractPdfLiteralText(List<int> bytes) {
  const streamMarker = <int>[115, 116, 114, 101, 97, 109, 10]; // stream\n
  const dictionaryMarker = <int>[60, 60]; // <<
  final decoded = StringBuffer();
  var cursor = 0;
  while (true) {
    final streamIndex = _indexOfBytes(bytes, streamMarker, cursor);
    if (streamIndex < 0) break;
    final dictionaryStart = _lastIndexOfBytes(
      bytes,
      dictionaryMarker,
      streamIndex,
    );
    if (dictionaryStart < 0) {
      throw const FormatException('PDF stream dictionary is missing.');
    }
    final dictionary =
        latin1.decode(bytes.sublist(dictionaryStart, streamIndex));
    final lengthMatch = RegExp(r'/Length\s+(\d+)\b').firstMatch(dictionary);
    if (lengthMatch == null) {
      throw const FormatException('PDF stream length is missing.');
    }
    final streamStart = streamIndex + streamMarker.length;
    final streamEnd = streamStart + int.parse(lengthMatch.group(1)!);
    if (streamEnd > bytes.length) {
      throw const FormatException('PDF stream is truncated.');
    }
    final streamBytes = bytes.sublist(streamStart, streamEnd);
    final decodedBytes = dictionary.contains('/FlateDecode')
        ? ZLibDecoder().convert(streamBytes)
        : streamBytes;
    decoded.write(latin1.decode(decodedBytes));
    cursor = streamEnd;
  }

  return RegExp(r'\(((?:\\.|[^\\)])*)\)')
      .allMatches(decoded.toString())
      .map((match) => match.group(1)!)
      .map((value) => value
          .replaceAll(r'\(', '(')
          .replaceAll(r'\)', ')')
          .replaceAll(r'\\', '\\'))
      .join(' ');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-R12-A06-W2-SAL019-C-01 shared PDF shows fixture line and total amounts',
    () async {
      final sale = Sale(
        id: 'r12-sal019-calculation',
        invoiceNo: 'R12-CALC-01',
        customerName: 'R12 Calculation Customer',
        date: DateTime(2026, 1, 2, 10),
        status: 'Paid',
        discount: 3.25,
        items: const <SaleItem>[
          SaleItem(
            productId: 'r12-sal019-a',
            productName: 'Fixture Coffee',
            quantity: 2,
            unitPrice: 10,
          ),
          SaleItem(
            productId: 'r12-sal019-b',
            productName: 'Fixture Tea',
            quantity: 3,
            unitPrice: 4.5,
          ),
        ],
      );
      expect(sale.subtotal, 33.5);
      expect(sale.discount, 3.25);
      expect(sale.total, 30.25);

      final sharedFiles = <Map<String, Object?>>[];
      const channel = MethodChannel('net.nfet.printing');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'sharePdf') return null;
        sharedFiles.add(Map<String, Object?>.from(call.arguments as Map));
        return 1;
      });
      try {
        await InvoicePdfService.shareInvoice(
          sale: sale,
          profile: StoreProfile.defaults,
          locale: const Locale('en'),
        );
      } finally {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      }

      expect(sharedFiles, hasLength(1));
      expect(sharedFiles.single['name'], 'R12-CALC-01.pdf');
      final bytes = sharedFiles.single['doc'] as List<int>;
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      final renderedText = _extractPdfLiteralText(bytes);
      for (final amount in <String>[
        r'$ 20.00',
        r'$ 13.50',
        r'$ 33.50',
        r'$ 3.25',
        r'$ 30.25',
      ]) {
        expect(renderedText, contains(amount), reason: amount);
      }
    },
  );

  testWidgets(
    'AUD-T01C-R12-A06-W2-SAL019-I-01 same invoice share stays one in flight and later click shares again',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      late AppStore store;
      late Sale sale;
      await tester.runAsync(() async {
        store = await support.readyPhase5SqliteStore();
        await store.catalog.addOrUpdateProduct(support.phase5Product(
          id: 'r12-sal019-retry-product',
          code: 'R12-SHARE-P',
          name: 'R12 Share Product',
          stock: 0,
          price: 10,
          cost: 4,
        ));
        await store.commerce.createPurchase(
          supplierId: 'r12-sal019-supplier',
          supplierName: 'R12 Share Supplier',
          receiveNow: true,
          paymentMethod: 'Credit',
          paymentStatus: 'credit',
          items: const <PurchaseItem>[
            PurchaseItem(
              productId: 'r12-sal019-retry-product',
              productName: 'R12 Share Product',
              quantity: 5,
              unitCost: 4,
            ),
          ],
        );
        sale = await store.commerce.createSale(
          customerId: 'r12-sal019-customer',
          customerName: 'R12 Share Customer',
          paymentMethod: 'Credit',
          paymentStatus: 'credit',
          items: const <SaleItem>[
            SaleItem(
              productId: 'r12-sal019-retry-product',
              productName: 'R12 Share Product',
              quantity: 2,
              unitPrice: 10,
            ),
          ],
        );
        await store.security.applySessionUser(
          activeUser: const AppUser(
            id: 'r12-sal019-export-user',
            fullName: 'R12 Invoice Exporter',
            username: 'r12-sal019-exporter',
            passwordHash: '',
            roleId: 'r12-sal019-export-role',
            extraPermissions: <String>{
              AppPermission.salesView,
              AppPermission.salesExport,
            },
          ),
          currentRole: 'R12 invoice exporter',
          permissions: const <String>{
            AppPermission.salesView,
            AppPermission.salesExport,
          },
          rememberLogin: false,
        );
      });

      final shareGate = Completer<int>();
      final sharedFiles = <Map<String, Object?>>[];
      const channel = MethodChannel('net.nfet.printing');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'sharePdf') return null;
        sharedFiles.add(Map<String, Object?>.from(call.arguments as Map));
        return shareGate.future;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        if (!shareGate.isCompleted) shareGate.complete(1);
      });

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: Scaffold(body: SalesPage(store: store)),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      await tester.tap(find.text(tr.text('recent_invoices')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(sale.invoiceNo));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final shareButton = find.widgetWithText(
        OutlinedButton,
        tr.text('share_pdf'),
      );
      expect(shareButton, findsOneWidget);

      Future<void> waitForShareCount(int count) async {
        for (var frame = 0; frame < 20 && sharedFiles.length < count; frame++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
      }

      await tester.tap(shareButton);
      await waitForShareCount(1);
      expect(sharedFiles, hasLength(1));

      await tester.tap(shareButton);
      await waitForShareCount(2);
      expect(sharedFiles, hasLength(1));

      shareGate.complete(1);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      await tester.tap(shareButton);
      await waitForShareCount(2);
      expect(sharedFiles, hasLength(2));
      expect(
        sharedFiles.every((file) => file['name'] == '${sale.invoiceNo}.pdf'),
        isTrue,
      );
    },
  );
}
