import 'dart:convert';

import 'package:ventio/core/contracts/application_session.dart';
import '../../models/sync_change.dart';
import '../sync_unified/sync_contracts.dart';
import '../sync_unified/sync_device_state.dart';
import '../sync_unified/sync_transport_adapter.dart';
import '../sync_unified/unified_snapshot_lifecycle.dart';
import 'authenticated_peer_session.dart';
import 'branch_sale_warehouse.dart';
import 'unified_sync_core_service.dart';
import 'direct_peer_protocol.dart';
import 'direct_sync_settings.dart';
import 'local_database_service.dart';
import 'sync_diagnostics_log.dart';

class _DirectPullJob {
  _DirectPullJob({
    required this.id,
    required this.chunks,
    required this.generatedAt,
    required this.generatedSequence,
    required this.hasMoreChanges,
  });

  final String id;
  final List<List<dynamic>> chunks;
  final String generatedAt;
  final int generatedSequence;
  final bool hasMoreChanges;
  final Set<int> servedIndexes = <int>{0};
}

/// Implements the Host-side Direct request protocol.
///
/// Only sync commands are handled here. The signaling server never sees these
/// frames because they are sent through the established data channel.
class DirectHostSyncEndpoint {
  static const int _maxChangePayloadBytes = 16 * 1024;
  static const int _maxPullChunkBytes = 8 * 1024;

  DirectHostSyncEndpoint(
    this.store, {
    this.authenticatedDeviceId,
    this.authorization,
  }) : _authenticatedHostDeviceId = store.runtime.identity.deviceId,
       _core = UnifiedSyncCoreService(store.sync);

  final SyncSession store;
  final String? authenticatedDeviceId;
  final DirectHostAuthorization? authorization;
  final String _authenticatedHostDeviceId;
  final UnifiedSyncCoreService _core;
  List<Map<String, dynamic>>? _snapshotChunks;
  int? _snapshotSequence;
  final Map<String, _DirectPullJob> _pullJobs = <String, _DirectPullJob>{};

  bool _canSyncSaleWarehouse(Map<String, dynamic> payload) {
    final identity = store.runtime.identity;
    return authenticatedDeviceId != null &&
        authenticatedDeviceId == payload['deviceId'] &&
        authorization?.storeId == identity.storeId &&
        authorization?.branchId == identity.branchId &&
        authorization?.storeEpoch == identity.storeEpoch &&
        payload['storeEpoch'] == identity.storeEpoch &&
        identity.isHost;
  }

  Future<Map<String, dynamic>> handleRequest(
    String requestKind,
    Map<String, dynamic> payload,
  ) async {
    SyncDiagnosticsLog.add(
        '[SYNC_TRACE] host protocol dispatch kind=$requestKind requestId=${payload['requestId'] ?? '-'}');
    // The authenticated transport identifies a specific client and Store
    // epoch. Apply that binding to EVERY protocol route, not just snapshots:
    // a generic ACK or push must never advance another peer's durable cursor.
    final deviceId = payload['deviceId']?.toString().trim() ?? '';
    _checkAuthenticatedScope(deviceId);
    if (authenticatedDeviceId != null && payload['storeEpoch'] != null &&
        payload['storeEpoch'] != authorization?.storeEpoch) {
      throw StateError('Direct request is outside the authenticated peer scope.');
    }
    switch (requestKind) {
      case 'direct_client_push':
        return _handlePush(payload);
      case 'direct_client_pull':
        return _handlePull(payload);
      case 'direct_client_pull_chunk':
        return _handlePullChunk(payload);
      case 'direct_client_ack':
        return _handleAck(payload);
      case 'direct_client_snapshot_manifest':
        return _handleSnapshotManifest(payload);
      case 'direct_client_snapshot_chunk':
        return _handleSnapshotChunk(payload);
      default:
        throw StateError('Unknown Direct request kind: $requestKind');
    }
  }

  static const issuedSnapshotKeyPrefix = 'direct_snapshot_issued_v1_';
  static const issuedPullKeyPrefix = 'direct_pull_issued_v1_';

  void _checkAuthenticatedScope(String deviceId) {
    if (authenticatedDeviceId != null && !_isAuthenticatedSnapshotPeer(deviceId)) {
      throw StateError('Direct request is outside the authenticated peer scope.');
    }
  }

  bool _isAuthenticatedSnapshotPeer(String deviceId) {
    final identity = store.runtime.identity;
    return identity.isHost && identity.deviceId == _authenticatedHostDeviceId &&
        deviceId.isNotEmpty &&
        authenticatedDeviceId == deviceId &&
        authorization?.storeId == identity.storeId &&
        authorization?.branchId == identity.branchId &&
        authorization?.storeEpoch == identity.storeEpoch;
  }

  String _issuedSnapshotKey(String deviceId) =>
      _scopedReceiptKey(issuedSnapshotKeyPrefix, deviceId);

  String _issuedPullKey(String deviceId) =>
      _scopedReceiptKey(issuedPullKeyPrefix, deviceId);

  String _scopedReceiptKey(String prefix, String deviceId) {
    final identity = store.runtime.identity;
    final scope = base64Url.encode(utf8.encode(jsonEncode([
      identity.storeId, identity.branchId, identity.storeEpoch,
      identity.deviceId, deviceId,
    ])));
    return '$prefix$scope';
  }

