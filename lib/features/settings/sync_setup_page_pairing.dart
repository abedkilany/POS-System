// ignore_for_file: invalid_use_of_protected_member
part of 'sync_setup_page.dart';

const _pendingDirectPairingBootstrapKey =
    'direct_pairing_pending_bootstrap_v1';
const _secureDirectBootstrapKey = 'direct_pairing_bootstrap_resume_v1';
const _directDeviceProgressKey = 'host_authoritative_sync_device_state_v1';

class _DirectBootstrapPreimage {
  const _DirectBootstrapPreimage({
    required this.previous,
    required this.provisional,
    required this.direct,
    required this.scalars,
  });

  final AppIdentity previous;
  final AppIdentity provisional;
  final DirectSyncSettings direct;
  final Map<String, String?> scalars;

  static Future<_DirectBootstrapPreimage?> read() async {
    final raw = await LocalDatabaseService.readSecureStringStrict(
      _secureDirectBootstrapKey,
    );
    if (raw == null || raw.isEmpty) return null;
    final value = jsonDecode(raw) as Map<String, dynamic>;
    return _DirectBootstrapPreimage(
      previous: AppIdentity.fromJson(value['previous'] as Map<String, dynamic>),
      provisional: AppIdentity.fromJson(value['provisional'] as Map<String, dynamic>),
      direct: DirectSyncSettings.fromJson(value['direct'] as Map<String, dynamic>),
      scalars: Map<String, String?>.from(value['scalars'] as Map),
    );
  }

  Future<void> save() => LocalDatabaseService.setSecureStringStrict(
        _secureDirectBootstrapKey,
        jsonEncode({
          'previous': previous.toJson(),
          'provisional': provisional.toJson(),
          'direct': direct.toJson(),
          'scalars': scalars,
        }),
      );

  static bool sameIdentity(AppIdentity a, AppIdentity b) {
    Map<String, dynamic> stable(AppIdentity identity) => identity.toJson()
      ..remove('updatedAt')
      ..remove('createdAt');
    return jsonEncode(stable(a)) == jsonEncode(stable(b));
  }

  bool get scalarsRestored => scalars.entries.every(
        (entry) => LocalDatabaseService.getString(entry.key) == entry.value,
      );
}

extension _SyncSetupPairing on _SyncSetupPageState {
  UnifiedSyncEngine _directBootstrapEngine() =>
      widget.directEngineBuilder?.call(widget.store) ??
      UnifiedSyncFactory.directEngine(widget.store);

  bool _snapshotWasCommitted(AppIdentity provisional) {
    final raw = LocalDatabaseService.getString('direct_snapshot_pending_ack_v1');
    if (raw == null || raw.isEmpty) return false;
    final receipt = jsonDecode(raw) as Map<String, dynamic>;
    return receipt['deviceId'] == provisional.deviceId &&
        receipt['storeId'] == provisional.storeId &&
        receipt['branchId'] == provisional.branchId &&
        receipt['storeEpoch'] == provisional.storeEpoch &&
        receipt['hostDeviceId'] == provisional.hostDeviceId;
  }

  Future<void> _restoreUncommittedDirectSetup(_DirectBootstrapPreimage? preimage) async {
    if (preimage == null || _snapshotWasCommitted(preimage.provisional) ||
        (preimage.scalarsRestored && _DirectBootstrapPreimage.sameIdentity(
          widget.store.runtime.identity, preimage.previous,
        ))) {
      return;
    }
    await UnifiedSyncFactory.disposeDirect(widget.store);
    await widget.store.runtime.restoreDirectBootstrapPreimage(
      provisional: preimage.provisional,
      previous: preimage.previous,
      scalarPreimages: preimage.scalars,
    );
  }

  bool _matchesPendingDirectBootstrapScope(
    AppIdentity identity,
    DirectSyncSettings settings,
  ) {
    final raw =
        LocalDatabaseService.getString(_pendingDirectPairingBootstrapKey);
    if (raw == null || raw.trim().isEmpty) return false;
    try {
      final scope = jsonDecode(raw) as Map<String, dynamic>;
      return scope['apiBaseUrl'] == settings.apiBaseUrl &&
          scope['storeId'] == identity.storeId &&
          scope['branchId'] == identity.branchId &&
          scope['peerDeviceId'] == settings.peerDeviceId &&
          scope['deviceId'] == identity.deviceId &&
          scope['hostDeviceId'] == identity.hostDeviceId;
    } catch (_) {
      return false;
    }
  }

