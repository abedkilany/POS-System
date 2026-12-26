# M03-W3 proposed triage — `AUX-058.failure_atomicity`

- **Central source:** pinned `requirements.csv` / `gap-triage.csv` at `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`, lane M03-W3.
- **Prior/current:** `PARTIAL / UNRESOLVED` (`AXIS_NOT_INDEPENDENTLY_CERTIFIED`); execution `NOT_RUN`.
- **Proposed:** `PARTIAL / TEST_ONLY`; candidate witness is authored but unexecuted and pending independent review.
- **Indexed source:** app close handler in `02b8cef554d2caf26b485b6813e366963d97ee49`, `lib/app_split_01.dart:243-300` invokes `_gracefulShutdownAndCloseWindow` and `_drainAndCloseStorage`; `lib/core/storage/sqlite/sqlite_migration_manager.dart:184-245` checkpoints WAL, captures checkpoint failure, clears manager state, and closes in `finally`.
- **Candidate witness:** `test/runtime_audit_t01c_m03_w3_shutdown_failure_atomicity_test.dart`, selector `M03 busy shutdown checkpoint closes cleanly and preserves committed row`, full-file hash in Round 24. It holds a read snapshot on a second file-backed SQLite connection to make the one-attempt WAL truncate checkpoint busy, then asserts shutdown resets manager state and exposes a StateError while an independently reopened database still returns the committed fixture row.
- **Scope limitation:** test source has not been run, so checkpoint behavior and outcome remain candidate assertions. It exercises the storage checkpoint failure boundary, not native Windows close authorization/`allowClose`; keep PARTIAL/open.