  Future<void> _recordIssuedPull(String deviceId, _DirectPullJob job) async {
    _checkAuthenticatedScope(deviceId);
    final cursor = DateTime.tryParse(job.generatedAt);
    if (cursor == null || job.generatedSequence < 0) {
      throw StateError('Direct pull has no verifiable cursor.');
    }
    final key = _issuedPullKey(deviceId);
    await LocalDatabaseService.setString(key, jsonEncode({
      'jobId': job.id, 'cursor': cursor.toIso8601String(),
      'sequence': job.generatedSequence,
    }));
    _checkAuthenticatedScope(deviceId);
    if (key != _issuedPullKey(deviceId)) {
      throw StateError('Direct pull scope changed during issuance.');
    }
  }

  Future<Map<String, dynamic>> _handleSnapshotManifest(
      Map<String, dynamic> payload) async {
    final deviceId = payload['deviceId']?.toString().trim() ?? '';
    if (authenticatedDeviceId != null && !_isAuthenticatedSnapshotPeer(deviceId)) {
      throw StateError('Direct snapshot is outside the authenticated peer scope.');
    }
    final receiptKey = _isAuthenticatedSnapshotPeer(deviceId)
        ? _issuedSnapshotKey(deviceId) : null;
    final currentSequence = store.sync.latestStoredAuthoritativeSequence;
    if (_snapshotChunks == null || _snapshotSequence != currentSequence) {
      final chunks = await store.sync.exportSnapshotChunks(
        kind: 'full_store',
        // WebRTC data channels are not a good place for very large messages.
        // Keep each response small enough for mobile and desktop peers alike.
        maxEncodedPayloadBytes: 12 * 1024,
      );
      _snapshotChunks = chunks;
      // Pin the sequence that triggered this manifest. If a write races with
      // export, the next manifest will refresh the cache again.
      _snapshotSequence = currentSequence;
    }
    final chunks = _snapshotChunks!;
    if (receiptKey != null) {
      if (!_isAuthenticatedSnapshotPeer(deviceId) ||
          receiptKey != _issuedSnapshotKey(deviceId) || chunks.isEmpty) {
        throw StateError('Direct snapshot scope changed during export.');
      }
      final snapshotJson = jsonEncode(store.sync.snapshotPayloadFromChunks(chunks));
      final cursor = store.sync.snapshotGeneratedAtFromJson(snapshotJson);
      final sequence = store.sync.snapshotGeneratedSequenceFromJson(snapshotJson);
      final jobId = chunks.first['jobId']?.toString() ?? '';
      if (jobId.isEmpty) throw StateError('Direct snapshot job is missing.');
      // Persist before handing the manifest to the peer. One current issued
      // generation per authenticated peer survives a connection/process restart.
      await LocalDatabaseService.setString(receiptKey, jsonEncode({
        'jobId': jobId, 'cursor': cursor.toIso8601String(), 'sequence': sequence,
      }));
      _checkAuthenticatedScope(deviceId);
      if (receiptKey != _issuedSnapshotKey(deviceId)) {
        throw StateError('Direct snapshot scope changed during issuance.');
      }
    }
    return {
      'totalChunks': chunks.length,
      'jobId': chunks.isEmpty ? '' : chunks.first['jobId'],
      'generatedAt': chunks.isEmpty ? '' : chunks.first['generatedAt'],
      'snapshotKind': 'full_store',
      if (receiptKey != null) 'snapshotAckContract': 1,
    };
  }

  Future<Map<String, dynamic>> _handleSnapshotChunk(
    Map<String, dynamic> payload,
  ) async {
    final deviceId = payload['deviceId']?.toString().trim() ?? '';
    if (authenticatedDeviceId != null && !_isAuthenticatedSnapshotPeer(deviceId)) {
      throw StateError('Direct snapshot chunk is outside the authenticated peer scope.');
    }
    final index = int.tryParse(payload['index']?.toString() ?? '') ?? -1;
    final chunks = _snapshotChunks;
    if (chunks == null) {
      throw StateError('Direct snapshot manifest must be requested first.');
    }
    final requestedJobId = payload['jobId']?.toString();
    if (authenticatedDeviceId != null && (requestedJobId == null || requestedJobId.isEmpty)) {
      throw StateError('Direct snapshot chunk requires the issued job ID.');
    }
    final currentJobId =
        chunks.isEmpty ? '' : chunks.first['jobId']?.toString();
    if (requestedJobId != null && requestedJobId != currentJobId) {
      throw StateError(
        'Direct snapshot generation changed; request a new manifest.',
      );
    }
    if (index < 0 || index >= chunks.length) {
      throw StateError('Invalid Direct snapshot chunk index: $index.');
    }
    return {
      'chunk': chunks[index],
      'index': index,
      'totalChunks': chunks.length
    };
  }

