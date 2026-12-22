# M03 checkpoint

State: IN_PROGRESS
Manager branch: `audit/t01c/m03/integration`
Preparation HEAD: `d0d097c474d1e33cbb9852edf1facc1bd6d52eb3`
Pinned baseline: `578b9281841d620c112d2af5b7b497e1e48a6f8c`
Execution: `NOT_RUN`
Application changes: `0`

## Static verification

- `tool/validate_t01_closure.py`: `T01_CLOSURE_STATIC_OK`; 383 functions, 4,596 applicability rows, 999 planned rows, 2,429 T01c gaps, 67 risks, no duplicate IDs, unsupported coverage, or dangling references.
- `tool/validate_runtime_audit_registry.py`: failed with `ValueError: missing reverse function case link`. This broader registry validator is not evidence of test execution and was not repaired in this manager scope.

## M03 launch checkpoint

The M03 integration branch and worker branches W17–W24 were created from the verified preparation HEAD. Separate worktrees are under `/workspace/t01c-m03-worktrees/`.

| Worker | Assigned gaps | State |
| --- | ---: | --- |
| W17 | 95 | Partial delivery accepted: 29 claims, 66 remaining |
| W18 | 94 | Partial delivery accepted: 25 claims, 69 remaining |
| W19 | 90 | Partial delivery accepted: 18 claims, 72 remaining |
| W20 | 120 | Partial delivery accepted: 42 claims, 78 remaining |
| W21 | 110 | Partial delivery accepted: 50 claims, 60 remaining |
| W22 | 85 | Partial delivery accepted: 2 claims, 83 remaining |
| W23 | 61 | Partial delivery accepted: 2 claims, 59 remaining |
| W24 | 108 | Partial delivery accepted: 43 claims, 65 remaining |

Available delegation concurrency is three worker agents alongside the manager. The delegation interface does not expose a per-worker model selector, so GPT-6 Luna High availability/selection is unverified. No tests, analyzer, build, app, or GitHub Actions have been run.

## Review and integration log

### Batch 1

- W18 partial handoff accepted after static review of the isolated file-backed SQLite tests and delivery mapping. Accepted claims: 6/94; 88 remain. Test commit: `385bc70a6925720e3153eb0d3a5ae829e2181d65`; delivery metadata commit: `8c900ef`. Merged to M03 at `03c879e` and pushed both branches.
- W19 returned: its Direct settings persistence test uses `useInMemoryStoreForTesting`, so the `physical_reads_writes` claim is unsupported. Worker asked to replace the claim or use an isolated real SQLite fixture and update the partition. No W19 commit integrated.
- W20 returned: its test fixture lacks per-test database shutdown/reset, and AppStore reinitialization over the same open database does not establish process-restart persistence. Worker asked to isolate cleanup and narrow/re-prove restart claims. No W20 commit integrated.
- W17 manager-authored handoff accepted after matching all claims to assigned pairs and review of the local backup service calls and isolated temp artifacts. Claims: 4/95; 91 remain. Test commit `16b8bb2`; corrected delivery commit `f7f3434`; merged at `7fb78a4`.

### Batch 2 checkpoint

- W19 corrected the fixture to a temporary file-backed SQLite database, closed and reopened it, and now claims only `SYS-040.physical_reads_writes` (1/90). Static review accepted the revised evidence. Test commit `4da1cf0`; delivery commit `b010472`; merged at `ef5e725` and pushed both branches.
- W22 partial handoff accepted after reviewing direct application-owned manifest parsing and version comparison with fixed local input (no external request claim). Claims: 2/85; 83 remain. Test commit `3507855`; delivery commit `f6f20c0`; merged at `5aad0f0` and pushed both branches.
- W18 remains accepted at 6/94 (88 remaining), merged at `03c879e`.
- W21 is active. W20 resolved file isolation and close/reopen evidence but manager review identified that the fixture should also close the AppStore instances it owns before releasing the database; that cleanup improvement is requested. The W20 handoff remains unaccepted.

### Batch 3 checkpoint

