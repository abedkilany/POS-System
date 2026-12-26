# M03-W2 production round 26

The current architect ledger lists `AUX-002.physical_reads_writes` as M03-W2 / `MISSING`, with no accepted witness, worker claim, or existing candidate. This batch covers the physical output and local record produced by one Windows update download.

Candidate declaration: `test/runtime_audit_t01c_m03_w2_update_download_physical_readback_test.dart` — `M03 update download writes installer bytes and an independently readable record`. A loopback server supplies controlled bytes; the test reads the installer file directly and queries SQLite `local_key_values` directly for `ventio_update_download_record_v1`. It compares the file bytes, version/build, stored installer path, digest, and parsed timestamp against the selected release. The test is Windows-gated.

This is an independent persistence readback and does not cover installer launch or OS-level installation. Execution remains `NOT_RUN`.

Required model setting: `gpt-6-luna` / `high`. Actual worker runtime model and reasoning effort: unverified; runtime introspection is unavailable in this session.

No application code changed. No test, analyzer, build, app, or action was run.