  Future<Map<String, dynamic>> _handlePush(Map<String, dynamic> payload) async {
    final rawChanges = payload['changes'] as List<dynamic>? ?? const [];
    SyncDiagnosticsLog.add(
        '[SYNC_TRACE] host push received count=${rawChanges.length} device=${payload['deviceId'] ?? '-'}');
    final deviceId = payload['deviceId']?.toString().trim() ?? '';
    final decoded = _core.decodeRemoteChanges(rawChanges);
    if (authenticatedDeviceId != null) {
      _checkAuthenticatedScope(deviceId);
      final identity = store.runtime.identity;
      for (final change in decoded) {
        final metadata = change.payload['_syncV2'];
        // Bind envelope origin before filtering local echoes. Existing legacy
        // envelopes may lack company/branch metadata; explicit mismatches
        // and every contradictory V2 source identity are rejected.
        if (change.deviceId != deviceId ||
            (change.storeId.isNotEmpty && change.storeId != identity.storeId) ||
            (change.branchId.isNotEmpty && change.branchId != identity.branchId) ||
            change.storeEpoch != identity.storeEpoch ||
            (metadata != null && (metadata is! Map ||
                metadata['sourceDeviceId'] != deviceId))) {
          throw StateError('Direct change origin is outside the authenticated peer scope.');
        }
      }
    }
    final changes = _core.filterOutLocalEchoes(decoded);
    if (_core.containsHostOnlyOperation(changes)) {
      throw StateError('Reset data can only be initiated on the Host device.');
    }
    final applyWatch = Stopwatch()..start();
    final accepted = await _core.acceptClientChangesOnHost(
      changes,
      mirrorToDirect: false,
      verifyApplied: true,
    );
    _checkAuthenticatedScope(deviceId);
    applyWatch.stop();
    SyncDiagnosticsLog.add(
        '[SYNC_TRACE] host push applied accepted=${accepted.ackIds.length} rejected=${accepted.rejected.length} applyMs=${applyWatch.elapsedMilliseconds} hostSequence=${store.sync.latestStoredAuthoritativeSequence}');
    final sequence = int.tryParse(
          payload['sequence']?.toString() ??
              payload['lastAppliedSequence']?.toString() ??
              '',
        ) ??
        0;
    if (deviceId.isNotEmpty) {
      await SyncDeviceStateStore.recordPeerSyncResult(
        deviceId: deviceId,
        transport: 'direct',
        // A push proves upload/liveness, not receipt of any Host changes.
        // Keep pre-existing legacy behavior only on the unbound endpoint.
        ackSequence: authenticatedDeviceId == null ? sequence : null,
        appliedSequence: authenticatedDeviceId == null ? sequence : null,
      );
      _checkAuthenticatedScope(deviceId);
    }
    return {
      'ackIds': accepted.ackIds,
      'rejected': accepted.rejected.entries
          .map((entry) => {'id': entry.key, 'reason': entry.value})
          .toList(),
      'latestSequence': store.sync.latestStoredAuthoritativeSequence,
    };
  }

  bool _canUsePullFloor(String deviceId, int sequence, DateTime? cursor) {
    if (sequence < 0 || sequence > store.sync.latestStoredAuthoritativeSequence) {
      return false;
    }
    final peers = SyncDeviceStateStore.loadPeerStates()
        .where((peer) => peer.deviceId == deviceId);
    final peer = peers.isEmpty ? null : peers.first;
    if (peer != null && sequence <= peer.lastAckSequence &&
        (cursor == null || (peer.lastAckCursor != null &&
            !cursor.isAfter(peer.lastAckCursor!)))) {
      // Preserve the durable prior Host cursor, including LAN/legacy state;
      // it is not retrospective proof of historic client data.
      return true;
    }
    // Recover when the Client durably applied a fully issued pull but its
    // explicit ACK response was lost. Do not trust an arbitrary since floor.
    final raw = LocalDatabaseService.getString(_issuedPullKey(deviceId));
    if (raw == null || raw.isEmpty || cursor == null) return false;
    final issued = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    final issuedCursor = DateTime.tryParse(issued['cursor']?.toString() ?? '');
    return issued['sequence'] == sequence && issuedCursor != null &&
        cursor.isAtSameMomentAs(issuedCursor);
  }

  Future<Map<String, dynamic>> _handlePull(Map<String, dynamic> payload) async {
    final deviceId = payload['deviceId']?.toString().trim() ?? '';
    final sinceSequence = int.tryParse(
          payload['sinceSequence']?.toString() ??
              payload['since_sequence']?.toString() ??
              '0',
        ) ??
        0;
    SyncDiagnosticsLog.add(
        '[SYNC_TRACE] host pull received device=${payload['deviceId'] ?? '-'} sinceSequence=$sinceSequence');
    final since = DateTime.tryParse(
      payload['since']?.toString() ?? payload['sinceAt']?.toString() ?? '',
    );
    if ((sinceSequence <= 0 && since == null) ||
        (authenticatedDeviceId != null && !_canUsePullFloor(deviceId, sinceSequence, since))) {
      SyncDiagnosticsLog.add('[SYNC_TRACE] host pull requiresSnapshot=true');
      return {
        'needsSnapshot': true,
        'changes': const <dynamic>[],
        'generatedSequence': store.sync.latestStoredAuthoritativeSequence,
      };
    }
    final exportWatch = Stopwatch()..start();
    final decoded = jsonDecode(
      store.sync.exportChangesJson(
        since: since,
        sinceSequence: sinceSequence,
        maxEncodedPayloadBytes: _maxChangePayloadBytes,
      ),
    ) as Map<String, dynamic>;
    exportWatch.stop();
    if (decoded['needsSnapshot'] == true) {
      return {
        'needsSnapshot': true, 'changes': const <dynamic>[],
        'generatedSequence': decoded['generatedSequence'],
      };
    }
    final changes = decoded['changes'] as List<dynamic>? ?? const <dynamic>[];
    final chunks = _splitPullChunks(changes);
    final pullId =
        'pull-${DateTime.now().microsecondsSinceEpoch}-${_pullJobs.length}';
    final job = _DirectPullJob(
      id: pullId,
      chunks: chunks,
      generatedAt: decoded['generatedAt']?.toString() ?? '',
      generatedSequence:
          int.tryParse(decoded['generatedSequence']?.toString() ?? '') ?? 0,
      hasMoreChanges: decoded['hasMoreChanges'] == true,
    );
    if (chunks.length > 1) {
      _pullJobs[pullId] = job;
      while (_pullJobs.length > 64) {
        _pullJobs.remove(_pullJobs.keys.first);
      }
    } else if (authenticatedDeviceId != null) {
      await _recordIssuedPull(deviceId, job);
    }
    _checkAuthenticatedScope(deviceId);
    SyncDiagnosticsLog.add(
        '[SYNC_TRACE] host pull response changes=${changes.length} chunks=${chunks.length} exportMs=${exportWatch.elapsedMilliseconds} generatedSequence=${decoded['generatedSequence'] ?? 0} hasMore=${decoded['hasMoreChanges'] == true}');
    final selection = _canSyncSaleWarehouse(payload)
        ? BranchSaleWarehouse.exportSelection(store.runtime.identity)
        : null;
    return {
      'pullChunked': true,
      'pullId': pullId,
      'chunkIndex': 0,
      'totalChunks': chunks.length,
      'changes': chunks.first,
      'generatedAt': job.generatedAt,
      'generatedSequence': job.generatedSequence,
      'hasMoreChanges': job.hasMoreChanges,
      'needsSnapshot': false,
      if (selection != null) 'branchSaleWarehouse': selection,
    };
  }