- W17 added concurrent creation rejection, invalid-key failure behavior, Host/Client auto-backup gating, and same-day due-check idempotency. The latest two add `AUX-026.invalid_boundary` and `AUX-026.retry_idempotency`; W17 now has 8/95 claims and 87 remaining. Latest test commit `e6b1e56`; delivery commit `5380994`; follow-up merged at `7bd628f`.
- W17 Drive-local settings tests were reviewed; disconnect evidence was remapped from `SYS-030` to `SYS-031` and unsupported `SYS-029.cross_module` removed. Claims now 15/95, 80 remain. Test commit `ecfc5dc`; corrected delivery commit `b25439d`; merged at `1c735ff`.
- W17 added local OAuth precondition and synthetic HTTP-400 failure tests for `SYS-030`; no real OAuth/Drive call or remote success is claimed. Claims now 17/95, 78 remain. Test commit `883986b`; delivery commit `b269d17`; merged at `d980192`.
- W17 added MockClient boundaries for host-only Drive backup, multipart upload failure, and authenticated download 404 mapping. Accepted app request/error handling only; no provider success claim. Claims now 22/95, 73 remain. Test commit `491cc69`; delivery commit `8a16733`; merged at `813af4b`.
- W20 added unique temporary SQLite files per case, actual close/reopen for persistence claims, and complete tracked AppStore teardown. Static review accepted the 16/120 exact-pair claims; 104 remain. Test commit `3ed192b`; final delivery commit `6a63e06`; merged at `6b09809` and both branches pushed.
- W22 remains accepted at 2/85, merged at `5aad0f0`.
- W23 partial handoff accepted after reviewing real SQLite-backed audit-chain verification and repeat-read-only behavior. Claims: 2/61; 59 remain. Test commit `82ed5ec`; delivery commit `e9e31f6`; merged at `412b2b0` and pushed both branches.
- W21's first handoff recorded 29/110 claims. Manager review returned the in-memory provider-settings physical-write claims and the retry test's failure-atomicity claim. The worker removed those three unsupported claims and supplied a valid 26/110 partition; static review accepted it. Test commit `4cfbc72`; corrected delivery commit `ddffde9`; merged at `5bf85d3`.
- W21 added a concurrency retry case against the same SQLite exchange and an injected trigger failure in conversation-touch persistence. The test asserts the failed exchange remains unchanged, supporting retry concurrency and failure atomicity. Claims now 28/110; 82 remain. Test commit `3e762e0`; delivery commit `5fc2f84`; merged at `f5a3c68`.
- W21 added provider-setting and consent persistence through the real settings service and a temporary SQLite-backed SharedPreferences test adapter, closed/reopened storage, then read values through a fresh AppStore. Claims now 32/110; 78 remain. Test commit `e7641ed`; delivery commit `763a578`; merged at `e9f86c1`. Platform SharedPreferences implementation behavior remains outside these claims.
- W21 also added same-store/different-user and different-store history isolation cases, plus a direct SQLite check that deletion leaves no turn rows. These strengthen already claimed permission and physical-write pairs; total remains 32/110. Test commit `9832651`; delivery commit `91c2ba3`; merged at `f72d8ea`.
- W24 partial handoff accepted after reviewing isolated file-backed backup/restore/reset behavior, actual close/reopen durability, authorized and denied sensitive actions, and target-scoped sync queue recovery. Claims: 27/108; 81 remain. Test commit `13176b2`; delivery commit `d54acf0`; merged at `bc2af76` and pushed both branches.
- W24 added concurrent backup merge, SQLite-triggered merge rollback, Direct Host peer-ack queue settlement, compaction-floor behavior and foreign store/branch/device identity preservation during selected restore. Claims now 41/108; 67 remain. Test commit `5d224b7`; delivery commit `ea73d49`; merged at `2d0de14`.
- W24 added corrupt-archive verification that leaves restore-drill readiness false and concurrent failed-queue retry recovery with file-reopen persistence. Accepted `AUX-014.cross_module` and `AUX-059.concurrency`; claims now 43/108, 65 remain. Test commit `46736f5`; delivery commit `278c181`. Claims cover local application behavior; no external transport result is claimed.
- W24 is active.

