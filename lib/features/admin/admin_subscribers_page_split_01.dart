part of 'admin_subscribers_page.dart';

class AdminSubscribersPage extends StatefulWidget {
  const AdminSubscribersPage({super.key, this.service});

  @visibleForTesting
  final AccountAuthService? service;

  @override
  State<AdminSubscribersPage> createState() => _AdminSubscribersPageState();
}

class _AdminSubscribersPageState extends State<AdminSubscribersPage> {
  late final AccountAuthService _service =
      widget.service ?? AccountAuthService();
  final TextEditingController _searchController = TextEditingController();

  bool _loading = true;
  String _error = '';
  String _statusFilter = 'all';
  Map<String, dynamic> _summary = const <String, dynamic>{};
  List<AdminSubscriber> _subscribers = const <AdminSubscriber>[];

  Future<String> _adminIntentId({
    required AccountAuthCache cache,
    required String operation,
    required String targetAccountId,
    required String payloadFingerprint,
  }) =>
      AdminMutationIntentStore.requestId(
        adminAccountId: cache.accountId,
        operation: operation,
        targetAccountId: targetAccountId,
        payloadFingerprint: payloadFingerprint,
      );

  Future<void> _clearAdminIntentId({
    required AccountAuthCache cache,
    required String operation,
    required String targetAccountId,
    required String payloadFingerprint,
  }) =>
      AdminMutationIntentStore.clear(
        adminAccountId: cache.accountId,
        operation: operation,
        targetAccountId: targetAccountId,
        payloadFingerprint: payloadFingerprint,
      );

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _platformAccessToken(AccountAuthCache? cache) {
    final adminToken = cache?.adminToken.trim() ?? '';
    if (adminToken.isNotEmpty) return adminToken;
    return cache?.accountToken.trim() ?? '';
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    final cache = AccountAuthCache.load();
    final adminAccessToken = _platformAccessToken(cache);
    final result = await _service.fetchAdminSubscribers(
      adminToken: adminAccessToken,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (result.ok) {
        _summary = result.summary;
        _subscribers = result.subscribers;
      } else {
        _error = result.message;
      }
    });
  }

  List<AdminSubscriber> get _visibleSubscribers {
    final query = _searchController.text.trim().toLowerCase();
    return _subscribers.where((subscriber) {
      final status = subscriber.subscriptionStatus.toLowerCase().trim();
      if (_statusFilter != 'all' && status != _statusFilter) return false;
      if (query.isEmpty) return true;
      final haystack = <String>[
        subscriber.loginName,
        subscriber.username,
        subscriber.storeName,
        subscriber.storeSlug,
        subscriber.plan,
        subscriber.subscriptionStatus,
        subscriber.accountStatus,
      ].join(' ').toLowerCase();
      return haystack.contains(query);
    }).toList(growable: false);
  }

  String _formatDate(DateTime? value) {
    if (value == null) return '-';
    final local = value.toLocal();
    String two(int input) => input.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
  }

  String _formatTrialDays(BuildContext context, DateTime? value) {
    final tr = AppLocalizations.of(context);
    if (value == null) return tr.text('no_trial_date');
    final now = DateTime.now();
    final diff = value.toLocal().difference(now);
    if (diff.inMinutes < 0) return tr.text('expired');
    if (diff.inHours < 24) {
      return tr.format('hours_left', {'count': diff.inHours.clamp(0, 23)});
    }
    return tr.format('days_left', {'count': diff.inDays + 1});
  }

  int _summaryInt(String key) {
    return int.tryParse((_summary[key] ?? '0').toString()) ?? 0;
  }

  Color _statusColor(BuildContext context, String status) {
    final normalized = status.toLowerCase().trim();
    if (normalized == 'active' || normalized == 'trial') {
      return Colors.green.shade700;
    }
    if (normalized == 'past_due' || normalized == 'expired') {
      return Colors.orange.shade800;
    }
    if (normalized == 'blocked' || normalized == 'cancelled') {
      return Theme.of(context).colorScheme.error;
    }
    return Theme.of(context).colorScheme.onSurfaceVariant;
  }

  Color _statusBackground(BuildContext context, String status) {
    final color = _statusColor(context, status);
    return color.withValues(alpha: 0.10);
  }

  Future<void> _editSubscriber(AdminSubscriber subscriber) async {
    final tr = AppLocalizations.of(context);
    final usernameController = TextEditingController(text: subscriber.username);
    final fullNameController = TextEditingController(text: subscriber.fullName);
    final storeNameController =
        TextEditingController(text: subscriber.storeName);
    final storeSlugController =
        TextEditingController(text: subscriber.storeSlug);
    final devicesLimitController =
        TextEditingController(text: subscriber.devicesLimit.toString());
    final trialEndsController = TextEditingController(
      text: subscriber.trialEndsAt == null
          ? ''
          : subscriber.trialEndsAt!
              .toLocal()
              .toIso8601String()
              .split('.')
              .first,
    );
    String accountStatus =
        subscriber.accountStatus.isEmpty ? 'active' : subscriber.accountStatus;
    String plan = subscriber.plan.isEmpty ? 'trial' : subscriber.plan;
    String subscriptionStatus = subscriber.subscriptionStatus.isEmpty
        ? 'trial'
        : subscriber.subscriptionStatus;
    var directSyncEnabled = subscriber.directSyncEnabled;
    var saving = false;
    String? localError;

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(tr.text('edit_subscriber')),
              content: SizedBox(
                width: 560,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (localError != null) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.errorContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(localError!,
                              style: TextStyle(
                                  color: theme.colorScheme.onErrorContainer)),
                        ),
                        const SizedBox(height: 12),
                      ],
                      Row(
                        children: [
                          Expanded(
                              child: TextField(
                                  controller: usernameController,
                                  decoration: InputDecoration(
                                      labelText: tr.text('username')))),
                          const SizedBox(width: 12),
                          Expanded(
                              child: TextField(
                                  controller: storeSlugController,
                                  decoration: InputDecoration(
                                      labelText: tr.text('store_slug')))),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                          controller: storeNameController,
                          decoration: InputDecoration(
                              labelText: tr.text('store_name'))),
                      const SizedBox(height: 12),
                      TextField(
                          controller: fullNameController,
                          decoration: InputDecoration(
                              labelText: tr.text('full_name_note'))),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: accountStatus,
                              decoration: InputDecoration(
                                  labelText: tr.text('account_status')),
                              items: [
                                DropdownMenuItem(
                                    value: 'active',
                                    child: Text(tr.text('active'))),
                                DropdownMenuItem(
                                    value: 'blocked',
                                    child: Text(tr.text('blocked'))),
                                DropdownMenuItem(
                                    value: 'suspended',
                                    child: Text(tr.text('suspended'))),
                              ],
                              onChanged: (value) => setDialogState(
                                  () => accountStatus = value ?? 'active'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: plan,
                              decoration:
                                  InputDecoration(labelText: tr.text('plan')),
                              items: [
                                DropdownMenuItem(
                                    value: 'trial',
                                    child: Text(tr.text('trial'))),
                                DropdownMenuItem(
                                    value: 'basic',
                                    child: Text(tr.text('basic'))),
                                DropdownMenuItem(
                                    value: 'pro', child: Text(tr.text('pro'))),
                              ],
                              onChanged: (value) =>
                                  setDialogState(() => plan = value ?? 'trial'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: subscriptionStatus,
                              decoration: InputDecoration(
                                  labelText: tr.text('subscription_status')),
                              items: [
                                DropdownMenuItem(
                                    value: 'trial',
                                    child: Text(tr.text('trial'))),
                                DropdownMenuItem(
                                    value: 'active',
                                    child: Text(tr.text('active'))),
                                DropdownMenuItem(
                                    value: 'expired',
                                    child: Text(tr.text('expired'))),
                                DropdownMenuItem(
                                    value: 'past_due',
                                    child: Text(tr.text('past_due'))),
                                DropdownMenuItem(
                                    value: 'cancelled',
                                    child: Text(tr.text('cancelled'))),
                                DropdownMenuItem(
                                    value: 'blocked',
                                    child: Text(tr.text('blocked'))),
                              ],
                              onChanged: (value) => setDialogState(
                                  () => subscriptionStatus = value ?? 'trial'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: devicesLimitController,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                  labelText: tr.text('device_limit')),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: trialEndsController,
                        decoration: InputDecoration(
                          labelText: tr.text('trial_ends_at'),
                          helperText: tr.text('example_trial_datetime'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(tr.text('direct_sync')),
                        subtitle: Text(tr.text('direct_sync_allowed')),
                        value: directSyncEnabled,
                        onChanged: (value) =>
                            setDialogState(() => directSyncEnabled = value),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    child: Text(tr.text('cancel'))),
                FilledButton.icon(
                  icon: const Icon(Icons.save_outlined),
                  label: Text(tr.text('save')),
                  onPressed: saving
                      ? null
                      : () async {
                        if (saving) return;
                        final username =
                            usernameController.text.trim().toLowerCase();
                        final storeName = storeNameController.text.trim();
                        final storeSlug =
                            storeSlugController.text.trim().toLowerCase();
                        final limit =
                            int.tryParse(devicesLimitController.text.trim()) ?? 0;
                        final trialText = trialEndsController.text.trim();
                        final trialEndsAt =
                            trialText.isEmpty ? null : DateTime.tryParse(trialText);
                        if (username.isEmpty || username.contains(' ')) {
                          setDialogState(() =>
                              localError = tr.text('username_required_no_spaces'));
                          return;
                        }
                        if (storeName.isEmpty) {
                          setDialogState(
                              () => localError = tr.text('store_name_required'));
                          return;
                        }
                        if (storeSlug.isEmpty || storeSlug.contains(' ')) {
                          setDialogState(() => localError =
                              tr.text('store_slug_required_no_spaces'));
                          return;
                        }
                        if (limit < 0) {
                          setDialogState(() => localError =
                              tr.text('device_limit_cannot_be_negative'));
                          return;
                        }
                        if (trialText.isNotEmpty && trialEndsAt == null) {
                          setDialogState(() =>
                              localError = tr.text('trial_date_format_invalid'));
                          return;
                        }
                        setDialogState(() {
                          saving = true;
                          localError = null;
                        });
                        final cache = AccountAuthCache.load();
                        final editPayload = <String, Object?>{
                          'accountId': subscriber.accountId,
                          'username': username.trim().toLowerCase(),
                          'fullName': fullNameController.text.trim(),
                          'storeName': storeName.trim(),
                          'storeSlug': storeSlug.trim().toLowerCase(),
                          'accountStatus': accountStatus,
                          'plan': plan,
                          'subscriptionStatus': subscriptionStatus,
                          'devicesLimit': limit,
                          'directSyncEnabled': directSyncEnabled,
                          'trialEndsAt':
                              trialEndsAt?.toUtc().toIso8601String() ?? '',
                        };
                        final payloadFingerprint =
                            AdminMutationIntentStore.fingerprintFor(editPayload);
                        try {
                          final requestId = await _adminIntentId(
                            cache: cache,
                            operation: 'subscriber_edit',
                            targetAccountId: subscriber.accountId,
                            payloadFingerprint: payloadFingerprint,
                          );
                          final result = await _service.updateAdminSubscriber(
                            adminToken: _platformAccessToken(cache),
                            subscriber: subscriber,
                            requestId: requestId,
                            username: username,
                            fullName: fullNameController.text,
                            storeName: storeName,
                            storeSlug: storeSlug,
                            accountStatus: accountStatus,
                            plan: plan,
                            subscriptionStatus: subscriptionStatus,
                            devicesLimit: limit,
                            directSyncEnabled: directSyncEnabled,
                            trialEndsAt: trialEndsAt,
                          );
                          if (!context.mounted) return;
                          if (!result.ok) {
                            await _clearAdminIntentId(
                              cache: cache,
                              operation: 'subscriber_edit',
                              targetAccountId: subscriber.accountId,
                              payloadFingerprint: payloadFingerprint,
                            );
                            setDialogState(() {
                              saving = false;
                              localError = result.message;
                            });
                            return;
                          }
                          await _clearAdminIntentId(
                            cache: cache,
                            operation: 'subscriber_edit',
                            targetAccountId: subscriber.accountId,
                            payloadFingerprint: payloadFingerprint,
                          );
                          Navigator.of(dialogContext).pop(true);
                        } catch (error) {
                          if (!context.mounted) return;
                          setDialogState(() {
                            saving = false;
                            localError = error.toString();
                          });
                        }
                      },
                ),
              ],
            );
          },
        );
      },
    );
    usernameController.dispose();
    fullNameController.dispose();
    storeNameController.dispose();
    storeSlugController.dispose();
    devicesLimitController.dispose();
    trialEndsController.dispose();
    if (saved == true) {
      if (!mounted) return;
      final tr = AppLocalizations.of(context);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr.text('subscriber_updated'))));
      await _load();
    }
  }

  Future<void> _deleteSubscriber(AdminSubscriber subscriber) async {
    final tr = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${tr.text('delete_subscriber')}?'),
        content: Text(tr.format('delete_subscriber_desc', {
          'loginName': subscriber.loginName,
        })),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(tr.text('cancel'))),
          FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error),
            icon: const Icon(Icons.delete_outline),
            label: Text(tr.text('delete')),
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final cache = AccountAuthCache.load();
    const operation = 'subscriber_delete';
    final payloadFingerprint = AdminMutationIntentStore.fingerprintFor(
      <String, Object?>{'accountId': subscriber.accountId},
    );
    late final AccountAuthResult result;
    try {
      final requestId = await _adminIntentId(
        cache: cache,
        operation: operation,
        targetAccountId: subscriber.accountId,
        payloadFingerprint: payloadFingerprint,
      );
      result = await _service.deleteAdminSubscriber(
        adminToken: _platformAccessToken(cache),
        subscriber: subscriber,
        requestId: requestId,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Delete result could not be confirmed: $error'),
        ),
      );
      await _load();
      return;
    }
    if (!mounted) return;
    if (!result.ok) {
      await _clearAdminIntentId(
        cache: cache,
        operation: operation,
        targetAccountId: subscriber.accountId,
        payloadFingerprint: payloadFingerprint,
      );
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(result.message)));
      return;
    }
    await _clearAdminIntentId(
      cache: cache,
      operation: operation,
      targetAccountId: subscriber.accountId,
      payloadFingerprint: payloadFingerprint,
    );
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr.text('subscriber_deleted'))));
    await _load();
  }

  Future<void> _issuePasswordReset(AdminSubscriber subscriber) async {
    final tr = AppLocalizations.of(context);
    final reasonController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr.text('issue_password_reset')),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(tr.text('issue_password_reset_confirm')),
              const SizedBox(height: 14),
              TextField(
                controller: reasonController,
                decoration: InputDecoration(
                  labelText: tr.text('issue_password_reset_reason'),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr.text('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr.text('issue_password_reset')),
          ),
        ],
      ),
    );
    final reason = reasonController.text.trim();
    reasonController.dispose();
    if (confirmed != true || !mounted) return;
    const operation = 'subscriber_password_reset';
    final payloadFingerprint = AdminMutationIntentStore.fingerprintFor(
      <String, Object?>{
        'accountId': subscriber.accountId,
        'reason': reason,
      },
    );
    final cache = AccountAuthCache.load();
    late final AccountAuthResult result;
    try {
      final requestId = await _adminIntentId(
        cache: cache,
        operation: operation,
        targetAccountId: subscriber.accountId,
        payloadFingerprint: payloadFingerprint,
      );
      result = await _service.createAdminPasswordReset(
        adminToken: _platformAccessToken(cache),
        subscriber: subscriber,
        reason: reason,
        requestId: requestId,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Reset request result could not be confirmed: $error'),
        ),
      );
      return;
    }
    if (!mounted) return;
    if (!result.ok) {
      await _clearAdminIntentId(
        cache: cache,
        operation: operation,
        targetAccountId: subscriber.accountId,
        payloadFingerprint: payloadFingerprint,
      );
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(result.message)));
      return;
    }
    await _clearAdminIntentId(
      cache: cache,
      operation: operation,
      targetAccountId: subscriber.accountId,
      payloadFingerprint: payloadFingerprint,
    );
    if (result.resetCode.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.message)),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr.text('reset_code_issued')),
        content: SelectableText(result.resetCode),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: result.resetCode));
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr.text('reset_code_copied'))),
                );
              }
            },
            icon: const Icon(Icons.copy),
            label: Text(tr.text('copy')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(tr.text('close')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tr = AppLocalizations.of(context);
    final visibleSubscribers = _visibleSubscribers;
    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            _AdminHeader(onRefresh: _loading ? null : _load),
            const SizedBox(height: 20),
            if (_error.isNotEmpty)
              _ErrorCard(message: _error, onRetry: _load)
            else ...[
              _OverviewGrid(
                accounts: _summaryInt('accounts'),
                stores: _summaryInt('stores'),
                trials: _summaryInt('trial_subscriptions'),
                active: _summaryInt('active_subscriptions'),
                expiredTrials: _summaryInt('expired_trials'),
              ),
              const SizedBox(height: 20),
              Card(
                elevation: 0,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                  side: BorderSide(color: theme.colorScheme.outlineVariant),
                ),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
                      child: _SubscribersToolbar(
                        count: visibleSubscribers.length,
                        total: _subscribers.length,
                        controller: _searchController,
                        statusFilter: _statusFilter,
                        onStatusChanged: (value) {
                          if (value == null) return;
                          setState(() => _statusFilter = value);
                        },
                      ),
                    ),
                    const Divider(height: 1),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.all(42),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (visibleSubscribers.isEmpty)
                      const _EmptyState()
                    else
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          headingRowHeight: 52,
                          dataRowMinHeight: 64,
                          dataRowMaxHeight: 74,
                          columns: [
                            DataColumn(label: Text(tr.text('subscriber'))),
                            DataColumn(label: Text(tr.text('store'))),
                            DataColumn(label: Text(tr.text('plan'))),
                            DataColumn(
                                label: Text(tr.text('subscription_status'))),
                            DataColumn(label: Text(tr.text('trial'))),
                            DataColumn(label: Text(tr.text('devices'))),
                            DataColumn(label: Text(tr.text('direct_sync'))),
                            DataColumn(label: Text(tr.text('created'))),
                            DataColumn(label: Text(tr.text('last_seen'))),
                            DataColumn(label: Text(tr.text('actions'))),
                          ],
                          rows: visibleSubscribers.map((subscriber) {
                            return DataRow(
                              cells: [
                                DataCell(_SubscriberIdentity(
                                    subscriber: subscriber)),
                                DataCell(_StoreCell(subscriber: subscriber)),
                                DataCell(_PlanBadge(plan: subscriber.plan)),
                                DataCell(_StatusBadge(
                                  label: subscriber.subscriptionStatus.isEmpty
                                      ? tr.text('unknown')
                                      : subscriber.subscriptionStatus,
                                  color: _statusColor(
                                      context, subscriber.subscriptionStatus),
                                  background: _statusBackground(
                                      context, subscriber.subscriptionStatus),
                                )),
                                DataCell(_TrialCell(
                                  date: _formatDate(subscriber.trialEndsAt),
                                  remaining: _formatTrialDays(
                                      context, subscriber.trialEndsAt),
                                  isExpired: subscriber.trialEndsAt != null &&
                                      subscriber.trialEndsAt!
                                          .toLocal()
                                          .isBefore(DateTime.now()),
                                )),
                                DataCell(Text(
                                    '${subscriber.deviceCount}/${subscriber.devicesLimit}')),
                                DataCell(_StatusBadge(
                                  label: subscriber.directSyncEnabled
                                      ? tr.text('enabled')
                                      : tr.text('off'),
                                  color: subscriber.directSyncEnabled
                                      ? Colors.green.shade700
                                      : Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                  background: subscriber.directSyncEnabled
                                      ? Colors.green.withValues(alpha: 0.10)
                                      : Theme.of(context)
                                          .colorScheme
                                          .surfaceContainerHighest,
                                )),
                                DataCell(
                                    Text(_formatDate(subscriber.createdAt))),
                                DataCell(
                                    Text(_formatDate(subscriber.lastSeenAt))),
                                DataCell(_ActionsCell(
                                  onEdit: () => _editSubscriber(subscriber),
                                  onDelete: () => _deleteSubscriber(subscriber),
                                  onResetPassword: () =>
                                      _issuePasswordReset(subscriber),
                                )),
                              ],
                            );
                          }).toList(growable: false),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AdminHeader extends StatelessWidget {
  const _AdminHeader({required this.onRefresh});

  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tr = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          colors: [
            theme.colorScheme.primaryContainer,
            theme.colorScheme.surfaceContainerHighest,
          ],
        ),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(Icons.admin_panel_settings,
                color: theme.colorScheme.onPrimary),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr.text('ventio_admin_console'),
                    style: theme.textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(
                  tr.text('admin_console_desc'),
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          FilledButton.icon(
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh),
            label: Text(tr.text('refresh')),
          ),
        ],
      ),
    );
  }
}

class _OverviewGrid extends StatelessWidget {
  const _OverviewGrid({
    required this.accounts,
    required this.stores,
    required this.trials,
    required this.active,
    required this.expiredTrials,
  });

  final int accounts;
  final int stores;
  final int trials;
  final int active;
  final int expiredTrials;

  @override
  Widget build(BuildContext context) {
    final tr = AppLocalizations.of(context);
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        _SummaryCard(
            label: tr.text('accounts'),
            value: accounts,
            icon: Icons.people_alt_outlined),
        _SummaryCard(
            label: tr.text('stores'),
            value: stores,
            icon: Icons.storefront_outlined),
        _SummaryCard(
            label: tr.text('trial_status'),
            value: trials,
            icon: Icons.hourglass_top_outlined),
        _SummaryCard(
            label: tr.text('active'),
            value: active,
            icon: Icons.verified_outlined),
        _SummaryCard(
            label: tr.text('expired_trials'),
            value: expiredTrials,
            icon: Icons.warning_amber_outlined),
      ],
    );
  }
}
