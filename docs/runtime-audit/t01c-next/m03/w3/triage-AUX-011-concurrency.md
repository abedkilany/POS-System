# M03-W3 proposed triage — `AUX-011.concurrency`

- **Central source:** pinned `requirements.csv` / `gap-triage.csv` at `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`, lane M03-W3.
- **Prior/current:** `MISSING / UNRESOLVED` (`NO_WORKER_CLAIM`); execution `NOT_RUN`.
- **Proposed:** `PARTIAL / TEST_ONLY`; candidate witness is authored but remains unexecuted and requires independent review.
- **Indexed source:** `02b8cef554d2caf26b485b6813e366963d97ee49`, `lib/app_split_01.dart:125-143` starts the automatic sync controller after login. The client route is `lib/core/sync_unified/unified_auto_sync_controller.dart:189-227`; `_runClientSync` has an in-flight guard at `:373-402`.
- **Candidate witness:** current lane branch contains `test/runtime_audit_t01c_m03_w3_auto_sync_concurrency_test.dart`, selector `M03 repeated automatic LAN start does not overlap a pending client push`, full-file SHA-256 recorded in Round 23. It uses a file-backed Client fixture and loopback Host, gates the first `/changes/push`, calls `start()` again while the first request is held, and independently reads `settings` / `SyncSqliteStore.syncQueueKey` after ACK to assert one synced row per expected change ID.
- **Scope limitation:** the candidate exercises the controller's real local Host route and overlapping run guard, not the full `VentioApp` 500 ms post-login startup wrapper or separate Direct controller. Keep PARTIAL/open until independent static review; execution remains `NOT_RUN`.
