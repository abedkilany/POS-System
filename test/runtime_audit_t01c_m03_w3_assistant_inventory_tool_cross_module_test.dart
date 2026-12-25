import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';
import 'package:ventio/features/assistant/assistant_conversation_service.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_service.dart';
import 'package:ventio/features/assistant/assistant_provider_transport.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/purchase_item.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 assistant service supplies a local inventory report to the provider',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      const productId = 'm03-assistant-cross-module-product';
      const productName = 'M03 assistant cross-module product';
      await fixture.store.addOrUpdateProduct(
        Product(
          id: productId,
          name: productName,
          code: 'M03-ASSISTANT-CROSS-001',
          price: 8,
          cost: 3,
          stock: 0,
          category: 'M03 assistant cross-module fixture',
        ),
      );
      await fixture.store.commerce.createPurchase(
        supplierId: 'm03-assistant-cross-module-supplier',
        supplierName: 'M03 assistant supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: productName,
            quantity: 4,
            unitCost: 3,
          ),
        ],
      );
      const provider = AssistantProvider.openAi;
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: provider,
        apiKey: 'M03-cross-module-test-key',
      );
      await AssistantProviderSettingsService.setBusinessDataConsent(
        store: fixture.store,
        provider: provider,
        granted: true,
      );

      var requestCount = 0;
      String? providerFollowUp;
      final client = MockClient((request) async {
        requestCount++;
        if (requestCount == 1) {
          return http.Response(
            jsonEncode(<String, Object?>{
              'status': 'completed',
              'output': <Object?>[
                <String, Object?>{
                  'type': 'function_call',
                  'call_id': 'm03-inventory-call-1',
                  'name': 'current_stock_balances',
                  'arguments': jsonEncode(<String, Object?>{
                    'product': productName,
                  }),
                },
              ],
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json',
            },
          );
        }
        providerFollowUp = request.body;
        return http.Response(
          jsonEncode(<String, Object?>{
            'status': 'completed',
            'output_text': 'Inventory report returned for $productName.',
            'output': <Object?>[],
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      final service = AssistantConversationService(
        transport: AssistantProviderTransport(client: client),
      );
      addTearDown(service.close);

      final result = await service.ask(
        store: fixture.store,
        provider: provider,
        model: 'gpt-4o-mini',
        question: 'What is the current stock for $productName?',
      );

      expect(requestCount, 2);
      expect(result.answer, 'Inventory report returned for $productName.');
      expect(providerFollowUp, contains(productName));
      expect(providerFollowUp, contains('"quantity":4.0'));
      expect(result.reports, hasLength(1));
      expect(result.reports.single['tool'], 'current_stock_balances');
      expect(result.reports.single['source'],
          'BusinessSqliteStore.assistantStockBalances');
    },
  );

  testWidgets(
    'M03 provider failure can be stored as a failed assistant turn',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      const provider = AssistantProvider.openAi;
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: provider,
        apiKey: 'M03-provider-failure-test-key',
      );
      await AssistantProviderSettingsService.setBusinessDataConsent(
        store: fixture.store,
        provider: provider,
        granted: true,
      );
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount++;
        expect(request.method, 'POST');
        return http.Response(
          '{"error":{"message":"M03 injected provider failure"}}',
          503,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      final service = AssistantConversationService(
        transport: AssistantProviderTransport(client: client),
      );
      addTearDown(service.close);
      final history = AssistantChatHistoryStore();
      const userQuestion = 'M03 provider failure boundary question';
      final pending = await history.beginExchange(
        fixture.store,
        userContent: userQuestion,
      );

      await expectLater(
        service.ask(
          store: fixture.store,
          provider: provider,
          model: 'gpt-4o-mini',
          question: userQuestion,
        ),
        throwsA(anything),
      );
      await history.failExchange(
        fixture.store,
        exchangeId: pending.exchangeId,
        friendlyMessage: 'M03 provider failure was saved',
      );

      expect(requestCount, 1);
      final conversations = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM assistant_conversations',
      ).getSingle();
      final turns = await fixture.database.customSelect(
        'SELECT user_content, assistant_content, assistant_status '
        'FROM assistant_chat_turns WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(pending.exchangeId),
        ],
      ).getSingle();
      expect(conversations.read<int>('row_count'), 1);
      expect(turns.read<String>('user_content'), userQuestion);
      expect(turns.read<String>('assistant_content'),
          'M03 provider failure was saved');
      expect(turns.read<String>('assistant_status'), 'failed');
    },
  );

  testWidgets(
    'M03 replaying the same assistant service question repeats no local writes',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      const provider = AssistantProvider.openAi;
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: provider,
        apiKey: 'M03-replay-test-key',
      );
      await AssistantProviderSettingsService.setBusinessDataConsent(
        store: fixture.store,
        provider: provider,
        granted: true,
      );
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['store'], isFalse);
        expect(request.body, contains('M03 replayed service question'));
        return http.Response(
          jsonEncode(<String, Object?>{
            'status': 'completed',
            'output_text': 'M03 replayed service answer',
            'output': <Object?>[],
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      final service = AssistantConversationService(
        transport: AssistantProviderTransport(client: client),
      );
      addTearDown(service.close);

      final first = await service.ask(
        store: fixture.store,
        provider: provider,
        model: 'gpt-4o-mini',
        question: 'M03 replayed service question',
      );
      final replay = await service.ask(
        store: fixture.store,
        provider: provider,
        model: 'gpt-4o-mini',
        question: 'M03 replayed service question',
      );

      expect(requestCount, 2);
      expect(first.answer, replay.answer);
      final conversations = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM assistant_conversations',
      ).getSingle();
      final turns = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM assistant_chat_turns',
      ).getSingle();
      expect(conversations.read<int>('row_count'), 0);
      expect(turns.read<int>('row_count'), 0);
    },
  );
}