- W17 added credential import and folder-link clipboard UI cases with local file-picker/clipboard fakes and an isolated SQLite-backed store. Accepted six pairs: SYS-041 normal/physical_reads_writes/invalid_boundary/failure_atomicity and SYS-042 normal/physical_reads_writes. Claims now 28/95; 67 remain. Test commit `b24ac95`; delivery commit `1d51feb`.
- W17 strengthened backup schedule persistence with independent reads of enabled, destination and retention keys. Accepted `SYS-027.physical_reads_writes`; claims now 29/95, 66 remain. Test commit `f81d35f`; delivery commit `fbddc6f`.
- W21 added report Excel/PDF export tests using locally generated bytes and a temp-directory save-path fake. The workbook file is inspected for fixture values, PDF output checked for signature and persisted size, and empty/cancel paths assert no artifact. Accepted AUX-007/AUX-050/AUX-051 normal, invalid_boundary, physical_reads_writes, and cross_module (12 pairs). Claims now 44/110; 66 remain. Test commit `20aa6b3`; delivery commit `3665a92`. Native save-dialog and bundled PDF font execution remain unverified.
- W21 added attachment validation for UTF-8/BOM/empty/unsupported/oversized input and failed-exchange retry boundaries including unknown IDs, user/store scope and close/reopen persistence. Returned once to add test-scoped save/restore of global `FilePicker.platform`; fix accepted. Six pairs accepted: AUX-020 normal/invalid_boundary and AUX-049 normal/invalid_boundary/permissions/restart. Claims now 50/110; 60 remain. Test batch `fa7869b`, cleanup fix `8b6a8ea`, latest delivery commit `6f4f9b3`; fake picker bytes are not claimed as physical file I/O.
- W20 added a foreign-approval activation failure case that preserves client identity/outbox on reopen, plus per-device suspend/wipe/delete and token isolation across owners and reopen. Accepted SYS-020.failure_atomicity; SYS-024.normal/physical_reads_writes/restart; SYS-025.normal/invalid_boundary/retry_idempotency; SYS-026.normal/cross_module/restart. Claims now 26/120; 94 remain. Test commit `3f5ff76`; delivery commit `bf73caf`. Assertions cover local device access state only; no remote revocation or wipe success is claimed.
- W19 strengthened Direct settings persistence by checking one stored row after repeated save, complete state after file reopen, and malformed JSON failure-closed behavior without changing raw stored data. Accepted SYS-040.normal/restart/retry_idempotency/invalid_boundary/failure_atomicity. Claims now 6/90; 84 remain. Test commit `604e723`; delivery commit `9b1c9d7`. No transport or peer conflict claim is made.
- W19 added LAN pairing adapter tests for generated code/expiry persistence and contract fields, Client-role denial before host start, and a fake local host-start failure that preserves old credentials. Accepted SYS-021.normal/physical_reads_writes/permissions. Claims now 9/90; 81 remain. Test commit `526fda1`; delivery commit `d59d61f`. Fake boundary does not open a socket or claim a host service.
- W19 added Direct pairing tests for Host request/result mapping, Client denial before request, and synthetic 409 conflict handling. Accepted SYS-022.normal/permissions/invalid_boundary. Manager returned `SYS-022.physical_reads_writes` because the test only inspects a MockClient request; it is now correctly unclaimed. Claims now 12/90; 78 remain. Test commit `5032a36`; corrected manifest commit `74121a6`. No real service result is claimed.
- W19 added Direct claim handling with synthetic same-store and foreign-store responses. The matching Store response updates client identity and provisional settings in isolated SQLite; a foreign Store response leaves both stored values byte-for-byte unchanged. Accepted SYS-014.cross_module/physical_reads_writes/failure_atomicity. Claims now 15/90; 75 remain. Test commit `a1e2d75`; delivery commit `a33e181`. Mock response tests do not claim external service success.
- W19 added a restricted `sync.view`-only session case against the AppStore persistence operation used by sync settings save. Attempted Direct transport mutation is denied with identity and previous Direct settings unchanged. Accepted SYS-040.permissions. Claims now 16/90; 74 remain. Test commit `5035838`; delivery commit `6e3b03c`. UI rendering and external transport are not claimed.
- W19 added an authorized `sync.manage` case that persists Direct transport identity and bootstrap settings through separate app services, then reads both from isolated SQLite. Accepted SYS-040.cross_module. Claims now 17/90; 73 remain. Test commit `ef35c7d`; delivery commit `356f949`. No widget UI or external connection is covered.
- W19 added concurrent saves to one Direct settings key against isolated SQLite; one complete submitted configuration remains as the single stored row, and the loader agrees with the persisted record. Accepted SYS-040.concurrency. Claims now 18/90; 72 remain. Test commit `909c048`; delivery commit `ea608bf`.
- W18 added fail-closed corrupt SQLite startup with concurrent retry initialization, plus graceful AppStore shutdown followed by file reopen and persisted-value verification. Accepted AUX-010.invalid_boundary/concurrency/failure_atomicity and AUX-058.normal/physical_reads_writes/restart/cross_module. Claims now 13/94; 81 remain. Test commit `2c58d99`; delivery commit `4977a81`. Corrupt-startup atomicity does not claim injected partial migration rollback.
- W20 added a mocked Direct control-plane host-transfer approval boundary: a synthetic 503 and retry response leave local approval/outbox state unchanged until a separate local approval call. Accepted SYS-019.failure_atomicity. Claims now 27/120; 93 remain. Test commit `b1c17fa`; delivery commit `08e66e0`. No external service success is claimed.
- W20 added Client-side approval denial before HTTP dispatch and verified the client role, Host pointer and absent approval marker after database reopen. Accepted SYS-019.permissions/restart. Claims now 29/120; 91 remain. Test commit `924bc12`; delivery commit `137f3c6`. No server-side policy result is claimed.
- W18 added a file-backed WAL shutdown checkpoint obstruction case; after the manager records the checkpoint error and clears the DB handle, reopening retains the committed WAL value and passes SQLite integrity inspection. Accepted AUX-058.failure_atomicity. Claims now 14/94; 80 remain. Test commit `82435d4`; delivery commit `7020306`. The test was not executed; busy-reader timing remains unverified.
- W18 added isolated SQL editor coverage for blocked schema destruction in write mode and a corrective SQL write that restores the original row through close/reopen. Accepted SYS-036.permissions/reversal. Claims now 16/94; 78 remain. Test commit `94a16a9`; delivery commit `6dae805`.
- W18 added SQL result JSON export checks for exact local file contents, empty-result rejection before picker invocation, and cancellation with no artifact. Accepted SYS-010.normal/physical_reads_writes/invalid_boundary. Claims now 19/94; 75 remain. Test commit `d584478`; delivery commit `513e9b7`. The fake picker covers app file-writing behavior only.
- W18 added two isolated file-backed SQLite databases and verified SQL-editor queries follow the active database while the other file retains its own marker. Accepted SYS-009.normal/physical_reads_writes. Claims now 21/94; 73 remain. Test commit `dc78dd4`; delivery commit `52874ac`.
- W18 added repeat-shutdown and zero-checkpoint-attempt boundaries; both reopen the isolated file and verify committed rows remain readable, with integrity checked for the zero-attempt case. Accepted AUX-058.retry_idempotency/invalid_boundary. Claims now 23/94; 71 remain. Test commit `4bf5d66`; delivery commit `c76dffd`.
- W18 added app-to-SQL-editor persistence coverage: write a scalar through `LocalDatabaseService`, inspect it through SQL, close/reopen SQLite, and verify both APIs return the value. Accepted SYS-036.cross_module. Claims now 24/94; 70 remain. Test commit `37a8b8e`; delivery commit `03b8823`.
- W18 added an unknown-table SQL query boundary; a later valid read returns the intact fixture row and SQLite integrity remains valid. Accepted SYS-009.invalid_boundary. Claims now 25/94; 69 remain. Test commit `16683ad`; delivery commit `8ed908a`.
- W20 added simultaneous local approval of two distinct clients, checking that the approval marker and request payload agree on one current target, both attributed events remain, and both survive reopen. Accepted SYS-019.concurrency. Claims now 36/120; 84 remain. Test commit `edd74e3`; delivery commit `0ff89b2`. Coverage is local state and does not claim remote propagation.
- W20 added real app LAN Host endpoint requests from an ephemeral loopback server to verify suspended/wipe-pending/deleted device responses, stale token rejection, active peer admission, and behavior after DB reopen. Accepted SYS-024.sync, SYS-025.sync, SYS-026.sync. Claims now 39/120; 81 remain. Test commit `e090dec`; delivery commit `ade77ff`. It uses fixture tokens and a local test listener only.
- W20 added LAN wipe-ACK cases for stale and cross-device token denial, matching token confirmation, pending-state preservation, and replay after file-backed reopen. Accepted SYS-025.cross_module/failure_atomicity and SYS-026.failure_atomicity. Claims now 42/120; 78 remain. Test commit `4b8aa5c`; delivery commit `0490ee5`. ACK receipt is local behavior only; client wipe completion is not claimed.
- W20 added simultaneous activation of one locally approved client plus replay rejection. Exactly one Host transition and one `HOST_CHANGED` event are asserted through file reopen. Accepted SYS-020.concurrency/retry_idempotency. Claims now 31/120; 89 remain. Test commit `8b75706`; delivery commit `3eaa2f2`. This covers local state only; remote propagation is not claimed.
- W20 added device A wipe-token rotation and deletion while preserving device B’s independent pending token/state, rejecting stale and cross-device tokens, and verifying persistence after reopen. Accepted SYS-025.physical_reads_writes/restart and SYS-026.invalid_boundary/physical_reads_writes. Claims now 35/120; 85 remain. Test commit `e3539c3`; delivery commit `8d5ebbf`. Coverage is local token/state only.

Accepted partial delivery total: 211 exact pairs across all eight workers. M03 still has 552 assigned pairs without an accepted claim. All execution remains `NOT_RUN`.
