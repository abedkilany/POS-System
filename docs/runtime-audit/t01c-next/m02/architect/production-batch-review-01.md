# M02 production and review batch 01

Architect checkpoint: `30bd0f0a458b85f81bc51f0440453a463ea643f2`.
All evidence remains `NOT_RUN`.

## Static acceptance

- `INV-025.permissions` is accepted for the warehouse inventory print permission boundary. The Settings permission actor reaches the real warehouse report UI action and the captured platform layout callback returns PDF bytes; the inventory-only reader cannot dispatch the action. Direct SQLite warehouse quantity reads remain unchanged. This decision does not certify general PDF content correctness.

## Open evidence updates

- `SET-012.failure_atomicity` moved from `MISSING` to `PARTIAL` after review found its existing behavioral witness in `test/runtime_audit_t01c_m02_w2_print_settings_retry_test.dart`. It compares the attempted live print profile, durable profile/mirror preimages, and the resulting sync event and queue state after an injected write failure. A failure split is observed; atomic rollback is not established.
- `PRD-016.failure_atomicity` stays `PARTIAL`. A new existing-override failure test adds durable row identity, active state and cardinality to the prior failed-create/cache-split coverage.
- `SEC-010.failure_atomicity` stays `PARTIAL`. A successful retry converges cache and SQLite after an injected first-write split; the first attempt remains non-atomic.
- `INV-014.failure_atomicity` stays `PARTIAL`. An injected reset write failure compares the cleared AppStore line with the still-counted SQLite line; dirty recovery and rollback remain unproven.
- `SET-005.invalid_boundary` stays `PARTIAL`. The SettingsPage add-currency path clamps decimal inputs 7 and 8 to 6 in memory and SQLite. Other boundary cases remain open.

## Worker production

Three workers were spawned with requested `gpt-6-luna` / `high`; these model and reasoning values are verified from the spawn configuration. No separate runtime receipt is available. Their witnesses were published to the existing worker refs with protected parent checks: W1 `2830430d3335e3f58d58fb86aab5b454bf04089b`, W2 `ad1f3ebc47f116b9601b510673e5d88bbcb03b3b`, and W3 `5e5c408754a8cfc529d83558a8b7c8349ecc8425`. The architect runtime model/effort is not independently verifiable.

No application code changed. No test, Analyzer, Build, app or GitHub Action was run. No M01 or M03 requirement was changed.