  Future<Map<String, dynamic>> _handlePullChunk(
    Map<String, dynamic> payload,
  ) async {
    final deviceId = payload['deviceId']?.toString().trim() ?? '';
    final pullId = payload['pullId']?.toString().trim() ?? '';
    final index = int.tryParse(payload['chunkIndex']?.toString() ?? '') ?? -1;
    final job = _pullJobs[pullId];
    if (job == null) {
      throw StateError('Direct pull job is no longer available.');
    }
    if (index < 0 || index >= job.chunks.length) {
      throw StateError('Invalid Direct pull chunk index: $index.');
    }
    if (authenticatedDeviceId != null) {
      job.servedIndexes.add(index);
      if (job.servedIndexes.length == job.chunks.length) {
        await _recordIssuedPull(deviceId, job);
        _pullJobs.remove(pullId);
      }
    } else if (index == job.chunks.length - 1) {
      _pullJobs.remove(pullId);
    }
    _checkAuthenticatedScope(deviceId);
    return {
      'pullChunked': true,
      'pullId': pullId,
      'chunkIndex': index,
      'totalChunks': job.chunks.length,
      'changes': job.chunks[index],
    };
  }

  List<List<dynamic>> _splitPullChunks(List<dynamic> changes) {
    final chunks = <List<dynamic>>[];
    var chunk = <dynamic>[];
    var encodedBytes = utf8.encode('{"changes":[').length;
    for (final change in changes) {
      final changeBytes = utf8.encode(jsonEncode(change)).length;
      final separatorBytes = chunk.isEmpty ? 0 : 1;
      if (chunk.isNotEmpty &&
          encodedBytes + separatorBytes + changeBytes + 2 >
              _maxPullChunkBytes) {
        chunks.add(chunk);
        chunk = <dynamic>[];
        encodedBytes = utf8.encode('{"changes":[').length;
      }
      chunk.add(change);
      encodedBytes += (chunk.length == 1 ? 0 : 1) + changeBytes;
    }
    if (chunk.isNotEmpty || chunks.isEmpty) chunks.add(chunk);
    return chunks;
  }

