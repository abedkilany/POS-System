# M03-W3 proposed triage — `SYS-014.retry_idempotency`

- **Central source:** pinned `requirements.csv` / `gap-triage.csv` at `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`, lane M03-W3.
- **Prior/current:** `PARTIAL / UNRESOLVED` (`HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF`); execution `NOT_RUN`.
- **Proposed:** `PARTIAL / ENVIRONMENT`; no retry semantics are inferred.
- **Owner route/source:** source revision `02b8cef554d2caf26b485b6813e366963d97ee49`, UI flow invokes `claimPairingCode` at `lib/features/settings/settings_page_sync_connect_dialog.dart:196-215`; service sends `code`, `deviceId`, `deviceName`, and identity metadata to `/api/sync/pairing/claim` at `lib/core/services/direct_peer_pairing_service.dart:141-176`. The Host response and one-time claim state belong to the pairing control-plane receiver.
- **Concrete prerequisite:** isolated test must exercise the pairing receiver's persistent claim state (or another approved deterministic receiver fixture) and then replay the same pairing intent, distinguishing duplicate delivery from one durable client binding. A client-only mock response proves dispatch only, not receiver deduplication/cardinality.
- **Evidence status:** no exact worker witness is linked in the central row. No real receiver was contacted and no test was run.
