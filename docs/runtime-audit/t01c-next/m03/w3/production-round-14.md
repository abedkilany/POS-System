# M03-W3 T01c Production Round 14

- Extended the Round 13 `AUX-031.restart` witness to cover `AUX-031.physical_reads_writes` on the same check-after-store-reopen route.
- Candidate selector remains `test/runtime_audit_t01c_m03_w3_update_check_restart_test.dart` — `M03 update check after store reopen restores the matching installer record`.
- After `checkForUpdate`, the test now independently queries `local_key_values` for `ventio_update_download_record_v1`, decodes the raw persisted JSON, and checks version, build, installer path, digest, and timestamp. It also reads the actual installer file bytes after the SQLite reopen.
- Requested/assigned worker configuration: `gpt-6-luna` / `high`. Runtime configuration is not introspectable and remains unverified.
- No application code changed. Static review only; tests, analyzer, build, app, and Actions were not run. Execution remains `NOT_RUN`.