  Future<Map<String, dynamic>> _handleAck(Map<String, dynamic> payload) async {
    final deviceId = payload['deviceId']?.toString().trim() ?? '';
    final appliedSequence = int.tryParse(
          payload['appliedSequence']?.toString() ??
              payload['applied_sequence']?.toString() ??
              '0',
        ) ??
        0;
    final ackSequence = int.tryParse(
          payload['ackSequence']?.toString() ??
              payload['ack_sequence']?.toString() ??
              '',
        ) ??
        appliedSequence;
    final appliedCursor = DateTime.tryParse(
      payload['appliedCursor']?.toString() ?? '',
    );
    final ackCursor = DateTime.tryParse(
      payload['ackCursor']?.toString() ?? '',
    );
    final snapshotJobId = payload['snapshotJobId']?.toString().trim() ?? '';
    if (snapshotJobId.isNotEmpty) {
      if (!_isAuthenticatedSnapshotPeer(deviceId)) {
        throw StateError('Direct snapshot ACK is outside the authenticated peer scope.');
      }
      final raw = LocalDatabaseService.getString(_issuedSnapshotKey(deviceId));
      if (raw == null || raw.isEmpty) {
        // A pending ACK may predate the Host upgrade. Do not advance
        // the peer cursor without a receipt. Request a fresh generation.
        return {'ok': false, 'snapshotReissueRequired': true};
      }
      final issued = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final issuedCursor = DateTime.tryParse(issued['cursor']?.toString() ?? '');
      if (issued['jobId'] != snapshotJobId ||
          payload['ackSequence'] is! int || payload['appliedSequence'] is! int ||
          issued['sequence'] != appliedSequence ||
          issued['sequence'] != ackSequence || issuedCursor == null ||
          appliedCursor == null || ackCursor == null ||
          !appliedCursor.isAtSameMomentAs(issuedCursor) ||
          !ackCursor.isAtSameMomentAs(issuedCursor)) {
        throw StateError('Direct snapshot ACK does not match the issued manifest.');
      }
    } else if (authenticatedDeviceId != null) {
      // A same-peer claim is still not evidence of an issued Host batch.
      // Legacy authenticated clients need not echo a pullId: verify the
      // exact cursor and sequence from the last completely issued pull.
      final raw = LocalDatabaseService.getString(_issuedPullKey(deviceId));
      final issued = raw == null || raw.isEmpty
          ? null : Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final cursor = DateTime.tryParse(issued?['cursor']?.toString() ?? '');
      final suppliedApplied = int.tryParse(
          (payload['appliedSequence'] ?? payload['applied_sequence'])?.toString() ?? '');
      final suppliedAck = int.tryParse(
          (payload['ackSequence'] ?? payload['ack_sequence'] ?? suppliedApplied)?.toString() ?? '');
      if (issued == null || cursor == null || suppliedApplied == null ||
          suppliedAck == null || suppliedApplied != issued['sequence'] ||
          suppliedAck != issued['sequence'] || appliedCursor == null ||
          !appliedCursor.isAtSameMomentAs(cursor) ||
          (payload['ackCursor'] != null && ackCursor == null) ||
          !(ackCursor ?? appliedCursor).isAtSameMomentAs(cursor)) {
        throw StateError('Direct ACK does not match a completely issued pull.');
      }
    }
    _checkAuthenticatedScope(deviceId);
    SyncDiagnosticsLog.add(
        '[SYNC_TRACE] host ack received device=$deviceId appliedSequence=$appliedSequence ackSequence=$ackSequence');
    if (deviceId.isNotEmpty) {
      final stateWatch = Stopwatch()..start();
      await SyncDeviceStateStore.recordPeerSyncResult(
        deviceId: deviceId,
        transport: 'direct',
        appliedSequence: appliedSequence,
        ackSequence: ackSequence,
        appliedCursor: appliedCursor,
        ackCursor: ackCursor,
      );
      _checkAuthenticatedScope(deviceId);
      await store.sync.settleHostQueueThroughPeerAck();
      _checkAuthenticatedScope(deviceId);
      await store.sync.compactSyncedHistoryForMaintenance();
      _checkAuthenticatedScope(deviceId);
      stateWatch.stop();
      SyncDiagnosticsLog.add(
          '[SYNC_TRACE] host ack persisted device=$deviceId sequence=$ackSequence persistMs=${stateWatch.elapsedMilliseconds}');
    }
    final warehouseAck = _canSyncSaleWarehouse(payload)
        ? await BranchSaleWarehouse.recordAck(
            store.runtime.identity, deviceId, payload['saleWarehouseEventId'])
        : null;
    _checkAuthenticatedScope(deviceId);
    return {
      'appliedSequence': appliedSequence,
      'ackSequence': ackSequence,
      if (snapshotJobId.isNotEmpty) 'snapshotJobId': snapshotJobId,
      if (warehouseAck != null) 'saleWarehouseEventId': warehouseAck,
    };
  }
}

class DirectClientSyncService {
  static const int _maxChangePayloadBytes = 16 * 1024;

  DirectClientSyncService(this.store, this.session)
      : _core = UnifiedSyncCoreService(store.sync);

  final SyncSession store;
  final DirectPeerRequestSession session;
  final UnifiedSyncCoreService _core;

  Future<UnifiedSyncResult> pushPending() async {
    final pending = _core.pendingChangesForTarget(UnifiedSyncQueueTarget.host);
    final batches = _splitIntoBatches(pending);
    final ids = _core.changeIds(pending);
    SyncDiagnosticsLog.add(
        '[SYNC_TRACE] client push prepare count=${pending.length} ids=${ids.take(20).join(',')}');
    if (pending.isEmpty) {
      return const UnifiedSyncResult(
        ok: true,
        message: 'No Direct changes to push.',
      );
    }
    var pushed = 0;
    var rejectedCount = 0;
    try {
      for (var index = 0; index < batches.length; index++) {
        final batch = batches[index];
        final batchIds = _core.changeIds(batch);
        try {
          await _core.markPushInProgress(batchIds);
          SyncDiagnosticsLog.add(
              '[SYNC_TRACE] client push batch=${index + 1}/${batches.length} count=${batch.length}');
          final response = await session.sendRequest('direct_client_push', {
            'deviceId': store.sync.deviceId,
            'deviceName': store.runtime.identity.deviceName,
            'sequence': SyncDeviceStateStore.lastAppliedSequenceForTransport(
              store.runtime.identity,
              'direct',
            ),
            'changes': batch.map((item) => item.toJson()).toList(),
          });
          if (response['ok'] != true) {
            throw StateError(
                response['error']?.toString() ?? 'Direct push failed.');
          }
          final ackIds = (response['ackIds'] as List<dynamic>? ?? const [])
              .map((item) => item.toString())
              .toList();
          final rejected = <String, String>{};
          for (final item
              in response['rejected'] as List<dynamic>? ?? const []) {
            if (item is Map && item['id'] != null) {
              rejected[item['id'].toString()] =
                  item['reason']?.toString() ?? 'Rejected by Host.';
            }
          }
          if (rejected.isNotEmpty) {
            await _core.markPushRejected(rejected);
          }
          await _core.markPushAcknowledged(ackIds, fallbackIds: batchIds);
          pushed += ackIds.length;
          rejectedCount += rejected.length;
        } catch (error) {
          await _core.markPushFailed(batchIds, error.toString());
          rethrow;
        }
      }
      return UnifiedSyncResultFactory.success(
        label: 'Direct',
        pushed: pushed,
        pulled: 0,
        cursor: _cursor(),
        message:
            'Direct push completed in ${batches.length} batch(es); rejected=$rejectedCount.',
      );
    } catch (error) {
      SyncDiagnosticsLog.add('[SYNC_TRACE] client push failed error=$error');
      return UnifiedSyncResult(
        ok: false,
        message: 'Direct push failed: $error',
        error: const UnifiedSyncError(
          code: UnifiedSyncErrorCode.networkUnavailable,
        ),
        cursor: _cursor(),
      );
    }
  }

