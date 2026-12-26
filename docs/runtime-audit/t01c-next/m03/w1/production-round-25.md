# M03-W1 production round 25

- Candidate key: `AUX-069.retry_idempotency` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Technical blocker: `claimPairingCode` submits a single-use pairing code and stable device ID but no idempotency key (`lib/core/services/direct_control_plane_service_methods_02.dart:19`). Non-success responses are explicitly reported as an expired or already-used code (`:43-49`). After a successful claim followed by snapshot failure, retrying the same code is therefore not a supported replay model; obtaining a fresh code changes the intent. A test that makes the mock server accept the consumed code again would invent an unsupported contract.
- Disposition: no behavioral declaration and no status change claimed; keep this key open pending a server-supported replay/idempotency contract or approved client key.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
