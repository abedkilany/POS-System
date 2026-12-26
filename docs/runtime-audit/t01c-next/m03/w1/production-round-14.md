# M03-W1 production round 14

- Candidate key: `AUX-027.retry_idempotency` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Behavioral declaration: `test/runtime_audit_t01c_m03_w1_google_drive_auto_retry_test.dart`.
- Selector: fail the first upload in the Google Drive worker's `reason: 'auto'` path with HTTP 503, retry the same operation against a stateful mock Drive API, then assert the failed attempt wrote no success marker, retry created only one successful `.vtb` artifact for each Daily/Weekly/Monthly cadence, and existing folder identity was reused.
- Scope/limitation: this replays the auto artifact worker after a pre-commit upload rejection; it does not exercise `runDueBackup()`'s wall-clock schedule gate or replay after a remote upload has been acknowledged but the local success checkpoint failed. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