  Future<UnifiedSyncResult> pullChanges() async {
    final state = SyncDeviceStateStore.load(store.runtime.identity);
    SyncDiagnosticsLog.add(
        '[SYNC_TRACE] client pull prepare sinceSequence=${state.lastAppliedSequence} cursor=${state.lastAppliedHostCursor?.toIso8601String() ?? '-'}');
    var currentSequence = state.lastAppliedSequence;
    var currentCursor = state.lastAppliedHostCursor;
    var totalPulled = 0;
    var batches = 0;
    while (true) {
      final response = await session.sendRequest('direct_client_pull', {
        'deviceId': store.sync.deviceId,
        'storeEpoch': store.runtime.identity.storeEpoch,
        'since': currentCursor?.toIso8601String(),
        'sinceSequence': currentSequence,
      });
      if (response['ok'] != true) {
        return UnifiedSyncResult(
          ok: false,
          message: response['error']?.toString() ?? 'Direct pull failed.',
          error: const UnifiedSyncError(
            code: UnifiedSyncErrorCode.networkUnavailable,
          ),
          cursor: _cursor(),
        );
      }
      if (response['needsSnapshot'] == true) {
        SyncDiagnosticsLog.add(
            '[SYNC_TRACE] client pull requiresSnapshot=true');
        return rebuildFromHostSnapshot();
      }
      final pullResponse = await _collectPullChunks(response);
      batches++;
      final previousSequence = currentSequence;
      final changes = _core.normalizePulledChanges(
        pullResponse['changes'] as List<dynamic>? ?? const [],
      );
      SyncDiagnosticsLog.add(
          '[SYNC_TRACE] client pull batch=$batches received count=${changes.length}');
      final applyWatch = Stopwatch()..start();
      await _core.applyAuthoritativeChanges(changes);
      final selection = pullResponse['branchSaleWarehouse'];
      final saleWarehouseEventId = selection is Map
          ? await BranchSaleWarehouse.applySelection(
              store.runtime.identity, Map<String, dynamic>.from(selection))
          : null;
      applyWatch.stop();
      final generatedAt = DateTime.tryParse(
            pullResponse['generatedAt']?.toString() ?? '',
          ) ??
          DateTime.now().toUtc();
      final generatedSequence = int.tryParse(
            pullResponse['generatedSequence']?.toString() ?? '',
          ) ??
          currentSequence;
      if (generatedSequence < previousSequence) {
        throw StateError('Direct pull sequence moved backwards.');
      }
      currentCursor = generatedAt;
      currentSequence = generatedSequence;
      totalPulled += changes.length;
      final stateWatch = Stopwatch()..start();
      await _core.recordTransportSyncState(
        store,
        transport: 'direct',
        cursor: generatedAt,
        sequence: generatedSequence,
      );
      stateWatch.stop();
      SyncDiagnosticsLog.add(
          '[SYNC_TRACE] client pull applied batch=$batches count=${changes.length} applyMs=${applyWatch.elapsedMilliseconds} stateMs=${stateWatch.elapsedMilliseconds} sequence=$generatedSequence');
      final ackWatch = Stopwatch()..start();
      final ack = await session.sendRequest('direct_client_ack', {
        'deviceId': store.sync.deviceId,
        'storeEpoch': store.runtime.identity.storeEpoch,
        'appliedCursor': generatedAt.toIso8601String(),
        'ackCursor': generatedAt.toIso8601String(),
        'appliedSequence': generatedSequence,
        'ackSequence': generatedSequence,
        if (saleWarehouseEventId != null)
          'saleWarehouseEventId': saleWarehouseEventId,
      });
      if (ack['ok'] != true ||
          (ack['ackSequence'] != null &&
              int.tryParse(ack['ackSequence'].toString()) != generatedSequence)) {
        throw StateError(ack['error']?.toString() ?? 'Host did not confirm Direct pull ACK.');
      }
      ackWatch.stop();
      SyncDiagnosticsLog.add(
          '[SYNC_TRACE] client ack sent sequence=$generatedSequence batch=$batches requestMs=${ackWatch.elapsedMilliseconds}');
      if (pullResponse['hasMoreChanges'] != true) break;
      if (changes.isEmpty || generatedSequence <= previousSequence) {
        throw StateError(
            'Direct pull did not advance while more changes exist.');
      }
    }
    return UnifiedSyncResultFactory.success(
      label: 'Direct',
      pushed: 0,
      pulled: totalPulled,
      cursor: UnifiedCursorEnvelope(
        value: currentCursor.toIso8601String(),
        generatedAt: currentCursor,
        source: 'device',
      ),
      message: 'Direct pull completed in $batches batch(es).',
    );
  }

