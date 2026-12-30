import 'dart:convert';

import '../../models/app_identity.dart';
import 'local_database_service.dart';

abstract final class BranchSaleWarehouse {
  static Future<void> _selectionTail = Future<void>.value();

  static String valueKey(AppIdentity identity) =>
      'sale_warehouse_v1_${identity.storeId.trim()}_${identity.branchId.trim()}';

  static String _eventKey(AppIdentity identity) =>
      'sale_warehouse_event_v1_${_scopeKey(identity)}';

  static String _scopeKey(AppIdentity identity) => base64Url.encode(utf8.encode(
        jsonEncode([identity.storeId, identity.branchId, identity.storeEpoch]),
      ));

  static Map<String, dynamic>? _storedEvent(AppIdentity identity) {
    final raw = LocalDatabaseService.getString(_eventKey(identity));
    return raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
  }

  static Future<void> select(AppIdentity identity, String warehouseId) {
    final operation = _selectionTail.then((_) async {
      if (!identity.isHost) {
        await LocalDatabaseService.setString(valueKey(identity), warehouseId);
        return;
      }
      final previous = _storedEvent(identity);
      if (previous?['warehouseId'] == warehouseId &&
          previous?['hostDeviceId'] == identity.deviceId) {
        return;
      }
      final nextRevision = DateTime.now().microsecondsSinceEpoch;
      final previousRevision = previous?['revision'] as int? ?? 0;
      final revision =
          nextRevision > previousRevision ? nextRevision : previousRevision + 1;
      final event = _event(identity, warehouseId, revision);
      await LocalDatabaseService.setScalarStringsAtomically({
        valueKey(identity): warehouseId,
        _eventKey(identity): jsonEncode(event),
      });
    });
    _selectionTail = operation.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return operation;
  }

  static Map<String, dynamic>? exportSelection(AppIdentity identity) {
    if (!identity.isHost) return null;
    final selected = LocalDatabaseService.getString(valueKey(identity));
    if (selected == null) return null;
    final stored = _storedEvent(identity);
    if (stored?['hostDeviceId'] == identity.deviceId &&
        stored?['warehouseId'] == selected) {
      return stored;
    }
    // Existing branch settings predate the event key. Give that saved value
    // a stable baseline ID; the next explicit selection advances its revision.
    return _event(identity, selected, 0);
  }

  static Map<String, dynamic> _event(
    AppIdentity identity,
    String warehouseId,
    int revision,
  ) =>
      {
        'eventId': base64Url.encode(utf8.encode(jsonEncode([
          _scopeKey(identity), identity.deviceId, revision, warehouseId,
        ]))),
        'warehouseId': warehouseId,
        'storeId': identity.storeId,
        'branchId': identity.branchId,
        'storeEpoch': identity.storeEpoch,
        'hostDeviceId': identity.deviceId,
        'revision': revision,
      };

  static Future<String?> applySelection(
    AppIdentity identity,
    Map<String, dynamic> event,
  ) async {
    final id = event['eventId'];
    final warehouseId = event['warehouseId'];
    final revision = event['revision'];
    if (!identity.isClient ||
        identity.hostDeviceId.isEmpty ||
        event['hostDeviceId'] != identity.hostDeviceId ||
        event['storeId'] != identity.storeId ||
        event['branchId'] != identity.branchId ||
        event['storeEpoch'] != identity.storeEpoch ||
        id is! String ||
        id.isEmpty ||
        warehouseId is! String ||
        revision is! int ||
        revision < 0) {
      throw StateError('The sale warehouse event is outside this Direct scope.');
    }
    final previous = _storedEvent(identity);
    if (previous?['hostDeviceId'] == identity.hostDeviceId) {
      final previousRevision = previous!['revision'] as int;
      if (revision < previousRevision) return null;
      if (revision == previousRevision && previous['eventId'] != id) {
        // A legacy baseline may be updated while this Host uses an older
        // deployment. Require an explicit version advance once versioned.
        if (revision > 0) {
          throw StateError('Conflicting sale warehouse event revision.');
        }
      } else if (previous['eventId'] == id &&
          LocalDatabaseService.getString(valueKey(identity)) == warehouseId) {
        return id;
      }
    }
    await LocalDatabaseService.setScalarStringsAtomically({
      valueKey(identity): warehouseId,
      _eventKey(identity): jsonEncode(event),
    });
    return id;
  }

  static Future<String?> recordAck(
    AppIdentity identity,
    String deviceId,
    Object? eventId,
  ) async {
    if (eventId == null || exportSelection(identity)?['eventId'] != eventId) {
      return null;
    }
    final peer = base64Url.encode(utf8.encode(deviceId));
    final key = 'sale_warehouse_ack_v1_${_scopeKey(identity)}_$peer';
    final id = eventId as String;
    if (LocalDatabaseService.getString(key) != id) {
      await LocalDatabaseService.setString(key, id);
    }
    return id;
  }
}
