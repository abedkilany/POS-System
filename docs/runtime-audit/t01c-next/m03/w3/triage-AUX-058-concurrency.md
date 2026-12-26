# M03-W3 proposal — `AUX-058.concurrency`

- **Pinned central current:** `PARTIAL / TEST_ONLY`, reason `SQLITE_OVERLAPPING_SHUTDOWN_PRESERVES_COMMITTED_ROW_NO_APP_GUARD`; source snapshot `21992f8889976dc2c9a5988d39f2944eca8e1af2`; execution `NOT_RUN`.
- **Proposed:** retain `PARTIAL / TEST_ONLY`. Existing candidate `test/runtime_audit_t01c_m03_w3_shutdown_concurrency_test.dart`, selector `M03 overlapping graceful database shutdowns preserve committed data`, file SHA-256 `745f2fc6b95991a353f58edfe687036a861363b52284af7f27409ae41b424985`, overlaps two migration-manager shutdown calls and checks reset state plus a committed file-backed row after reopen.
- **Indexed route:** `lib/app_split_01.dart:241-299` owns close-request preparation/exit guard; the candidate reaches only `SqliteMigrationManager.shutdown`.
- **Limit:** the manager witness does not exercise concurrent native close requests or the active app exit guard. No test seam for the platform close callback was found in the scoped code. Keep open for app/platform lifecycle evidence.
- **Candidate is uncompiled and unexecuted.** No test, analyzer, build, app, or Actions was run.
