import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('delivery-note route is replay guarded with explicit outcome handling', () {
    final page = File('lib/features/sales/delivery_notes_page.dart')
        .readAsStringSync();
    final service = File('lib/core/services/print_service.dart')
        .readAsStringSync();

    expect(page, contains("if (!mounted || _printingNoteIds.contains(note.id)) return;"));
    expect(page, contains("final stableRequestId = 'delivery-note:${note.id}:v${note.version}'"));
    expect(page, contains('PrintIntentReceipts.lookup('));
    expect(page, contains('requestId: requestId'));
    expect(page, contains('intentFingerprint: fingerprint'));
    expect(page, contains('if (prior != null)'));
    expect(page, contains('acceptedBefore: acceptedBefore'));
    expect(page, contains('acceptedBefore: false'));
    expect(page, contains('requestId ='));
    expect(page, contains('_confirmDeliveryNoteRetry()'));
    expect(page, contains('PrintDispatchOutcome.rejected'));
    expect(page, contains('PrintDispatchOutcome.unknown'));

    expect(service, contains("'outcome': 'pending'"));
    expect(service, contains("receipt['outcome'] == 'pending'"));
    expect(service, contains('static Future<T> _withStorageLock<T>'));
    expect(service, contains('PrintDispatchOutcome.accepted.name'));
    expect(service, contains('PrintDispatchOutcome.unknown.name'));
  });
}