  Future<void> _savePendingDirectBootstrapScope(
    AppIdentity identity,
    DirectSyncSettings settings,
  ) async {
    if (!identity.isClient ||
        identity.deviceToken.trim().isEmpty ||
        identity.hostDeviceId.trim().isEmpty ||
        settings.peerDeviceId.trim() != identity.hostDeviceId.trim() ||
        !settings.hasBootstrapConfiguration ||
        settings.setupComplete) {
      throw StateError('Direct pairing did not persist a resumable scope.');
    }
    await LocalDatabaseService.setString(
      _pendingDirectPairingBootstrapKey,
      jsonEncode(<String, Object?>{
        'apiBaseUrl': settings.apiBaseUrl,
        'storeId': identity.storeId,
        'branchId': identity.branchId,
        'peerDeviceId': settings.peerDeviceId,
        'deviceId': identity.deviceId,
        'hostDeviceId': identity.hostDeviceId,
      }),
    );
  }

  Future<void> _scanQr() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PageTimingScope(
          key: const ValueKey('BarcodeScannerPage'),
          pageKey: 'BarcodeScannerPage',
          pageLabel: 'Barcode scanner',
          child: BarcodeScannerPage(
            title: AppLocalizations.of(context).text('scan_pairing_qr'),
            helpText: AppLocalizations.of(context).text('scan_pairing_qr_help'),
            formats: const [BarcodeFormat.qrCode],
          ),
        ),
      ),
    );
    if (code == null || code.trim().isEmpty) return;
    _applyScannedPayload(code.trim());
  }

  void _applyScannedPayload(String raw) {
    if (LocalDatabaseService.getString(
          _pendingDirectPairingBootstrapKey,
        ) !=
        null) {
      _setStatus(
        'A Direct snapshot setup is still pending. Retry it before scanning another pairing profile.',
        type: _SetupStatus.error,
      );
      return;
    }
    String code = raw;
    String apiBaseUrl = '';
    String peerDeviceId = '';
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final transport = (decoded['transport'] ??
                decoded['syncType'] ??
                decoded['type'] ??
                '')
            .toString()
            .toLowerCase();
        if (transport.contains('lan')) {
          _mode = _ConnectMode.lan;
        } else if (transport.contains('direct') ||
            transport.contains('direct')) {
          _mode = _ConnectMode.direct;
        }

        final host =
            (decoded['host'] ?? decoded['hostIp'] ?? decoded['ip'] ?? '')
                .toString();
        final port = (decoded['port'] ?? '').toString();
        final token = (decoded['pairingCode'] ??
                decoded['pairing_code'] ??
                decoded['code'] ??
                decoded['token'] ??
                decoded['pairingToken'] ??
                '')
            .toString();
        apiBaseUrl = (decoded['apiBaseUrl'] ?? decoded['apiUrl'] ?? '')
            .toString()
            .trim();
        peerDeviceId = (decoded['hostDeviceId'] ?? '').toString().trim();
        final expiresAtRaw =
            (decoded['expiresAt'] ?? decoded['expires_at'] ?? '').toString();
        _qrExpiresAt = DateTime.tryParse(expiresAtRaw);

        if (host.trim().isNotEmpty) _hostController.text = host.trim();
        if (port.trim().isNotEmpty) _portController.text = port.trim();

        code = token.trim().isNotEmpty ? token.trim() : raw;
      }
    } catch (_) {
      // Plain pairing code. Keep it as-is.
    }

    if (_mode == _ConnectMode.direct && apiBaseUrl.isNotEmpty) {
      final existingDirect = DirectSyncSettings.load();
      unawaited(DirectSyncSettings(
        apiBaseUrl: apiBaseUrl,
        peerDeviceId: peerDeviceId,
        // QR metadata may contain the Host device id, but it is not proof that
        // the Store Snapshot was imported successfully.
        setupComplete: false,
        autoSyncEnabled: existingDirect.autoSyncEnabled,
        stunServer: existingDirect.stunServer,
        stunServers: existingDirect.stunServers,
        turnServers: existingDirect.turnServers,
        iceTransportPolicy: existingDirect.iceTransportPolicy,
        iceCandidatePoolSize: existingDirect.iceCandidatePoolSize,
      ).save());
    }

    setState(() {
      if (_mode == _ConnectMode.lan) {
        _lanTokenController.text = code;
      } else {
        _directPairingCodeController.text = code;
      }
      _status = AppLocalizations.of(context).text('qr_detected_connecting');
      _statusType = _SetupStatus.info;
      _syncQrStatusFromInput();
    });
    Future.microtask(() async {
      if (!mounted || _busy) return;
      if (_mode == _ConnectMode.lan &&
          _lanTokenController.text.trim().isNotEmpty) {
        await _connectLan();
      } else if (_mode == _ConnectMode.direct &&
          _directPairingCodeController.text.trim().isNotEmpty) {
        await _connectDirect();
      }
    });
  }

  Future<void> _connectLan() async {
    final tr = AppLocalizations.of(context);
    final connectLanStart = tr.text('connect_lan_start');
    final hostIpRequiredLan = tr.text('host_ip_required_lan');
    final lanPairingCodeRequired = tr.text('lan_pairing_code_required');
    final claimingLanPairing = tr.text('claiming_lan_pairing');
    final connectedLanSignIn = tr.text('connected_lan_sign_in');
    final lanConnectionFailed = tr.text('lan_connection_failed');

    _beginConnectionAttempt(connectLanStart);
    try {
      final secret = _lanTokenController.text.trim();
      final host = _hostController.text.trim();
      if (host.isEmpty) {
        setState(() => _qrStatus = _ClientPairingState.noCode);
        _setStatus(hostIpRequiredLan, type: _SetupStatus.warning);
        return;
      }
      if (secret.isEmpty) {
        setState(() => _qrStatus = _ClientPairingState.noCode);
        _setStatus(lanPairingCodeRequired, type: _SetupStatus.warning);
        return;
      }

      _setStatus(claimingLanPairing);
      final result = await _lanEngine().claimPairingCode(secret,
          onProgress: (value, label) {
        _addConnectionLog('LAN progress ${(value * 100).round()}%: $label');
        _setSnapshotProgress(value, label);
      });
      if (!result.ok) {
        _addConnectionLog('FAILED: ${result.message}');
        _markQrFailed(result.message);
        _setStatus(result.message, type: _SetupStatus.error);
        return;
      }

      await _finishSuccessfulConnection(connectedLanSignIn);
      _addConnectionLog('SUCCESS: LAN pairing completed');
    } catch (error) {
      _addConnectionLog('EXCEPTION: $error');
      _markQrFailed(error.toString());
      _setStatus(_friendlyErrorMessage(error, fallback: lanConnectionFailed),
          type: _SetupStatus.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connectDirect() async {
    _beginConnectionAttempt('Connecting directly to Host...');
    final previousIdentity = widget.store.runtime.identity;
    final previousDirectSettings = DirectSyncSettings.load();
    final scalarPreimages = <String, String?>{
      DirectSyncSettings.storageKey: LocalDatabaseService.getString(
        DirectSyncSettings.storageKey,
      ),
      _directDeviceProgressKey: LocalDatabaseService.getString(
        _directDeviceProgressKey,
      ),
    };
    _DirectBootstrapPreimage? preimage;
    var protectedPreimageAvailable = false;
    var snapshotCompleted = false;
    var provisionalPairingCreated = false;
    final hasProvisionalDirectBootstrap = previousIdentity.isClient &&
        previousIdentity.activeSyncTransportNormalized == 'direct' &&
        previousIdentity.deviceToken.trim().isNotEmpty &&
        previousIdentity.hostDeviceId.trim().isNotEmpty &&
        previousDirectSettings.hasBootstrapConfiguration &&
        previousDirectSettings.peerDeviceId.trim() ==
            previousIdentity.hostDeviceId.trim() &&
        !previousDirectSettings.setupComplete;
    var pendingDirectBootstrap = hasProvisionalDirectBootstrap &&
        _matchesPendingDirectBootstrapScope(
          previousIdentity,
          previousDirectSettings,
        );

    try {
      if (LocalDatabaseService.isSqliteAuthoritative &&
          LocalDatabaseService.getString(_pendingDirectPairingBootstrapKey) != null) {
        preimage = await _DirectBootstrapPreimage.read();
        protectedPreimageAvailable = preimage != null;
      }
      if (preimage != null &&
          preimage.scalarsRestored &&
          _DirectBootstrapPreimage.sameIdentity(previousIdentity, preimage.previous) &&
          _matchesPendingDirectBootstrapScope(preimage.provisional, preimage.direct)) {
        if (_directPairingCodeController.text.trim().isNotEmpty) {
          _setStatus(
            'Direct snapshot setup is still pending. Retry before entering a new code.',
            type: _SetupStatus.error,
          );
          return;
        }
        pendingDirectBootstrap = true;
        await widget.store.runtime.updateIdentityDuringSetup(preimage.provisional);
        await preimage.direct.save();
      } else if (preimage != null &&
          (!pendingDirectBootstrap ||
              !_DirectBootstrapPreimage.sameIdentity(
                previousIdentity, preimage.provisional,
              ))) {
        throw StateError('The pending Direct authorization is for a different setup.');
      }
      if (hasProvisionalDirectBootstrap && !pendingDirectBootstrap) {
        _setStatus(
          'A Direct setup is pending for a different profile. Restore its saved profile and retry before changing pairing scope.',
          type: _SetupStatus.error,
        );
        return;
      }
      if (pendingDirectBootstrap &&
          _directPairingCodeController.text.trim().isNotEmpty) {
        _setStatus(
          'Direct snapshot setup is still pending. Retry it before entering a new pairing code.',
          type: _SetupStatus.error,
        );
        return;
      }
      if (!pendingDirectBootstrap) {
        final code = _directPairingCodeController.text.trim();
        if (code.isEmpty) {
          setState(() => _qrStatus = _ClientPairingState.noCode);
          _setStatus('Direct pairing code is required.',
              type: _SetupStatus.warning);
          return;
        }
        final pairingEngine = _directBootstrapEngine();
        final claim = await pairingEngine.claimPairingCode(code,
            onProgress: (value, label) {
          _addConnectionLog('DIRECT ${(value * 100).round()}%: $label');
          _setSnapshotProgress(value, label);
        });
        if (!claim.ok) {
          _markQrFailed(claim.message);
          _setStatus(claim.message, type: _SetupStatus.error);
          return;
        }
        provisionalPairingCreated = true;
        await _savePendingDirectBootstrapScope(
          widget.store.runtime.identity,
          DirectSyncSettings.load(),
        );
        if (LocalDatabaseService.isSqliteAuthoritative) {
          preimage = _DirectBootstrapPreimage(
            previous: previousIdentity,
            provisional: widget.store.runtime.identity,
            direct: DirectSyncSettings.load(),
            scalars: scalarPreimages,
          );
          await preimage.save();
          protectedPreimageAvailable = true;
        }
      }
      final syncEngine = _directBootstrapEngine();
      final snapshot = await syncEngine.rebuildFromHostSnapshot(
        onProgress: (value, label) {
          _addConnectionLog(
              'DIRECT SNAPSHOT ${(value * 100).round()}%: $label');
          _setSnapshotProgress(value, label);
        },
      );
      if (!snapshot.ok) {
        await _restoreUncommittedDirectSetup(preimage);
        _directPairingCodeController.clear();
        SyncDiagnosticsLog.add(
          '[DIRECT_PAIRING] snapshot remains pending; retry will reuse provisional claim',
        );
        _markQrFailed(snapshot.message);
        _setStatus(
          '${snapshot.message} Direct setup remains pending; retry to finish.',
          type: _SetupStatus.error,
        );
        return;
      }
      snapshotCompleted = true;
      provisionalPairingCreated = false;
      await LocalDatabaseService.deleteString(
        _pendingDirectPairingBootstrapKey,
      );
      if (preimage != null) {
        await LocalDatabaseService.deleteSecureString(_secureDirectBootstrapKey);
      }
      await _finishSuccessfulConnection('Direct connection completed.');
    } catch (error) {
      final pendingAfterError =
          provisionalPairingCreated || pendingDirectBootstrap;
      if (pendingAfterError) {
        if (protectedPreimageAvailable && !snapshotCompleted) {
          try {
            await _restoreUncommittedDirectSetup(preimage);
          } catch (restoreError) {
            SyncDiagnosticsLog.add(
              '[DIRECT_PAIRING] local setup rollback failed: $restoreError',
            );
          }
        }
        SyncDiagnosticsLog.add(
          '[DIRECT_PAIRING] snapshot remains pending; retry will reuse provisional claim',
        );
        _directPairingCodeController.clear();
      }
      _markQrFailed(error.toString());
      final pendingMessage = pendingAfterError
          ? ' Setup remains pending; retry to finish.'
          : '';
      _setStatus(
        'Direct connection failed: $error$pendingMessage',
        type: _SetupStatus.error,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect() {
    if (_mode == _ConnectMode.lan) return _connectLan();
    return _connectDirect();
  }
}
