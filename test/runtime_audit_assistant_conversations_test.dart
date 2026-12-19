import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'assistant business question requires consent and report access before a durable provider exchange',
    () {
      final source = _library(
        'lib/features/assistant/assistant_chat_page_split_02.dart',
      );
      final send = _method(source, 'Future<void> _sendQuestion({');

      expect(send, contains('final userQuestion ='));
      expect(send, contains('if ((!isRetry && userQuestion.isEmpty) || _sending) return'));
      expect(send, contains('if (!_hasApiKey || _model.isEmpty || !_hasConsent)'));
      expect(send, contains('await _openProviderSettings()'));
      expect(send, contains('if (!_hasReportAccess)'));
      expect(send, contains('AssistantReadToolService.definitionsFor(widget.store).isEmpty'));
      expect(send, contains('await _historyStore.beginExchange('));
      expect(send, contains('await _conversation.ask('));
      expect(send, contains('await _historyStore.completeExchange('));
      expect(send, contains('await _historyStore.failExchange('));
    },
  );

  test(
    'starting a new assistant conversation clears local draft state and is blocked while sending',
    () {
      final source = _library(
        'lib/features/assistant/assistant_chat_page_split_02.dart',
      );
      final start = _method(source, 'void _startNewChat()');

      expect(start, contains('if (_sending) return'));
      expect(start, contains('_activeConversationId = null'));
      expect(start, contains('_activeConversationTitle = null'));
      expect(start, contains('_history.clear()'));
      expect(start, contains('_visibleTurns.clear()'));
      expect(start, contains('_attachment = null'));
      expect(start, contains('_questionController.clear()'));
    },
  );

  test(
    'reopening a saved assistant conversation rebuilds visible and model history by exchange state',
    () {
      final source = _library(
        'lib/features/assistant/assistant_chat_page_split_02.dart',
      );
      final open = _method(source, 'Future<void> _openConversationHistory()');
      final load = _method(
        source,
        'Future<void> _loadSavedConversation(String conversationId)',
      );

      expect(open, contains('AssistantChatHistoryDialog.show('));
      expect(open, contains('if (selectedId != null)'));
      expect(open, contains('await _loadSavedConversation(selectedId)'));
      expect(open, contains('assistant_history_failed'));
      expect(load, contains('_historyStore.loadConversation('));
      expect(load, contains('_historyStore.conversationTitle('));
      expect(load, contains('if (!mounted || title == null) return'));
      expect(load, contains("case 'complete':"));
      expect(load, contains("case 'failed':"));
      expect(load, contains("case 'interrupted':"));
      expect(load, contains("case 'pending':"));
      expect(load, contains('_history'));
      expect(load, contains('..addAll(history)'));
      expect(load, contains('_visibleTurns'));
      expect(load, contains('..addAll(visibleTurns)'));
      expect(load, contains('_scrollToEnd()'));
    },
  );

  test(
    'renaming a saved assistant conversation trims the title and reloads only after success',
    () {
      final source = _library(
        'lib/features/assistant/assistant_chat_history_dialog.dart',
      );
      final rename = _method(
        source,
        'Future<void> _rename(AssistantSavedConversation conversation)',
      );

      expect(rename, contains('TextEditingController(text: conversation.title)'));
      expect(rename, contains('maxLength: 100'));
      expect(rename, contains('controller.text.trim()'));
      expect(rename, contains('title == null || title.trim().isEmpty || !mounted'));
      expect(rename, contains('widget.historyStore.renameConversation('));
      expect(rename, contains('conversationId: conversation.id'));
      expect(rename, contains('await _reload()'));
      expect(rename, contains("_error = tr.text('assistant_history_failed')"));
    },
  );

  test(
    'deleting a saved assistant conversation requires confirmation before history removal',
    () {
      final source = _library(
        'lib/features/assistant/assistant_chat_history_dialog.dart',
      );
      final remove = _method(
        source,
        'Future<void> _delete(AssistantSavedConversation conversation)',
      );

      expect(remove, contains('showDialog<bool>'));
      expect(remove, contains('if (confirmed != true || !mounted) return'));
      expect(remove, contains('widget.historyStore.deleteConversation('));
      expect(remove, contains('conversationId: conversation.id'));
      expect(remove, contains('await _reload()'));
      expect(remove, contains("_error = tr.text('assistant_history_failed')"));
    },
  );

  test(
    'retrying a failed assistant exchange reuses its persisted exchange without adding a duplicate user turn',
    () {
      final source = _library(
        'lib/features/assistant/assistant_chat_page_split_02.dart',
      );
      final send = _method(source, 'Future<void> _sendQuestion({');

      expect(send, contains('final isRetry = retryPayload != null'));
      expect(send, contains('retryPayload ??'));
      expect(send, contains('if (isRetry && retryExchangeId != null)'));
      expect(send, contains('await _historyStore.retryExchange('));
      expect(send, contains('exchangeId: retryExchangeId'));
      expect(send, contains('if (isRetry && _visibleTurns.isNotEmpty && _visibleTurns.last.isError)'));
      expect(send, contains('if (!isRetry) {'));
      expect(send, contains('retryPayload: providerQuestion'));
      expect(send, contains('retryExchangeId: pending.exchangeId'));
    },
  );
}
