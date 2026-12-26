# M03-W2 production round 41 — device revoke concurrency evidence

- Requested worker model/reasoning: `gpt-6-luna / high`; runtime introspection unverified.
- Pinned central ledger: `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Exact key: `SYS-025.concurrency`, current `PARTIAL / UNRESOLVED` (`W20-RETRY-AND-ACK`). Retain status/category; execution remains `NOT_RUN`.

## Direct current-scope witness

- Indexed source revision/path/lines: `02b8cef554d2caf26b485b6813e366963d97ee49:lib/features/settings/settings_page_sync_monitoring.dart:234-273`. `_deleteDevice` requires `sync.manage`, confirms, writes wipe-pending state, then calls Direct revoke; it has no visible in-flight guard around the request.
- Test revision/path/selector: `c9d8dd72903dd9240c6d7126914de29b0d2c37d7:test/runtime_audit_t01c_m03_w2_device_revoke_concurrency_test.dart:18-145`, `SYS-025 overlapping device revoke taps send two requests`.
- Full-file SHA-256: `6ef233002fa1567a1af3c4d318988763b59465c5216e57195f6d23f870f359c2`.
- Fixture: file-backed W2 widget fixture; configured Host registry and paired-device state; local loopback HTTP receiver that deliberately holds the first `/api/sync/device-revoke` request while a second confirmed action is initiated, then returns 503 to both.
- Independently derived assertions: the fixture observes two POST bodies for the same device ID, both status codes are 503, and wipe-pending state still contains that ID (`test` lines 138-144). This is direct evidence that overlapping actions issue duplicate revoke requests while preserving a staged local wipe state. It does not observe a successful receiver mutation, completed client wipe, or a defined server idempotency contract.

## Disposition

| Requirement | Old status/category | Proposed status/category | Rationale |
| --- | --- | --- | --- |
| `SYS-025.concurrency` | `PARTIAL / UNRESOLVED` | `PARTIAL / UNRESOLVED` | The direct test covers duplicate overlapping revoke requests and failed-response state, but desired duplicate-request behavior and successful receiver effects remain unspecified/unobserved. No closure or implementation-defect claim is proposed. |

No test, analyzer, build, application, or Actions workflow was run. No production file or central ledger row changed.
