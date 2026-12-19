import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'assistant chat routes provider configuration and reloads settings on return',
    () {
      final source = _library(
        'lib/features/assistant/assistant_chat_page_split_02.dart',
      );
      final open = _method(source, 'Future<void> _openProviderSettings()');

      expect(open, contains('Navigator.of(context).push<void>'));
      expect(open, contains('AssistantProviderSettingsPage(store: widget.store)'));
      expect(open, contains("text('assistant_settings_title')"));
      expect(open, contains('if (mounted) await _loadConfiguration()'));
    },
  );

  test(
    'assistant provider save validates model and key before persisting configuration',
    () {
      final source = _library(
        'lib/features/assistant/assistant_provider_settings_page.dart',
      );
      final save = _method(source, 'Future<void> _save()');

      expect(save, contains('_modelController.text.trim()'));
      expect(save, contains('_apiKeyController.text.trim()'));
      expect(save, contains('if (model.isEmpty)'));
      expect(save, contains('if (apiKey.isEmpty && !_hasApiKey)'));
      expect(save, contains('saveSelectedModel('));
      expect(save, contains('saveThinkingLevel('));
      expect(save, contains('if (apiKey.isNotEmpty)'));
      expect(save, contains('saveApiKey('));
      expect(save, contains('savePreferredProvider('));
      expect(save, contains('_apiKeyController.clear()'));
      expect(save, contains('catch (error)'));
      expect(save, contains('_busy = false'));
    },
  );

  test(
    'assistant text attachment guards busy state and reports picker failures',
    () {
      final source = _library(
        'lib/features/assistant/assistant_chat_page_split_02.dart',
      );
      final pick = _method(source, 'Future<void> _pickAttachment()');

      expect(pick, contains('if (_attaching || _sending) return'));
      expect(pick, contains('AssistantAttachmentService.pickTextFile()'));
      expect(pick, contains('_attachment = selected'));
      expect(pick, contains('_attaching = false'));
      expect(pick, contains('AssistantConversationException'));
      expect(pick, contains("text('assistant_attachment_pick_failed')"));
    },
  );

  test(
    'assistant Excel report export supplies localized schema and handles cancellation',
    () {
      final source = _library(
        'lib/features/assistant/assistant_chat_page_split_02.dart',
      );
      final export = _method(
        source,
        'Future<void> _exportExcel(AssistantChatTurn turn)',
      );

      expect(export, contains('AssistantReportExportService.exportExcel('));
      expect(export, contains('fileName: _exportFileName()'));
      expect(export, contains('columnLabels:'));
      expect(export, contains("'generatedAtUtc': tr.text('assistant_report_generated')"));
      expect(export, contains('_localizedReportNames(tr)'));
      expect(export, contains("error.toString().contains('Export was cancelled')"));
      expect(export, contains("tr.text('assistant_export_saved')"));
      expect(export, contains("tr.text('assistant_export_failed')"));
    },
  );

  test(
    'assistant PDF report export preserves localized headers and Arabic direction',
    () {
      final source = _library(
        'lib/features/assistant/assistant_chat_page_split_02.dart',
      );
      final export = _method(
        source,
        'Future<void> _exportPdf(AssistantChatTurn turn)',
      );

      expect(export, contains('AssistantReportExportService.exportPdf('));
      expect(export, contains('answerTitle: tr.text'));
      expect(export, contains('tableHeaders:'));
      expect(export, contains('rightToLeft: tr.isArabic'));
      expect(export, contains('_localizedReportNames(tr)'));
      expect(export, contains("error.toString().contains('Export was cancelled')"));
      expect(export, contains("tr.text('assistant_export_saved')"));
      expect(export, contains("tr.text('assistant_export_failed')"));
    },
  );

  test(
    'assistant model refresh uses the selected provider key and closes its transport',
    () {
      final source = _library(
        'lib/features/assistant/assistant_provider_settings_page.dart',
      );
      final refresh = _method(source, 'Future<void> _refreshModels()');

      expect(refresh, contains('if (_loadingModels || _busy) return'));
      expect(refresh, contains('final requestedProvider = _provider'));
      expect(refresh, contains('final typedKey = _apiKeyController.text.trim()'));
      expect(refresh, contains('AssistantProviderSettingsService.readApiKey('));
      expect(refresh, contains('if (key == null || key.isEmpty)'));
      expect(refresh, contains('transport.listModels('));
      expect(refresh, contains('provider: requestedProvider'));
      expect(refresh, contains('apiKey: key'));
      expect(refresh, contains('if (_provider != requestedProvider) return'));
      expect(refresh, contains('_availableModels = models'));
      expect(refresh, contains('_loadingModels = false'));
      expect(refresh, contains('transport?.close()'));
      // Current source uses models.first when the provider returns an empty list.
      // Empty-list handling remains a review issue for the later behavior-test stage.
      expect(refresh, contains('models.first'));
    },
  );

  test(
    'removing an assistant API key clears the local key draft only after service success',
    () {
      final source = _library(
        'lib/features/assistant/assistant_provider_settings_page.dart',
      );
      final remove = _method(source, 'Future<void> _removeApiKey()');

      expect(remove, contains('setState(() => _busy = true)'));
      expect(remove, contains('AssistantProviderSettingsService.deleteApiKey('));
      expect(remove, contains('_hasApiKey = false'));
      expect(remove, contains('_apiKeyController.clear()'));
      expect(remove, contains("text('assistant_key_removed')"));
      expect(remove, contains('catch (error)'));
      expect(remove, contains('_busy = false'));
    },
  );

  test(
    'assistant business-data consent is provider-specific and reverts after save failure',
    () {
      final source = _library(
        'lib/features/assistant/assistant_provider_settings_page.dart',
      );
      final consent = _method(source, 'Future<void> _setConsent(bool value)');

      expect(consent, contains('setState(() => _shareBusinessData = value)'));
      expect(consent, contains('AssistantProviderSettingsService.setBusinessDataConsent('));
      expect(consent, contains('provider: _provider'));
      expect(consent, contains('granted: value'));
      expect(consent, contains('setState(() => _shareBusinessData = !value)'));
      expect(consent, contains('_showMessage(_friendlyError(error))'));
    },
  );
}
