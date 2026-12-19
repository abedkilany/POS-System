import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'subscriber register loads role-scoped data and filters visible rows by status and text',
    () {
      final source = _library(
        'lib/features/admin/admin_subscribers_page_split_01.dart',
      );
      final load = _method(source, 'Future<void> _load()');
      final visibility = source.substring(
        source.indexOf('List<AdminSubscriber> get _visibleSubscribers'),
      );

      expect(load, contains('final adminAccessToken = _platformAccessToken(cache)'));
      expect(load, contains('_service.fetchAdminSubscribers('));
      expect(load, contains('adminToken: adminAccessToken'));
      expect(load, contains('_summary = result.summary'));
      expect(load, contains('_subscribers = result.subscribers'));
      expect(load, contains('_error = result.message'));
      expect(visibility, contains("_statusFilter != 'all' && status != _statusFilter"));
      expect(visibility, contains('if (query.isEmpty) return true'));
      expect(visibility, contains('subscriber.loginName'));
      expect(visibility, contains('subscriber.storeSlug'));
      expect(visibility, contains('subscriber.accountStatus'));
      expect(visibility, contains('return haystack.contains(query)'));
      expect(source, contains("_summaryInt('accounts')"));
      expect(source, contains('rows: visibleSubscribers.map((subscriber)'));
      expect(source, contains("tr.text('subscription_status')"));
      expect(source, contains("tr.text('direct_sync')"));
    },
  );

  test(
    'subscriber edits normalize identifiers and reject invalid limits or trial dates before update',
    () {
      final source = _library(
        'lib/features/admin/admin_subscribers_page_split_01.dart',
      );
      final edit = _method(
        source,
        'Future<void> _editSubscriber(AdminSubscriber subscriber)',
      );

      expect(edit, contains("subscriber.accountStatus.isEmpty ? 'active'"));
      expect(edit, contains("subscriber.plan.isEmpty ? 'trial'"));
      expect(edit, contains("subscriber.subscriptionStatus.isEmpty"));
      expect(edit, contains('usernameController.text.trim().toLowerCase()'));
      expect(edit, contains('storeSlugController.text.trim().toLowerCase()'));
      expect(edit, contains("username.contains(' ')"));
      expect(edit, contains('storeName.isEmpty'));
      expect(edit, contains("storeSlug.contains(' ')"));
      expect(edit, contains('if (limit < 0)'));
      expect(edit, contains('trialText.isNotEmpty && trialEndsAt == null'));
      expect(edit, contains('_service.updateAdminSubscriber('));
      expect(edit, contains('devicesLimit: limit'));
      expect(edit, contains('directSyncEnabled: directSyncEnabled'));
      expect(edit, contains('if (!result.ok)'));
      expect(edit, contains('await _load()'));
    },
  );

  test(
    'subscriber deletion waits for confirmation and reports service outcome',
    () {
      final source = _library(
        'lib/features/admin/admin_subscribers_page_split_01.dart',
      );
      final remove = _method(
        source,
        'Future<void> _deleteSubscriber(AdminSubscriber subscriber)',
      );

      expect(remove, contains('showDialog<bool>'));
      expect(remove, contains('if (confirmed != true) return'));
      expect(remove, contains('AccountAuthCache.load()'));
      expect(remove, contains('_service.deleteAdminSubscriber('));
      expect(remove, contains('adminToken: _platformAccessToken(cache)'));
      expect(remove, contains('if (!result.ok)'));
      expect(remove, contains("tr.text('subscriber_deleted')"));
      expect(remove, contains('await _load()'));
    },
  );

  test(
    'subscriber password reset requires confirmation and exposes copyable code only on success',
    () {
      final source = _library(
        'lib/features/admin/admin_subscribers_page_split_01.dart',
      );
      final reset = _method(
        source,
        'Future<void> _issuePasswordReset(AdminSubscriber subscriber)',
      );

      expect(reset, contains('TextEditingController()'));
      expect(reset, contains('final reason = reasonController.text.trim()'));
      expect(reset, contains('if (confirmed != true || !mounted) return'));
      expect(reset, contains('_service.createAdminPasswordReset('));
      expect(reset, contains('reason: reason'));
      expect(reset, contains('if (!result.ok)'));
      expect(reset, contains('SelectableText(result.resetCode)'));
      expect(reset, contains('Clipboard.setData(ClipboardData(text: result.resetCode))'));
      expect(reset, contains("tr.text('reset_code_copied')"));
    },
  );
}