  Future<Map<String, dynamic>> _collectPullChunks(
    Map<String, dynamic> response,
  ) async {
    if (response['pullChunked'] != true) return response;
    final pullId = response['pullId']?.toString().trim() ?? '';
    final totalChunks =
        int.tryParse(response['totalChunks']?.toString() ?? '') ?? 1;
    if (pullId.isEmpty || totalChunks < 1) {
      throw StateError('Invalid Direct pull chunk manifest.');
    }
    final changes = <dynamic>[
      ...(response['changes'] as List<dynamic>? ?? const <dynamic>[]),
    ];
    for (var index = 1; index < totalChunks; index++) {
      final chunk = await session.sendRequest('direct_client_pull_chunk', {
        'deviceId': store.sync.deviceId,
        'pullId': pullId,
        'chunkIndex': index,
      });
      if (chunk['ok'] != true || chunk['pullId']?.toString() != pullId) {
        throw StateError(
            chunk['error']?.toString() ?? 'Direct pull chunk failed.');
      }
      final returnedIndex =
          int.tryParse(chunk['chunkIndex']?.toString() ?? '') ?? -1;
      if (returnedIndex != index) {
        throw StateError('Direct pull chunks arrived out of order.');
      }
      changes.addAll(chunk['changes'] as List<dynamic>? ?? const <dynamic>[]);
    }
    return <String, dynamic>{...response, 'changes': changes};
  }

  List<List<SyncChange>> _splitIntoBatches(List<SyncChange> changes) {
    final batches = <List<SyncChange>>[];
    var batch = <SyncChange>[];
    var encodedBytes = utf8.encode('{"changes":[').length;
    for (final change in changes) {
      final changeBytes = utf8.encode(jsonEncode(change.toJson())).length;
      final separatorBytes = batch.isEmpty ? 0 : 1;
      if (batch.isNotEmpty &&
          encodedBytes + separatorBytes + changeBytes + 2 >
              _maxChangePayloadBytes) {
        batches.add(batch);
        batch = <SyncChange>[];
        encodedBytes = utf8.encode('{"changes":[').length;
      }
      batch.add(change);
      encodedBytes += (batch.length == 1 ? 0 : 1) + changeBytes;
      if (encodedBytes + 2 > _maxChangePayloadBytes && batch.length == 1) {
        throw StateError(
            'A single Direct change exceeds the maximum message size.');
      }
    }
    if (batch.isNotEmpty) batches.add(batch);
    return batches;
  }

  Future<UnifiedSyncResult> rebuildFromHostSnapshot({
    void Function(double value, String label)? onProgress,
  }) async {
    try {
      SyncDiagnosticsLog.add('[SYNC_TRACE] client snapshot start');
      final pendingAck = _loadPendingSnapshotAck();
      if (pendingAck != null) {
        await _core.recordTransportSyncState(
          store,
          transport: 'direct',
          cursor: DateTime.parse(pendingAck['cursor'] as String),
          sequence: (pendingAck['sequence'] as num).toInt(),
        );
        final acked = await _acknowledgeSnapshot(pendingAck);
        if (!acked) throw StateError('Host did not confirm Direct snapshot ACK.');
        await _completeDirectSetup();
        await _clearPendingSnapshotAck(pendingAck);
        return _snapshotSuccess(
          DateTime.parse(pendingAck['cursor'] as String),
          (pendingAck['sequence'] as num).toInt(),
        );
      }
      final manifest = await session.sendRequest(
        'direct_client_snapshot_manifest',
        {'deviceId': store.sync.deviceId},
      );
      final total =
          int.tryParse(manifest['totalChunks']?.toString() ?? '') ?? 0;
      if (total <= 0) {
        throw StateError('Host returned an empty Direct snapshot.');
      }
      final jobId = manifest['jobId']?.toString().trim() ?? '';
      if (jobId.isEmpty) throw StateError('Host returned no Direct snapshot job ID.');
      final chunks = <Map<String, dynamic>>[];
      for (var index = 0; index < total; index++) {
        final response = await session.sendRequest(
          'direct_client_snapshot_chunk',
          {
            'deviceId': store.sync.deviceId,
            'index': index,
            'jobId': manifest['jobId'],
          },
        );
        final chunk = response['chunk'];
        if (chunk is! Map) throw StateError('Invalid Direct snapshot chunk.');
        chunks.add(Map<String, dynamic>.from(chunk));
        SyncDiagnosticsLog.add(
            '[SYNC_TRACE] client snapshot chunk index=$index total=$total');
        onProgress?.call((index + 1) / total, 'Receiving Direct snapshot');
      }
      if (chunks.first['jobId']?.toString().trim() != jobId) {
        throw StateError('Direct snapshot chunks do not match the Host job.');
      }
      final envelope = store.sync.snapshotPayloadFromChunks(chunks);
      final snapshotJson = jsonEncode(envelope);
      final snapshotCursor =
          store.sync.snapshotGeneratedAtFromJson(snapshotJson);
      final snapshotSequence =
          store.sync.snapshotGeneratedSequenceFromJson(snapshotJson);
      final marker = <String, dynamic>{
        ..._snapshotAckScope(),
        'jobId': jobId,
        if (manifest['snapshotAckContract'] == 1) 'snapshotAckContract': 1,
        'cursor': snapshotCursor.toIso8601String(),
        'sequence': snapshotSequence,
      };
      final applied = LocalDatabaseService.isSqliteAuthoritative
          ? await UnifiedSnapshotLifecycle.applyEnvelope(
              store: store,
              envelope: envelope,
              transactionScalars:
                  SyncDeviceStateStore.snapshotApplyTransactionValues(
                store.runtime.identity,
                transport: 'direct',
                cursor: snapshotCursor,
                sequence: snapshotSequence,
                additionalValues: <String, String>{
                  _snapshotAckKey: jsonEncode(marker),
                },
              ),
            )
          : await UnifiedSnapshotLifecycle.applyEnvelope(
              store: store,
              envelope: envelope,
            );
      if (applied.cursor != snapshotCursor ||
          applied.sequence != snapshotSequence) {
        throw StateError('Direct snapshot cursor changed during import.');
      }
      if (!LocalDatabaseService.isSqliteAuthoritative) {
        await _core.recordTransportSyncState(
          store,
          transport: 'direct',
          cursor: applied.cursor,
          sequence: applied.sequence,
        );
        await LocalDatabaseService.setString(
          _snapshotAckKey,
          jsonEncode(marker),
        );
      }
      if (!await _acknowledgeSnapshot(marker)) {
        throw StateError('Host did not confirm Direct snapshot ACK.');
      }
      await _completeDirectSetup();
      await _clearPendingSnapshotAck(marker);
      SyncDiagnosticsLog.add(
          '[SYNC_TRACE] client snapshot complete sequence=${applied.sequence}');
      return _snapshotSuccess(applied.cursor, applied.sequence);
    } catch (error) {
      SyncDiagnosticsLog.add(
          '[SYNC_TRACE] client snapshot failed error=$error');
      return UnifiedSyncResult(
        ok: false,
        message: 'Direct snapshot failed: $error',
        error: const UnifiedSyncError(
          code: UnifiedSyncErrorCode.snapshotUnavailable,
        ),
        cursor: _cursor(),
      );
    }
  }

