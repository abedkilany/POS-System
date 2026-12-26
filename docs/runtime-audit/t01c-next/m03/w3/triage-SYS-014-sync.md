# M03-W3 proposed triage — `SYS-014.sync`

- **Central source:** pinned `requirements.csv` / `gap-triage.csv` at `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`, lane M03-W3.
- **Prior/current:** `PARTIAL / UNRESOLVED` (`HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF`); execution `NOT_RUN`.
- **Proposed:** `PARTIAL / ENVIRONMENT`; no receiver-side synchronization is claimed.
- **Owner route/source:** source revision `02b8cef554d2caf26b485b6813e366963d97ee49`, `lib/features/settings/settings_page_sync_connect_dialog.dart:196-215` claims a Direct pairing code and sets Direct as the active transport. `lib/core/sync_unified/direct_sync_transport_adapter.dart:17-23,351-381` uses control-plane pairing and exposes the peer sync adapter; synchronization data then crosses the Direct peer channel.
- **Concrete prerequisite:** a safe isolated Host/Client Direct peer fixture with deterministic signaling/WebRTC, durable Host and Client SQLite stores, and a post-transfer independent read/ACK assertion. A control-plane HTTP stub alone cannot prove data reached the peer's application state.
- **Evidence status:** no exact worker witness is linked in the central row. No peer connection or test was run.