  static const String _snapshotAckKey = 'direct_snapshot_pending_ack_v1';

  Map<String, dynamic> _snapshotAckScope() {
    final identity = store.runtime.identity;
    return <String, dynamic>{
      'deviceId': identity.deviceId,
      'storeId': identity.storeId,
      'branchId': identity.branchId,
      'storeEpoch': identity.storeEpoch,
      'hostDeviceId': identity.hostDeviceId,
    };
  }

  Map<String, dynamic>? _loadPendingSnapshotAck() {
    final raw = LocalDatabaseService.getString(_snapshotAckKey);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final marker = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final scope = _snapshotAckScope();
      if (scope.entries.any((entry) => marker[entry.key] != entry.value)) {
        return null;
      }
      if ((marker['jobId']?.toString().trim() ?? '').isEmpty ||
          DateTime.tryParse(marker['cursor']?.toString() ?? '') == null ||
          marker['sequence'] is! num) return null;
      return marker;
    } catch (_) {
      return null;
    }
  }

  Future<void> _clearPendingSnapshotAck(Map<String, dynamic> marker) async {
    final current = _loadPendingSnapshotAck();
    if (current != null && current['jobId'] == marker['jobId']) {
      await LocalDatabaseService.setString(_snapshotAckKey, '');
    }
  }

  Future<bool> _acknowledgeSnapshot(Map<String, dynamic> marker) async {
    final cursor = DateTime.parse(marker['cursor'] as String);
    final sequence = (marker['sequence'] as num).toInt();
    final response = await session.sendRequest('direct_client_ack', {
      'deviceId': store.sync.deviceId,
      'snapshotJobId': marker['jobId'],
      'appliedCursor': cursor.toIso8601String(),
      'ackCursor': cursor.toIso8601String(),
      'appliedSequence': sequence,
      'ackSequence': sequence,
    });
    if (response['ok'] == false && response['snapshotReissueRequired'] == true) {
      // Only the matching pending marker is retired. The next explicit
      // recovery downloads a fresh manifest. Never claim success here.
      await _clearPendingSnapshotAck(marker);
      return false;
    }
    if (marker['snapshotAckContract'] == 1) {
      return response['ok'] == true &&
          response['snapshotJobId'] == marker['jobId'] &&
          int.tryParse(response['ackSequence']?.toString() ?? '') == sequence;
    }
    // Preserve interoperability with older peers that did not advertise the
    // exact snapshot ACK contract. Such a receipt is not exact-job evidence.
    return response['ok'] == true &&
        (response['ackSequence'] == null ||
            int.tryParse(response['ackSequence'].toString()) == sequence);
  }

  Future<void> _completeDirectSetup() async {
    final directSettings = DirectSyncSettings.load();
    if (directSettings.hasBootstrapConfiguration && !directSettings.setupComplete) {
      await directSettings.copyWith(setupComplete: true).save();
    }
  }

  UnifiedSyncResult _snapshotSuccess(DateTime cursor, int sequence) =>
      UnifiedSyncResultFactory.success(
        label: 'Direct',
        pushed: 0,
        pulled: 0,
        cursor: UnifiedCursorEnvelope(
          value: cursor.toIso8601String(),
          generatedAt: cursor,
          source: 'device',
        ),
        message: 'Direct initial snapshot completed (sequence $sequence).',
      );

  UnifiedCursorEnvelope _cursor() {
    final cursor = SyncDeviceStateStore.cursorForTransport(
      store.runtime.identity,
      'direct',
      null,
    );
    return UnifiedCursorEnvelope(
      value: cursor?.toIso8601String() ?? '',
      generatedAt: cursor,
      source: 'device',
    );
  }
}
