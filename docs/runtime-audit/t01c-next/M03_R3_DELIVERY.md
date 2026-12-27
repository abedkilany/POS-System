# M03 Round 3 Delivery

**Repository:** `abedkilany/POS-System`  
**Branch:** `audit/t01c/next/arch-m03-r3`  
**Base:** `18c858fec767b2090a733a87079c14d87c8719e7`  
**Scope:** M03 tracked open requirements, excluding gap-triage `IMPLEMENTATION_DEFECT` rows.  
**Review posture:** static evidence inventory only; all test execution remains `NOT_RUN`; central reviewer owns final acceptance.

## Reconciliation and result

- `requirements.csv` contains 636 M03-tracked pairs: 471 accepted and 165 open (113 `PARTIAL`, 44 `MISSING`, 8 `BLOCKED`).
- `gap-triage.csv` classifies the 165 open pairs as 26 `IMPLEMENTATION_DEFECT`, leaving **139** in this round scope (114 `UNRESOLVED`, 14 `TEST_ONLY`, 6 `ENVIRONMENT`, 5 `FUNCTIONAL_DECISION`).
- R9 independently labels 29 M03 rows `IMPLEMENTATION_DEFECT`, three more than gap-triage: `SYS-005.reversal`, `SYS-007.failure_atomicity`, and `SYS-029.concurrency`. These stay listed below to preserve the requested 139-key extraction, but are **deferred to the central architect per R9**. Thus 136 entries are eligible for this architect’s static evidence review; 3 are explicitly routed out.
- R9 routing on the 139 selected keys has 62 `SOURCE_TRACE`, 34 `EVIDENCE_REVIEW`, 19 `FUNCTIONAL_DECISION`, 15 `TEST_ONLY`, 6 `ENVIRONMENT`, and 3 central-defect routes. This report preserves existing statuses and does not claim acceptance.
- Scope includes sync, backup/restore, settings, services, and database operations across Host/Client/Local/LAN/Direct where each underlying requirement says applicable. No live service, production data, test runner, analyzer, build, app, or Actions were used.
- Existing batch 13 is treated as the central remediation boundary. Previously accepted central fixes are not repeated. No application source or central ledger was changed.

## Per-requirement disposition

Each row below carries its current status, routing class, evidence locator, and the recorded blocker/next step. A witness reference is a source locator or authored test declaration only; it is not execution evidence. Empty locator means no pinned witness is recorded.

### 001. `SYS-002.cross_module` — BLOCKED

- **Routing:** `FUNCTIONAL_DECISION`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Import backup (selected sections variant); Settings
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** M03: selected restore/merge indexed entry, process-local trace persistence, or destructive logs recovery policy must be resolved before assertion.
- **Next/resume:** Implement approved D01–D09 rule if exact source contract permits; resolve remaining implementation specifics without speculative redesign; provide scoped witness.

### 002. `SYS-002.retry_idempotency` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Import backup (selected sections variant); Settings
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_selected_backup_import_retry_test.dart:21; rev 9a287721b6136ed9bf01fbaacc59d1113db51579; sha256 c5bb6b31d2e52d28317784190bd5a2465d610bb42905a914b1884dab602d117e; selector replaying the same selected-products restore keeps one durable row
- **Evidence/blocker:** Two separately authorized imports of the same selected-products backup leave one exact product row in memory and in products_v4, showing idempotent cardinality for the selected product subsection. The broader selected-section contract remains only PARTIAL because this witness does not inspect inventory batches, allocations, warehouse inventory, or stock-operation state that the import route writes; keep open for those durable effects. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 003. `SYS-002.reversal` — BLOCKED

- **Routing:** `FUNCTIONAL_DECISION`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Import backup (selected sections variant); Settings
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** M03: selected restore/merge indexed entry, process-local trace persistence, or destructive logs recovery policy must be resolved before assertion.
- **Next/resume:** Implement approved D01–D09 rule if exact source contract permits; resolve remaining implementation specifics without speculative redesign; provide scoped witness.

### 004. `SYS-002.sync` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Import backup (selected sections variant); Settings
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Assert the exact event payload, serialized section, receiving application state or ACK required by this operation’s indexed contract.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 005. `SYS-003.normal` — BLOCKED

- **Routing:** `FUNCTIONAL_DECISION`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Merge backup; Settings (verify separate UI); Merge backup contract, verified UI imports selected sections; merge is not proven as a separate action.
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** M03: selected restore/merge indexed entry, process-local trace persistence, or destructive logs recovery policy must be resolved before assertion.
- **Next/resume:** Implement approved D01–D09 rule if exact source contract permits; resolve remaining implementation specifics without speculative redesign; provide scoped witness.

### 006. `SYS-003.permissions` — BLOCKED

- **Routing:** `FUNCTIONAL_DECISION`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Merge backup; Settings (verify separate UI); Merge backup contract, verified UI imports selected sections; merge is not proven as a separate action.
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** M03: selected restore/merge indexed entry, process-local trace persistence, or destructive logs recovery policy must be resolved before assertion.
- **Next/resume:** Implement approved D01–D09 rule if exact source contract permits; resolve remaining implementation specifics without speculative redesign; provide scoped witness.

### 007. `SYS-003.retry_idempotency` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Merge backup; Settings (verify separate UI); Merge backup contract, verified UI imports selected sections; merge is not proven as a separate action.
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Replay the same intent with stable identity or a supported replay model and check resulting cardinality and side effects.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 008. `SYS-005.normal` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Recover existing business data via Direct; Login / Settings / account dashboard — data recovery via Direct; Separate from SEC-011 identity recovery; standalone recovery-file restoration not established.
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Show the indexed operation reaching the expected successful or independently observable result on the owning path.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 009. `SYS-005.physical_reads_writes` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Recover existing business data via Direct; Login / Settings / account dashboard — data recovery via Direct; Separate from SEC-011 identity recovery; standalone recovery-file restoration not established.
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Read the exact persisted state or output artifact through an independent observer.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 010. `SYS-005.retry_idempotency` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Recover existing business data via Direct; Login / Settings / account dashboard — data recovery via Direct; Separate from SEC-011 identity recovery; standalone recovery-file restoration not established.
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_direct_recovery_retry_test.dart:14; rev c5e4401c28e8f72c373127ddc0fa824e427ed010; sha256 16e7b9518e8a9fa8d816dd2d278f61a63a2b357e23baa998898b2ac5c6247f7a; selector replaying a denied Direct recovery claim has no local side effects
- **Evidence/blocker:** The unrun witness replays the exact expired recovery claim twice, observes identical POST target/body and two 409 results, and verifies local runtime and SQLite identity stay unchanged. It only covers a claim rejected before mutation; successful recovery replay and relay effects remain untested. Keep PARTIAL and open for a successful-claim replay contract; execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 011. `SYS-005.reversal` — PARTIAL

- **Routing:** `IMPLEMENTATION_DEFECT`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Recover existing business data via Direct; Login / Settings / account dashboard — data recovery via Direct; Separate from SEC-011 identity recovery; standalone recovery-file restoration not established.
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_direct_recovery_identity_failure_atomicity_test.dart:14; rev 78a1e584de62e866e1b99197534950792f2bb0ca; sha256 f2a571e4457d3f9cd7d936b54c27c69337b8a1de263bae7bace9ed3559bf9b7b; selector failed recovery identity write leaves memory and SQLite divergent
- **Evidence/blocker:** M03 and existing row identify concrete identity/reset partial commit or mixed concurrent Drive settings; repair/compensate exact failure boundary; static evidence only.
- **Next/resume:** Defer to central architect; R9 marks this an implementation defect. Trace exact implicated source; scoped repair, regression witness with durable/visible postimage; no app change before owner authorizes implementation.

### 012. `SYS-005.restart` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Recover existing business data via Direct; Login / Settings / account dashboard — data recovery via Direct; Separate from SEC-011 identity recovery; standalone recovery-file restoration not established.
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Use fresh application/service instances across the relevant durable file reopen and assert identity, state and required side effects.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 013. `SYS-005.sync` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Recover existing business data via Direct; Login / Settings / account dashboard — data recovery via Direct; Separate from SEC-011 identity recovery; standalone recovery-file restoration not established.
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Assert the exact event payload, serialized section, receiving application state or ACK required by this operation’s indexed contract.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 014. `SYS-006.failure_atomicity` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Rebuild client from host; Settings
- **Evidence on record:** test/runtime_audit_t01c_m03_w2_rebuild_snapshot_failure_test.dart:14; rev bf9fdb12a87128fd0b05a61214956e556ef0b3fb; sha256 8b8f951b9aa38376bbef6acd6e901318a19796f6eab3bfb3346e6d8a3c244192; selector SYS-006 failed Host snapshot chunk leaves the Client preimage intact
- **Evidence/blocker:** The real Client repair route receives a valid Host manifest and then an injected 503 for the first snapshot chunk. It returns failure, requests no subsequent path, and independent product, identity, and persisted pull-cursor assertions remain at their preimages. This proves failure safety before snapshot application; it does not inject a failure inside the multi-table restore commit, so keep the axis PARTIAL/open for that untested stage. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 015. `SYS-007.retry_idempotency` — PARTIAL

- **Routing:** `FUNCTIONAL_DECISION`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Reset business data; Settings (verify entry); SYS-008 host/business-reset route, separate safeguards; same factoryResetLocalDevice operation.
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_factory_reset_retry_test.dart:9; rev 2320b6d0e19534af59a9205bee7856f6f15a1e37; sha256 76f15a0c93456be72e3deea9b82ebc7506ff367f8ff412c878420ba700eec0cd; selector replaying local factory reset keeps data empty but rotates identity again
- **Evidence/blocker:** M03: define repeated reset/host command/upload/wipe intent versus intentional new action, stable operation identity and remote retry guarantees.
- **Next/resume:** Implement approved D01–D09 rule if exact source contract permits; resolve remaining implementation specifics without speculative redesign; provide scoped witness.

### 016. `SYS-007.failure_atomicity` — PARTIAL

- **Routing:** `IMPLEMENTATION_DEFECT`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Reset business data; Settings (verify entry); SYS-008 host/business-reset route, separate safeguards; same factoryResetLocalDevice operation.
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_settings_business_reset_failure_atomicity_test.dart:22; rev f285c66d31d9f94e39fc1779a8344779c147aadb; sha256 4712be7cdc3943027743f4ac3057f4d128cc6d59028b4a235e5be801c227fc13; selector Settings business reset failure leaves durable product preimage and cleared runtime state
- **Evidence/blocker:** M03 and existing row identify concrete identity/reset partial commit or mixed concurrent Drive settings; repair/compensate exact failure boundary; static evidence only.
- **Next/resume:** Defer to central architect; R9 marks this an implementation defect. Trace exact implicated source; scoped repair, regression witness with durable/visible postimage; no app change before owner authorizes implementation.

### 017. `SYS-013.invalid_boundary` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Connect/pair LAN client; Sync settings
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_lan_pairing_empty_code_boundary_test.dart:14; rev f54ca3ef677e678c81f8a01dde02084435bebd0d; sha256 7555714621c775ee4e2b412e769f653a694d38c6848b8b419ff347e7be235575; selector blank LAN pairing code is sent empty and rejected without local pairing
- **Evidence/blocker:** The actual LAN pairing service trims whitespace to an empty code, forwards one request, surfaces the mocked 401, and preserves in-memory identity, durable identity bytes, and LAN settings. The blank input crosses the transport boundary instead of being rejected locally; no server-side code state is observed, so keep PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 018. `SYS-013.sync` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Connect/pair LAN client; Sync settings
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Assert the exact event payload, serialized section, receiving application state or ACK required by this operation’s indexed contract.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 019. `SYS-014.normal` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Connect/pair Direct client; Sync settings
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Show the indexed operation reaching the expected successful or independently observable result on the owning path.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 020. `SYS-014.invalid_boundary` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Connect/pair Direct client; Sync settings
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Drive a meaningful invalid or threshold input and assert the defined outcome and relevant invariants.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 021. `SYS-014.permissions` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Connect/pair Direct client; Sync settings
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Drive the exact action as the relevant restricted actor, prove denial or authorized access, and assert side effects where applicable.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 022. `SYS-014.retry_idempotency` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Connect/pair Direct client; Sync settings
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Replay the same intent with stable identity or a supported replay model and check resulting cardinality and side effects.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 023. `SYS-014.sync` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Connect/pair Direct client; Sync settings
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Assert the exact event payload, serialized section, receiving application state or ACK required by this operation’s indexed contract.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 024. `SYS-015.failure_atomicity` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Sync now; Sync settings
- **Evidence on record:** test/runtime_audit_t01c_m03_w2_sync_invalid_boundary_test.dart:19; rev 9574f21d5e7eee038cf8aa2b91b04228645bb995; sha256 8cc8953724cc6e67d52068185cd82d7508b7fe98d846b43fd677e015faeee96d; selector SYS-015 failed Sync now preserves durable pending preimage
- **Evidence/blocker:** The real Settings Sync now path sends one client /changes/pull request and receives a mocked 503. The test confirms the cursor, in-memory pending change/queue identities, durable product row/value, and exact durable sync_events and sync_queue ID lists remain unchanged. Remote peer state and recovery after the failed pull are not observed, so keep PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 025. `SYS-017.physical_reads_writes` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Automatic retry of failed synchronization; background controller (no separate manual retry route established)
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Read the exact persisted state or output artifact through an independent observer.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 026. `SYS-017.cross_module` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Automatic retry of failed synchronization; background controller (no separate manual retry route established)
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Drive the initiating operation and assert the named receiving module, ledger, inventory, artifact or consumer outcome.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 027. `SYS-017.failure_atomicity` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Automatic retry of failed synchronization; background controller (no separate manual retry route established)
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Inject failure at a relevant commit stage and compare the durable, application-visible and queue effects within the affected transaction.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 028. `SYS-017.sync` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Automatic retry of failed synchronization; background controller (no separate manual retry route established)
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Assert the exact event payload, serialized section, receiving application state or ACK required by this operation’s indexed contract.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 029. `SYS-018.retry_idempotency` — PARTIAL

- **Routing:** `FUNCTIONAL_DECISION`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Request host transfer; Sync settings
- **Evidence on record:** test/runtime_audit_t01c_m03_w3_host_transfer_settings_replay_test.dart:11; rev a8746e31d2fa28d425edfec5c1519a7fe917bcef; sha256 cc1144c13d7429c98ff37f50fc3624de7269dac18a37bbaaa99445bd904ff43c; selector M03 replaying the Settings Host-transfer request creates two local commands
- **Evidence/blocker:** M03: define repeated reset/host command/upload/wipe intent versus intentional new action, stable operation identity and remote retry guarantees.
- **Next/resume:** Implement approved D01–D09 rule if exact source contract permits; resolve remaining implementation specifics without speculative redesign; provide scoped witness.

### 030. `SYS-019.retry_idempotency` — PARTIAL

- **Routing:** `FUNCTIONAL_DECISION`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Approve host transfer; Sync settings
- **Evidence on record:** test/runtime_audit_t01c_m03_w2_host_transfer_approval_replay_test.dart:10; rev a378062d85a58b8f6ef272af0c3e38095e595735; sha256 606ccf15cfb4eecf55cbc811e4775a4e3138f929f620a73ab9e19c2f57bf9253; selector SYS-019 replayed Host approval records a second pair of events
- **Evidence/blocker:** M03: define repeated reset/host command/upload/wipe intent versus intentional new action, stable operation identity and remote retry guarantees.
- **Next/resume:** Implement approved D01–D09 rule if exact source contract permits; resolve remaining implementation specifics without speculative redesign; provide scoped witness.

### 031. `SYS-019.failure_atomicity` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Approve host transfer; Sync settings
- **Evidence on record:** test/runtime_audit_w20_host_device_behavior_test.dart:475; rev 680c13c8a9713e897a560de961a3326bf0839504; sha256 a1674523fc9319c941552f2efc1eae851b557d73961eac9264602f17ec38467f; selector Direct approval failure and retry do not mutate local transfer state
- **Evidence/blocker:** Inject failure at a relevant commit stage and compare the durable, application-visible and queue effects within the affected transaction.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 032. `SYS-022.retry_idempotency` — PARTIAL

- **Routing:** `FUNCTIONAL_DECISION`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Generate Direct pairing code; settings/settings_page_sync_pairing_actions.dart#L528-L568
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_direct_pairing_code_success_replay_test.dart:13; rev 131ed938db594377be69ef051c8c54e62b3a8ae0; sha256 3e65f1b1d200c7440ef0f0d5efaf8276ed9f52e5c64f840be2414732c5c0950f; selector successful Direct pairing-code replay creates a second one-time code
- **Evidence/blocker:** Repeating the successful Direct pairing-code creation action causes two backend claim requests and returns two distinct locally generated one-time codes, with no stable replay key. The witness establishes duplicate creation at the service boundary, but the backend active-code cardinality and whether each tap is a new intended code remain unknown; keep PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Implement approved D01–D09 rule if exact source contract permits; resolve remaining implementation specifics without speculative redesign; provide scoped witness.

### 033. `SYS-023.sync` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Clear invalid pending sync changes; settings/settings_page_sync_pairing_actions.dart#L589-L614
- **Evidence on record:** test/runtime_audit_t01c_m03_w3_clear_sync_boundary_retry_test.dart:141; rev fc2208b9f0af415ed44865454b6d746c57f70704; sha256 bdb69feec30efb7523ae18699e4f99d60a1924237a38b0c93b0e355a5e142593; selector M03 Settings clear action updates persisted sync changes and queue
- **Evidence/blocker:** The actual Settings clear confirmation removes the invalid pending identity update and queue entry, persists empty JSON state, preserves exact app_identity_v1 bytes, and leaves zero app_identity sync_events. This verifies the local cleanup but exposes no outgoing transport event or peer ACK, so cross-device sync remains PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 034. `SYS-024.invalid_boundary` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Suspend/resume device; settings/settings_page_sync_monitoring.dart#L177
- **Evidence on record:** test/runtime_audit_t01c_m03_w2_suspend_blank_device_boundary_test.dart:12; rev 65f7abf00172ac6dfaa22071fbf40ca6ec7af3a0; sha256 94f01d3ef131d5b5bbdfb86eafb21288a7baa6878b14aa9528e647951c61279e; selector SYS-024 blank device id reaches Direct suspend boundary
- **Evidence/blocker:** The service forwards a whitespace-only deviceId unchanged to one Direct POST, receives the mocked 400, returns failure, and leaves local suspended-device state empty. This exposes the client boundary and no-local-mutation outcome, but server-side validation semantics are only mocked; keep PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 035. `SYS-025.concurrency` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Delete device; settings/settings_page_sync_monitoring.dart#L234
- **Evidence on record:** test/runtime_audit_w20_host_device_behavior_test.dart:1278; rev 680c13c8a9713e897a560de961a3326bf0839504; sha256 a1674523fc9319c941552f2efc1eae851b557d73961eac9264602f17ec38467f; selector concurrent duplicate wipe acknowledgments do not finalize either device deletion
- **Evidence/blocker:** Isolated LAN response and pending-record assertions show acknowledgement handling. They do not drive a concurrent revoke or permanent-delete transition, inject a failure after these commands have changed state, or verify client wipe completion.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 036. `SYS-025.failure_atomicity` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Delete device; settings/settings_page_sync_monitoring.dart#L234
- **Evidence on record:** test/runtime_audit_t01c_m03_w2_device_delete_remote_failure_test.dart:20; rev 4ded21055350e5301b0dc88111f36b03c0bafc61; sha256 138a8aa4c8a157cc2c202ab9f9fedd457e382aa6182997455b9207b17ad03bda; selector SYS-025 failed remote revoke leaves durable wipe pending state
- **Evidence/blocker:** The real Settings Delete/revoke route receives 503. The paired device and Host registry stay present, while persisted wipe-pending device/token records remain available for retry and the device is not marked deleted. This is a safe staged state after remote failure, but no successful revoke or client wipe completion is observed; keep PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 037. `SYS-026.failure_atomicity` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Permanently delete device record; settings/settings_page_sync_monitoring.dart#L275
- **Evidence on record:** test/runtime_audit_w20_host_device_behavior_test.dart:1170; rev 680c13c8a9713e897a560de961a3326bf0839504; sha256 a1674523fc9319c941552f2efc1eae851b557d73961eac9264602f17ec38467f; selector LAN wipe acknowledgments require the addressed device token and retain pending records
- **Evidence/blocker:** Isolated LAN response and pending-record assertions show acknowledgement handling. They do not drive a concurrent revoke or permanent-delete transition, inject a failure after these commands have changed state, or verify client wipe completion.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 038. `SYS-028.retry_idempotency` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Create local backup now; settings/settings_page_backup_widgets.dart#L199-L206
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Replay the same intent with stable identity or a supported replay model and check resulting cardinality and side effects.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 039. `SYS-029.concurrency` — PARTIAL

- **Routing:** `IMPLEMENTATION_DEFECT`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Configure automatic Drive backup; settings/settings_page_backup_widgets.dart#L456-L463
- **Evidence on record:** test/runtime_audit_t01c_m03_w3_drive_backup_settings_concurrency_test.dart:102; rev 154603ff34297b227ad43bb84ca33d4e95acde4e; sha256 f4c0551ebdf99c7d0d20fcad894f2c81c01864bee140ca7cc814f340d98b5e56; selector M03 overlapping Drive settings saves expose their field write order
- **Evidence/blocker:** M03 and existing row identify concrete identity/reset partial commit or mixed concurrent Drive settings; repair/compensate exact failure boundary; static evidence only.
- **Next/resume:** Defer to central architect; R9 marks this an implementation defect. Trace exact implicated source; scoped repair, regression witness with durable/visible postimage; no app change before owner authorizes implementation.

### 040. `SYS-032.physical_reads_writes` — PARTIAL

- **Routing:** `ENVIRONMENT`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Create Drive backup now; settings/settings_page_backup_widgets.dart#L587-L594
- **Evidence on record:** test/runtime_audit_w17_drive_configuration_test.dart:309; rev fbddc6f7be3a4c4027b8e8ef7f1b8ef987fc5b2b; sha256 e18bedc22426c5db0fe53915e3b73d5e7853431d898be2d6f46a58c69030d1f4; selector Drive backup upload failure is surfaced without recording success
- **Evidence/blocker:** Synthetic provider failures validate app-owned request/error handling. The asserted request and 404/503 responses establish no completed upload/download, durable restore, or provider data mutation.
- **Next/resume:** Build controlled fixture/seam; preserve Windows/runtime gate and explicitly limit mock claim.

### 041. `SYS-032.retry_idempotency` — PARTIAL

- **Routing:** `FUNCTIONAL_DECISION`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Create Drive backup now; settings/settings_page_backup_widgets.dart#L587-L594
- **Evidence on record:** test/runtime_audit_t01c_m03_w2_google_drive_backup_replay_test.dart:11; rev 6246ee5c34b7ef0d07202e51f2200719d1131a6e; sha256 f7e39962e408520b016535ff36099cf316e12e404de0e1366e498143b4ff8aa8; selector SYS-032 replaying manual Drive backup uploads a second archive
- **Evidence/blocker:** M03: define repeated reset/host command/upload/wipe intent versus intentional new action, stable operation identity and remote retry guarantees.
- **Next/resume:** Implement approved D01–D09 rule if exact source contract permits; resolve remaining implementation specifics without speculative redesign; provide scoped witness.

### 042. `SYS-036.retry_idempotency` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Execute SQL in write mode; database admin page; database/database_page_methods_02.dart#L35-L81
- **Evidence on record:** test/runtime_audit_w18_database_sql_behavior_test.dart:71; rev dc015c3112b3f4bc8c9a7420fe483de9cec566f9; sha256 5457c797c33f103a252be977fdbf94219d13d8a8f0678486b9a89c6e1a018485; selector write scripts roll back partial failure and successful retries survive reopen
- **Evidence/blocker:** Replay the same intent with stable identity or a supported replay model and check resulting cardinality and side effects.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 043. `SYS-040.sync` — PARTIAL

- **Routing:** `ENVIRONMENT`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Save synchronization configuration (host/client and transport variants); settings/settings_page_sync_configuration.dart#L226-L299
- **Evidence on record:** test/runtime_audit_w19_sync_permission_behavior_test.dart:92; rev 348f972992ba793124686314cccb9b6cc8a4c90f; sha256 6a86e13a50f1389b58f797ac0a5eab754d1dd00ac9287ac7f83a85712de073f7; selector sync manager saves Direct transport and bootstrap settings together
- **Evidence/blocker:** The test selects Direct transport from persisted local configuration. It provides no queued/applied peer event, acknowledgment or transfer; credit is limited to the app-owned configuration boundary.
- **Next/resume:** Build controlled fixture/seam; preserve Windows/runtime gate and explicitly limit mock claim.

### 044. `SYS-043.physical_reads_writes` — BLOCKED

- **Routing:** `FUNCTIONAL_DECISION`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Clear synchronization trace; shared/sync_monitoring_section_split_01.dart#L685-L690
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** M03: selected restore/merge indexed entry, process-local trace persistence, or destructive logs recovery policy must be resolved before assertion.
- **Next/resume:** Implement approved D01–D09 rule if exact source contract permits; resolve remaining implementation specifics without speculative redesign; provide scoped witness.

### 045. `SYS-043.failure_atomicity` — BLOCKED

- **Routing:** `FUNCTIONAL_DECISION`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Clear synchronization trace; shared/sync_monitoring_section_split_01.dart#L685-L690
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** M03: selected restore/merge indexed entry, process-local trace persistence, or destructive logs recovery policy must be resolved before assertion.
- **Next/resume:** Implement approved D01–D09 rule if exact source contract permits; resolve remaining implementation specifics without speculative redesign; provide scoped witness.

### 046. `SYS-043.restart` — BLOCKED

- **Routing:** `FUNCTIONAL_DECISION`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Clear synchronization trace; shared/sync_monitoring_section_split_01.dart#L685-L690
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** M03: selected restore/merge indexed entry, process-local trace persistence, or destructive logs recovery policy must be resolved before assertion.
- **Next/resume:** Implement approved D01–D09 rule if exact source contract permits; resolve remaining implementation specifics without speculative redesign; provide scoped witness.

### 047. `SYS-044.retry_idempotency` — PARTIAL

- **Routing:** `FUNCTIONAL_DECISION`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatic client local reset following Host revocation (LAN route); Alias to SYS-008 common reset operation; distinct remote trigger and no interactive local permission prompt: LAN push/pull non-success response explicitly requests wipe, acknowledgement followed by factoryResetLocalDevice(enforcePermission:false). **Isolated only; never execute against live data.** , ,
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_lan_revocation_retry_test.dart:14; rev 5c704dd4bb24c53523a8ac650cee0d4e56b213b7; sha256 c6bc10efe2b46a75d39eac40ae0d0c532619ca3b302a423b80ac1a5999c53f42; selector replayed LAN wipe command acknowledges each reset identity
- **Evidence/blocker:** M03: define repeated reset/host command/upload/wipe intent versus intentional new action, stable operation identity and remote retry guarantees.
- **Next/resume:** Implement approved D01–D09 rule if exact source contract permits; resolve remaining implementation specifics without speculative redesign; provide scoped witness.

### 048. `AUX-002.cross_module` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Check/download application update; Maintenance / Settings; Parent → AUX-031–035
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Drive the initiating operation and assert the named receiving module, ledger, inventory, artifact or consumer outcome.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 049. `AUX-002.retry_idempotency` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Check/download application update; Maintenance / Settings; Parent → AUX-031–035
- **Evidence on record:** test/runtime_audit_t01c_m03_w2_update_download_retry_idempotency_test.dart:11; rev b94239d13802911b67a6e42545f3e8d6f3aed546; sha256 300b7608dfe206dea958f61c50a5f3d6d3d01ed8bb242dd6955738415f0e8bc5; selector M03 retrying the same Windows update reuses one local artifact path
- **Evidence/blocker:** The unrun Windows-gated witness downloads the same release twice and confirms stable local path, bytes, and persisted installer record. The server observes two GET requests, and no partial-transfer retry or server deduplication contract is established. Keep PARTIAL and open for the remaining replay/idempotency boundary. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 050. `AUX-002.failure_atomicity` — PARTIAL

- **Routing:** `TEST_ONLY`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Check/download application update; Maintenance / Settings; Parent → AUX-031–035
- **Evidence on record:** test/runtime_audit_t01c_m03_w2_update_failure_preserves_previous_test.dart:11; rev 63eac89cc08d4bd3d4064890ac53a566cdde6764; sha256 981f26dfc0ffc86d871ebc3fe2aa050dbff4b089befb7ce2bfd52d62539a4657; selector AUX-002 failed newer download preserves the prior installer record
- **Evidence/blocker:** M03 ledger preserves prior artifact but leaves failed-target cleanup unasserted; add exact artifact/temp and registration check, escalate to code fix if source contradicts.
- **Next/resume:** Write/extend existing test on exact route, verify assertions and source compatibility; if contradiction escalate as defect.

### 051. `AUX-004.reversal` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Cleanup soft-deleted records; Maintenance (verify entry); Conditional cleanup on snapshot application; no independent manual button established.
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Assert compensating values, links to the original operation and preservation of attributable history.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 052. `AUX-010.normal` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Initialize application/store on startup; Startup (background); Migration/hydration substeps need trigger inventory.
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Show the indexed operation reaching the expected successful or independently observable result on the owning path.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 053. `AUX-010.physical_reads_writes` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Initialize application/store on startup; Startup (background); Migration/hydration substeps need trigger inventory.
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Read the exact persisted state or output artifact through an independent observer.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 054. `AUX-010.cross_module` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Initialize application/store on startup; Startup (background); Migration/hydration substeps need trigger inventory.
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Drive the initiating operation and assert the named receiving module, ledger, inventory, artifact or consumer outcome.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 055. `AUX-010.restart` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Initialize application/store on startup; Startup (background); Migration/hydration substeps need trigger inventory.
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Use fresh application/service instances across the relevant durable file reopen and assert identity, state and required side effects.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 056. `AUX-011.permissions` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatic sync; Background; Parent → AUX-024/025
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Drive the exact action as the relevant restricted actor, prove denial or authorized access, and assert side effects where applicable.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 057. `AUX-011.concurrency` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Automatic sync; Background; Parent → AUX-024/025
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Overlap work on the pertinent boundary and assert the outcomes of all relevant operations and durable invariants.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 058. `AUX-012.normal` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatic local/Drive backup; Background; Parent → AUX-026/027
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Show the indexed operation reaching the expected successful or independently observable result on the owning path.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 059. `AUX-012.sync` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatic local/Drive backup; Background; Parent → AUX-026/027
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Assert the exact event payload, serialized section, receiving application state or ACK required by this operation’s indexed contract.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 060. `AUX-013.retry_idempotency` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Create recovery checkpoint; maintenance/maintenance_page_split_02.dart#L34-L42
- **Evidence on record:** test/runtime_audit_t01c_m03_w3_checkpoint_replay_identity_test.dart:10; rev 85c99497267903294323f58c3140a7cdc63f5940; sha256 e97fa32d3f19676064ab89c63d4da5abb908fe5a9e104c4a2371f2a5cba376fd; selector M03 replaying a completed checkpoint request creates another artifact
- **Evidence/blocker:** The unrun witness repeats the same checkpoint action, produces two distinct valid .vtb files, and records two checkpoint audit rows. The service has no stable operation ID and derives a timestamped path per invocation. This is concrete duplicate-effect evidence, not idempotency success. Keep PARTIAL and open; execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 061. `AUX-021.retry_idempotency` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Edit subscriber; admin/admin_subscribers_page_split_01.dart#L122-L357
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_subscriber_replay_boundary_test.mjs:40; rev bfa68551af00270dc3eb636dc1ab972409597693; sha256 c31343248641fca74125a591f6c19fbf5ebe7840086ceedbada2004525d37f64; selector replaying the same subscriber update writes all three rows again
- **Evidence/blocker:** The unrun server-handler witness submits the same accountId and identical subscriber update body twice; the query recorder observes the handler issue account, store, and subscription UPDATEs on both attempts, each updating updated_at. This documents repeated side effects for the bounded replay, but does not establish an approved idempotency key or timestamp/replay contract. Keep PARTIAL and open; execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 062. `AUX-021.concurrency` — PARTIAL

- **Routing:** `ENVIRONMENT`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Edit subscriber; admin/admin_subscribers_page_split_01.dart#L122-L357
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_admin_subscriber_edit_behavior_test.dart:231; rev 28d082d6d114f33da14fb5bc4373dd7e3d4c9908; sha256 90678d1053500ec5f7f9287c33e7335c7d75485e7a083b87322a5a27b65b987d; selector overlapping admin subscriber saves issue separate PATCH requests
- **Evidence/blocker:** The unrun UI witness holds the first PATCH pending, taps Save again, and observes a second PATCH for the same account. This establishes overlapping duplicate requests but cannot observe server-side serialization, deduplication, or resulting durable account state through the mocked control plane. Keep PARTIAL and open; execution remains NOT_RUN.
- **Next/resume:** Build controlled fixture/seam; preserve Windows/runtime gate and explicitly limit mock claim.

### 063. `AUX-021.failure_atomicity` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Edit subscriber; admin/admin_subscribers_page_split_01.dart#L122-L357
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_admin_subscriber_edit_failure_atomicity_test.dart:12; rev bb354451a5923f022380eb315d544afcbefedc26; sha256 db0e2be5bf81e6f4f692259b90f363c0b69c1f04111de405e7e105890d15b83a; selector failed subscriber edit leaves the displayed profile unchanged
- **Evidence/blocker:** The actual subscriber edit dialog sends one PATCH and receives a mocked 503. It remains open, does not display the attempted profile value, and still shows the original subscriber after cancel. This verifies the client UI preimage after a rejected provider response, but the mocked external admin service cannot establish durable server state or request commit semantics; retain PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 064. `AUX-021.restart` — PARTIAL

- **Routing:** `TEST_ONLY`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Edit subscriber; admin/admin_subscribers_page_split_01.dart#L122-L357
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_admin_subscriber_edit_behavior_test.dart:17; rev 28d082d6d114f33da14fb5bc4373dd7e3d4c9908; sha256 90678d1053500ec5f7f9287c33e7335c7d75485e7a083b87322a5a27b65b987d; selector admin subscriber edit sends the scoped update and reloads it
- **Evidence/blocker:** The witness disposes and recreates AdminSubscribersPage and observes the mock API return the updated value. It does not reopen a fresh application process, service, or durable control-plane state. This supports only widget recreation/readback, not the required restart persistence contract. Keep PARTIAL and open; execution remains NOT_RUN.
- **Next/resume:** Write/extend existing test on exact route, verify assertions and source compatibility; if contradiction escalate as defect.

### 065. `AUX-022.permissions` — PARTIAL

- **Routing:** `TEST_ONLY`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Delete subscriber; admin/admin_subscribers_page_split_01.dart#L400-L425
- **Evidence on record:** test/runtime_audit_t01c_m03_w3_admin_subscriber_delete_boundary_test.dart:103; rev 5d838b7c1e7bd9b091c92c08c250d28eb2d943b9; sha256 465c921da454a28e7aca785fcdce1d4f735c8ba8120ec875c3c3ffc6ff183445; selector M03 subscriber delete returns the endpoint permission denial
- **Evidence/blocker:** The service forwards the supplied token and returns the mocked endpoint 403 with its message, which characterizes error mapping. It does not create an authenticated restricted actor or prove the endpoint role gate, so authorization remains PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Write/extend existing test on exact route, verify assertions and source compatibility; if contradiction escalate as defect.

### 066. `AUX-022.physical_reads_writes` — PARTIAL

- **Routing:** `TEST_ONLY`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Delete subscriber; admin/admin_subscribers_page_split_01.dart#L400-L425
- **Evidence on record:** test/runtime_audit_t01c_m03_w3_admin_subscriber_delete_physical_reads_test.dart:25; rev 42f8d320d50f4de1b85ff98333ea120fc21d71c8; sha256 629882a885e9bae8853fe2420f1bbf516b88f1cb2acf44394fac9c5bd81a5b9c; selector M03 subscriber deletion leaves the persisted local admin cache unchanged
- **Evidence/blocker:** The unrun widget witness confirms a DELETE at a mock receiver, then independently queries SQLite and compares the exact persisted AccountAuthCache row before and after. This establishes the client's local cache no-mutation boundary, but the receiving server storage is mocked and not independently read. Keep PARTIAL and open. Execution remains NOT_RUN.
- **Next/resume:** Write/extend existing test on exact route, verify assertions and source compatibility; if contradiction escalate as defect.

### 067. `AUX-022.retry_idempotency` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Delete subscriber; admin/admin_subscribers_page_split_01.dart#L400-L425
- **Evidence on record:** test/runtime_audit_t01c_m03_w3_admin_subscriber_delete_boundary_test.dart:120; rev 73a5c88c412dc1049ba7e0160b1cdcd0550acdf2; sha256 f3b78f609470aad1f50aa4a710cda0c2075ed3dcbb98d047e785c9d992669a9d; selector M03 replayed subscriber delete sends the same account twice
- **Evidence/blocker:** The same stable subscriber delete intent is issued twice; both mocked calls return success and the captured DELETE bodies contain the same account ID twice. This exposes repeated dispatch with no client idempotency key, but the mock cannot establish remote deletion cardinality or retry-after-uncertain-success behavior; keep PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 068. `AUX-022.restart` — PARTIAL

- **Routing:** `TEST_ONLY`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Delete subscriber; admin/admin_subscribers_page_split_01.dart#L400-L425
- **Evidence on record:** test/runtime_audit_t01c_m03_w2_admin_subscriber_delete_restart_test.dart:31; rev a6be578c6844cec1bc2c482be5b8d6b610333f14; sha256 5bf4ebc5a359b6582801447a5b49a5520c24d169cf8e3dc1b6876dabbe07551f; selector M03 confirmed subscriber deletion remains absent after page remount
- **Evidence/blocker:** The unrun UI witness confirms a server-backed subscriber deletion and remounts the Admin Subscribers page, which issues a fresh GET and shows the subscriber remains absent. This establishes receiver state across a page remount but not a fresh application/service process or local durable-store reopen. Keep PARTIAL and open. Execution remains NOT_RUN.
- **Next/resume:** Write/extend existing test on exact route, verify assertions and source compatibility; if contradiction escalate as defect.

### 069. `AUX-023.physical_reads_writes` — PARTIAL

- **Routing:** `ENVIRONMENT`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Issue subscriber password reset; admin/admin_subscribers_page_split_01.dart#L440-L479
- **Evidence on record:** test/runtime_audit_t01c_m03_w2_subscriber_reset_ui_cross_module_test.dart:13; rev e877995a6d085ac2db9c9cb619c350e0125a0bec; sha256 6a544c8ed26549725e9b24f495f366ee771190eafaa6609bfa6aa4f927e4db54; selector AUX-023 reset code flows from admin action to operator dialog
- **Evidence/blocker:** The unrun UI witness captures the mocked POST and verifies the local AccountAuthCache values remain unchanged after the operator receives a reset code. This proves the local physical boundary only; the mocked control plane provides no durable remote reset-state readback or independent remote write assertion. Keep PARTIAL and open pending an observable remote postimage or a narrower documented scope; execution remains NOT_RUN.
- **Next/resume:** Build controlled fixture/seam; preserve Windows/runtime gate and explicitly limit mock claim.

### 070. `AUX-023.retry_idempotency` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Issue subscriber password reset; admin/admin_subscribers_page_split_01.dart#L440-L479
- **Evidence on record:** test/runtime_audit_t01c_m03_w2_admin_password_reset_auth_boundary_test.dart:203; rev e59199a15e819720f1f6d18532a3c05e546bb4e6; sha256 65d3129cea4879305872877e162451c6fb895cc348b332f9f2db59058a70552c; selector M03 replayed subscriber password reset sends two requests without replay identity
- **Evidence/blocker:** The unrun witness submits the identical password-reset request twice, observes two POSTs with no idempotency key, and receives distinct reset codes. This is evidence that a replay may create a second recovery operation, not proof of idempotent server behavior. Keep PARTIAL and open pending a stable replay identity or a backend deduplication contract; execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 071. `AUX-023.failure_atomicity` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Issue subscriber password reset; admin/admin_subscribers_page_split_01.dart#L440-L479
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Inject failure at a relevant commit stage and compare the durable, application-visible and queue effects within the affected transaction.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 072. `AUX-024.cross_module` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Automatic LAN synchronization; core/sync_unified/unified_auto_sync_controller.dart#L373-L402
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Drive the initiating operation and assert the named receiving module, ledger, inventory, artifact or consumer outcome.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 073. `AUX-025.invalid_boundary` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatic Direct synchronization; core/sync_unified/unified_auto_sync_controller.dart#L408-L425
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Drive a meaningful invalid or threshold input and assert the defined outcome and relevant invariants.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 074. `AUX-025.physical_reads_writes` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatic Direct synchronization; core/sync_unified/unified_auto_sync_controller.dart#L408-L425
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Read the exact persisted state or output artifact through an independent observer.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 075. `AUX-025.cross_module` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatic Direct synchronization; core/sync_unified/unified_auto_sync_controller.dart#L408-L425
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Drive the initiating operation and assert the named receiving module, ledger, inventory, artifact or consumer outcome.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 076. `AUX-025.retry_idempotency` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatic Direct synchronization; core/sync_unified/unified_auto_sync_controller.dart#L408-L425
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Replay the same intent with stable identity or a supported replay model and check resulting cardinality and side effects.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 077. `AUX-025.concurrency` — PARTIAL

- **Routing:** `TEST_ONLY`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatic Direct synchronization; core/sync_unified/unified_auto_sync_controller.dart#L408-L425
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_auto_direct_sync_concurrency_test.dart:15; rev 8a4f0f83fe0951adad46d05f9a8ced191125105a; sha256 4e05944532fc921f5d4c0159d8aaa71c4ff122230a378a4d069c23d491ce1686; selector overlapping automatic Direct starts share one in-flight client bootstrap
- **Evidence/blocker:** The unrun witness holds the ICE bootstrap request and overlaps a second start on the same controller, then observes only one request before releasing an injected failure. This supports the controller's in-flight bootstrap guard but does not establish concurrent push/pull behavior after a peer session or durable state invariants. Keep PARTIAL and open. Execution remains NOT_RUN.
- **Next/resume:** Write/extend existing test on exact route, verify assertions and source compatibility; if contradiction escalate as defect.

### 078. `AUX-025.failure_atomicity` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatic Direct synchronization; core/sync_unified/unified_auto_sync_controller.dart#L408-L425
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_auto_direct_sync_failure_atomicity_test.dart:18; rev 44636d9bd8535321d512356c0b54ac46043fffc2; sha256 f328816d13136700fe61f347bc7d624ab88d54ce0a448e8fbfcb0fd70d6f7c32; selector automatic Direct sync keeps its local queue preimage when ICE setup fails
- **Evidence/blocker:** The unrun witness injects an HTTP 500 during ICE configuration bootstrap and compares the application-visible product collection and serialized sync queue with their preimages. Static inspection shows the failure occurs before peer connection or a remote sync commit; the candidate does not independently reopen durable storage or exercise failures after push/pull begins. It establishes one scoped pre-commit boundary only, so keep PARTIAL and open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 079. `AUX-025.sync` — PARTIAL

- **Routing:** `TEST_ONLY`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatic Direct synchronization; core/sync_unified/unified_auto_sync_controller.dart#L408-L425
- **Evidence on record:** test/runtime_audit_direct_host_push_acceptance_test.dart:14; rev 02dd604e4632d1fa5494a4e6fcbcf95d7eb0c449; sha256 489d0864c0102ec8c65c767ec0d0af805ae67dc4d097df53a54c6770e472a1f6; selector Direct Host acknowledges an applied Client product command (R41)
- **Evidence/blocker:** The unrun Direct Host endpoint witness asserts the serialized direct_client_push payload, accepted ack ID, updated Host product, and authoritative synced change. It invokes DirectHostSyncEndpoint directly and does not reach it through the automatic Direct controller and live Client peer session. Keep PARTIAL and open for the controller-to-peer synchronization path. Execution remains NOT_RUN.
- **Next/resume:** Write/extend existing test on exact route, verify assertions and source compatibility; if contradiction escalate as defect.

### 080. `AUX-026.cross_module` — PARTIAL

- **Routing:** `TEST_ONLY`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatic local backup due check after login; app_split_01.dart#L143-L155
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_local_auto_backup_physical_test.dart:14; rev b4c84426ff7a3efc401ee92234a5b75f136eca72; sha256 02ef49e561295169360a75b05f40b9593e0328f4f5f7f0379e3a42fd23316198; selector automatic backup writes an inspectable encrypted archive to disk
- **Evidence/blocker:** The unrun test reads back an encrypted local archive and manifest from the reason:auto worker path. It covers the filesystem artifact handoff but directly invokes createBackupNow rather than the indexed after-login due wrapper. Keep PARTIAL and open until that parent trigger path is established. Execution remains NOT_RUN.
- **Next/resume:** Write/extend existing test on exact route, verify assertions and source compatibility; if contradiction escalate as defect.

### 081. `AUX-026.concurrency` — PARTIAL

- **Routing:** `TEST_ONLY`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatic local backup due check after login; app_split_01.dart#L143-L155
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_local_auto_backup_concurrency_test.dart:11; rev e6b9b96a37f8c1bb819ce66dea5e135fa85142c0; sha256 981a6eed712a69d73933b994b3fa587f66969c2546b4fae4fa29f97b29f8f6f0; selector overlapping local automatic backups reject the second writer
- **Evidence/blocker:** The unrun witness overlaps two createBackupNow reason:auto calls, expects the second writer to fail, and checks that the first artifact exists with one output in its directory. It covers the worker active-run guard but bypasses runDueBackup's automatic due-check wrapper. Keep PARTIAL and open. Execution remains NOT_RUN.
- **Next/resume:** Write/extend existing test on exact route, verify assertions and source compatibility; if contradiction escalate as defect.

### 082. `AUX-026.failure_atomicity` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatic local backup due check after login; app_split_01.dart#L143-L155
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_local_auto_backup_failure_test.dart:11; rev 95c590363b7ce9f20d720ac447e1e713bb97595e; sha256 671e95450544f4a078f558773a34aa0327e9563cb8e5eb79acffa91e9ee3b440; selector invalid backup root leaves no artifact or success checkpoint
- **Evidence/blocker:** The unrun witness supplies a file where a backup directory is required, expects a filesystem failure, and verifies the blocker file and prior success checkpoint remain unchanged with no Daily artifact directory. It covers a pre-creation failure only and does not inject a write failure after archive creation begins. Keep PARTIAL and open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 083. `AUX-027.normal` — BLOCKED

- **Routing:** `ENVIRONMENT`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatic Google Drive backup due check after login; app_split_01.dart#L156-L166
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_google_drive_backup_physical_test.dart:12; rev 03b6706628bd8e0eaa0082b63cfd886661337e59; sha256 4ff31560dd8f0bc4bf5d50fab354a222989719b3db70f0b6cf67c2c5ee75cf63; selector manual Google Drive backup uploads an archive and records success
- **Evidence/blocker:** AUX-027 is the automatic post-login due-check path, but runDueBackup reads DateTime.now directly and gates on the fixed local 02:15 threshold, with no injectable clock; the startup route calls this method before test control can reach the due branch. The worker manual createBackupNow witness covers the shared upload service and is credited for AUX-027.physical_reads_writes, not for automatic successful scheduling. A deterministic normal due-path witness needs a clock seam or controlled wall-clock boundary, blocked by the no-app-code-change constraint; execution remains NOT_RUN.
- **Next/resume:** Build controlled fixture/seam; preserve Windows/runtime gate and explicitly limit mock claim.

### 084. `AUX-027.cross_module` — PARTIAL

- **Routing:** `TEST_ONLY`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatic Google Drive backup due check after login; app_split_01.dart#L156-L166
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_google_drive_auto_artifacts_test.dart:14; rev 987a67f7088b4178fbd0172dcdaf309fb2370061; sha256 9087646653ac62ef12161e558618fe7b940a3fbe98133f3ed16d6af60380e3f8; selector automatic Google Drive backup sends daily and retention artifacts
- **Evidence/blocker:** The unrun witness invokes createBackupNow with reason auto and checks mocked Google Drive folder creation, three uploaded artifact names, and the success marker. It covers the downstream external artifact handoff, but bypasses the indexed runDueBackup trigger and wall-clock due gate. Keep PARTIAL and open until the actual automatic trigger path is established. Execution remains NOT_RUN.
- **Next/resume:** Write/extend existing test on exact route, verify assertions and source compatibility; if contradiction escalate as defect.

### 085. `AUX-027.retry_idempotency` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatic Google Drive backup due check after login; app_split_01.dart#L156-L166
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_google_drive_auto_retry_test.dart:14; rev 71e0a7702080f7f548be2f431921594e55f49067; sha256 e13c87a80a582a861cacc283b6fbb9ea29e499f06896c2765df339fe6c555160; selector automatic Google Drive upload retry leaves one artifact per cadence
- **Evidence/blocker:** The unrun witness injects HTTP 503 on the first upload, verifies no local success checkpoint, replays the auto artifact worker, and checks exactly one successful remote `.vtb` artifact per cadence. It covers a pre-commit rejected upload retry but bypasses runDueBackup's scheduled trigger and does not cover replay after a remote acknowledgement with a failed local checkpoint. Keep PARTIAL and open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 086. `AUX-027.failure_atomicity` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatic Google Drive backup due check after login; app_split_01.dart#L156-L166
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_google_drive_upload_failure_atomicity_test.dart:12; rev 4dfd57a22414a3f9bcc356fbe731aeed3c90fd74; sha256 f55c6fbedd99460cbe571763877d0d284099abc51a0e869868174c6db5970955; selector rejected Google Drive upload preserves the previous success checkpoint
- **Evidence/blocker:** After Drive folder setup succeeds, the mocked multipart upload returns 503. The service fails and sets an error while the previous persisted last-success timestamp remains byte-identical. This covers the shared upload worker's failed completion checkpoint, but does not exercise the automatic due wrapper or remote file state; keep PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 087. `AUX-027.restart` — PARTIAL

- **Routing:** `TEST_ONLY`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatic Google Drive backup due check after login; app_split_01.dart#L156-L166
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_google_drive_auto_restart_test.dart:14; rev fab72e6453e89d17e4c2aa1dc48d1bfb203077d8; sha256 04a6da5f34206b0fe9537a6a726300bd3be15621f42b604c17599274b9a01081; selector automatic Google Drive success checkpoint survives store reopen
- **Evidence/blocker:** The unrun witness invokes createBackupNow with reason auto, observes three uploads and a persisted success marker, then reopens the file-backed SQLite store and checks settings and checkpoint persistence. It bypasses runDueBackup's wall-clock due trigger and does not exercise post-restart scheduling. Keep PARTIAL and open. Execution remains NOT_RUN.
- **Next/resume:** Write/extend existing test on exact route, verify assertions and source compatibility; if contradiction escalate as defect.

### 088. `AUX-032.normal` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Download application update; Settings / shell updater
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Show the indexed operation reaching the expected successful or independently observable result on the owning path.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 089. `AUX-032.invalid_boundary` — PARTIAL

- **Routing:** `ENVIRONMENT`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Download application update; Settings / shell updater
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_update_windows_boundary_test.dart:11; rev 92e2b7ad70f26a31ccccb0568d17803e60610787; sha256 86c4753a999b4a0d3d1a2c636dcbe91bb9447e34c09c6cf04638ccf696e33d0a; selector unsupported platform cannot fetch or download a Windows update
- **Evidence/blocker:** On a non-Windows host, the injected-client updater reports unsupported, returns null from fetchLatest, throws UnsupportedError from downloadUpdate, and makes zero HTTP requests. This proves only the unsupported-platform guard; the supported Windows manifest/download boundary remains open. Execution remains NOT_RUN.
- **Next/resume:** Build controlled fixture/seam; preserve Windows/runtime gate and explicitly limit mock claim.

### 090. `AUX-032.permissions` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Download application update; Settings / shell updater
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Drive the exact action as the relevant restricted actor, prove denial or authorized access, and assert side effects where applicable.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 091. `AUX-032.physical_reads_writes` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Download application update; Settings / shell updater
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Read the exact persisted state or output artifact through an independent observer.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 092. `AUX-032.restart` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Download application update; Settings / shell updater
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Use fresh application/service instances across the relevant durable file reopen and assert identity, state and required side effects.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 093. `AUX-034.cross_module` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Install downloaded update; Settings / shell updater
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Drive the initiating operation and assert the named receiving module, ledger, inventory, artifact or consumer outcome.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 094. `AUX-034.reversal` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Install downloaded update; Settings / shell updater
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Assert compensating values, links to the original operation and preservation of attributable history.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 095. `AUX-035.normal` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Download selected Windows installer release; security/login_gate_page_methods_02.dart#L328
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Show the indexed operation reaching the expected successful or independently observable result on the owning path.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 096. `AUX-035.invalid_boundary` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Download selected Windows installer release; security/login_gate_page_methods_02.dart#L328
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Drive a meaningful invalid or threshold input and assert the defined outcome and relevant invariants.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 097. `AUX-035.permissions` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Download selected Windows installer release; security/login_gate_page_methods_02.dart#L328
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Drive the exact action as the relevant restricted actor, prove denial or authorized access, and assert side effects where applicable.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 098. `AUX-035.physical_reads_writes` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Download selected Windows installer release; security/login_gate_page_methods_02.dart#L328
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Read the exact persisted state or output artifact through an independent observer.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 099. `AUX-035.restart` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Download selected Windows installer release; security/login_gate_page_methods_02.dart#L328
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Use fresh application/service instances across the relevant durable file reopen and assert identity, state and required side effects.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 100. `AUX-040.reversal` — MISSING

- **Routing:** `FUNCTIONAL_DECISION`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Delete old technical logs; maintenance/diagnostics_page.dart#L156-L169
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** M03: selected restore/merge indexed entry, process-local trace persistence, or destructive logs recovery policy must be resolved before assertion.
- **Next/resume:** Implement approved D01–D09 rule if exact source contract permits; resolve remaining implementation specifics without speculative redesign; provide scoped witness.

### 101. `AUX-041.reversal` — MISSING

- **Routing:** `FUNCTIONAL_DECISION`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Clear technical logs; maintenance/diagnostics_page.dart#L171-L183
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** M03: selected restore/merge indexed entry, process-local trace persistence, or destructive logs recovery policy must be resolved before assertion.
- **Next/resume:** Implement approved D01–D09 rule if exact source contract permits; resolve remaining implementation specifics without speculative redesign; provide scoped witness.

### 102. `AUX-042.concurrency` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Verify audit chain integrity; maintenance/diagnostics_page.dart#L185-L207
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Overlap work on the pertinent boundary and assert the outcomes of all relevant operations and durable invariants.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 103. `AUX-042.failure_atomicity` — PARTIAL

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Verify audit chain integrity; maintenance/diagnostics_page.dart#L185-L207
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Inject failure at a relevant commit stage and compare the durable, application-visible and queue effects within the affected transaction.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 104. `AUX-045.permissions` — PARTIAL

- **Routing:** `FUNCTIONAL_DECISION`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Start new assistant conversation; assistant/assistant_chat_page_split_02.dart#L673
- **Evidence on record:** test/runtime_audit_t01c_m03_w2_assistant_new_chat_permission_test.dart:12; rev 6cf503b87910ff0d9bb990a42066c64a02b37949; sha256 a6b84a4ffcf4fa34e095ee10b9c86d5afce4107d8bd16b3e0c2189bb1c6e0553; selector AUX-045.permissions actor without grants can clear a new-chat draft
- **Evidence/blocker:** The unrun UI witness applies an actor with an empty permission set, opens the Assistant route, invokes New Chat, and verifies draft clearing with no conversation or turn rows. This documents the current action path and side-effect boundary, but the owner-approved permission policy for New Chat remains unresolved. Keep PARTIAL and open; execution remains NOT_RUN.
- **Next/resume:** Implement approved D01–D09 rule if exact source contract permits; resolve remaining implementation specifics without speculative redesign; provide scoped witness.

### 105. `AUX-047.retry_idempotency` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Rename saved assistant conversation; assistant/assistant_chat_history_dialog.dart#L100-L110
- **Evidence on record:** test/runtime_audit_t01c_m03_w3_assistant_rename_replay_test.dart:12; rev 07b8667da7f2afcadcb473974550443dcc3bcf75; sha256 f14016b79317e6fc51dd6659f9f9eccd0a4001bb5a0c077568be898868140d00; selector M03 replaying the same history rename updates its timestamp again
- **Evidence/blocker:** The unrun history UI witness applies the same rename twice and independently queries SQLite after each call. The title remains the same but updated_at changes on replay; source assigns a new timestamp on every valid rename and has no replay key. This demonstrates a duplicate write side effect rather than idempotency; keep PARTIAL and open, execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 106. `AUX-050.permissions` — PARTIAL

- **Routing:** `FUNCTIONAL_DECISION`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Export assistant report to Excel; assistant/assistant_chat_page_split_02.dart#L471-L497
- **Evidence on record:** test/runtime_audit_t01c_m03_w2_assistant_export_permission_test.dart:38; rev c908ffc9a24f09d844abeca7565094cbab73eb08; sha256 f40ebf42114c29a9fbe8f888840729a25cc93da00b1d17a3c166eebd99b3ee0d; selector AUX-050.permissions restricted actor can export a saved report
- **Evidence/blocker:** The unrun UI witness sets an active user with no permissions and canViewSales=false, loads that actor's saved sales summary report, opens the actual Assistant export control, invokes the file picker, and checks a nonempty workbook artifact. Static source review finds no permission check in the export callback. This documents a restricted-actor access path, but the owner-approved policy for exporting previously saved assistant reports is unresolved; keep PARTIAL and open. Execution remains NOT_RUN.
- **Next/resume:** Implement approved D01–D09 rule if exact source contract permits; resolve remaining implementation specifics without speculative redesign; provide scoped witness.

### 107. `AUX-051.calculation` — PARTIAL

- **Routing:** `TEST_ONLY`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Export assistant report to PDF; assistant/assistant_chat_page_split_02.dart#L498-L520
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_assistant_pdf_calculation_test.dart:42; rev c23d4d37e2849046fe96f5885d3c5823181187bf; sha256 77ea0f1f1584e02760b9d07f19817aca9f6406415b3336ca19877f7188e889f9; selector assistant PDF export uses the calculated sales summary
- **Evidence/blocker:** The real sales_summary tool computes and independently asserts one invoice and gross USD 36 from a fixture sale; that exact report envelope is then passed through the actual PDF export button and a PDF artifact is saved. The test does not decode the PDF content to prove the exported document contains the calculated values, so keep PARTIAL/open pending an artifact-content assertion. Execution remains NOT_RUN.
- **Next/resume:** Write/extend existing test on exact route, verify assertions and source compatibility; if contradiction escalate as defect.

### 108. `AUX-051.cross_module` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Export assistant report to PDF; assistant/assistant_chat_page_split_02.dart#L498-L520
- **Evidence on record:** test/runtime_audit_w21_assistant_exports_behavior_test.dart:122; rev dc015c3112b3f4bc8c9a7420fe483de9cec566f9; sha256 270392a78bddec8c0d64cd9fa8aa6a321f3a4a7f95554ed4cc23cfac45b572f6; selector PDF report export writes a PDF file to the chosen temp path
- **Evidence/blocker:** The corrected picker lets the production path write the actual PDF, and the filename, requested extension and file framing are observed. A decoded report-to-file content oracle is still needed.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 109. `AUX-056.normal` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatically check for available application update; Shell startup; release build and supported updater
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Show the indexed operation reaching the expected successful or independently observable result on the owning path.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 110. `AUX-056.invalid_boundary` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatically check for available application update; Shell startup; release build and supported updater
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Drive a meaningful invalid or threshold input and assert the defined outcome and relevant invariants.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 111. `AUX-056.physical_reads_writes` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatically check for available application update; Shell startup; release build and supported updater
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Read the exact persisted state or output artifact through an independent observer.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 112. `AUX-056.cross_module` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatically check for available application update; Shell startup; release build and supported updater
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Drive the initiating operation and assert the named receiving module, ledger, inventory, artifact or consumer outcome.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 113. `AUX-056.retry_idempotency` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatically check for available application update; Shell startup; release build and supported updater
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Replay the same intent with stable identity or a supported replay model and check resulting cardinality and side effects.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 114. `AUX-056.concurrency` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatically check for available application update; Shell startup; release build and supported updater
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Overlap work on the pertinent boundary and assert the outcomes of all relevant operations and durable invariants.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 115. `AUX-056.restart` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Automatically check for available application update; Shell startup; release build and supported updater
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Use fresh application/service instances across the relevant durable file reopen and assert identity, state and required side effects.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 116. `AUX-058.concurrency` — PARTIAL

- **Routing:** `TEST_ONLY`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Graceful close: drain writers, prepare storage and close SQLite; Windows close request; active exit guard
- **Evidence on record:** test/runtime_audit_t01c_m03_w3_shutdown_concurrency_test.dart:12; rev 3a2f9ed994234d3a57dcc7609371db95c5bbd91f; sha256 745f2fc6b95991a353f58edfe687036a861363b52284af7f27409ae41b424985; selector M03 overlapping graceful database shutdowns preserve committed data
- **Evidence/blocker:** Two overlapping SqliteMigrationManager.shutdown calls both complete without error, reset the manager state, and preserve an independently queried committed row across a file-backed database reopen. This covers the storage close helper but not the Windows close-request entrypoint or active app exit guard; keep PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Write/extend existing test on exact route, verify assertions and source compatibility; if contradiction escalate as defect.

### 117. `AUX-058.failure_atomicity` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Graceful close: drain writers, prepare storage and close SQLite; Windows close request; active exit guard
- **Evidence on record:** test/runtime_audit_w18_shutdown_checkpoint_failure_behavior_test.dart:12; rev dc015c3112b3f4bc8c9a7420fe483de9cec566f9; sha256 2311506ab4b86614787430aebe22352e6bc569b9a360abc4d0ba31e19f6846c9; selector busy shutdown checkpoint closes safely and preserves committed WAL data
- **Evidence/blocker:** Inject failure at a relevant commit stage and compare the durable, application-visible and queue effects within the affected transaction.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 118. `AUX-067.failure_atomicity` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Automatically restart Direct Host listener; Listener startup fails/stops; Host remains active, no stop requested or restart already scheduled. Restart listener rather than replay business mutation.
- **Evidence on record:** test/runtime_audit_t01c_m03_w2_direct_host_failure_atomicity_test.dart:15; rev 9bd517ea7c95ddd24baca8f6ab269bb2cc1ab9dc; sha256 346ca061ca1bbf68aac9c88b07ad7eb02ed7ceda6fe271ad0db11a782f76d82e; selector M03 failed Host listener start retries without changing business state
- **Evidence/blocker:** The first ICE-config request returns 500, then the adapter scheduled retry gets the optional 404 response and establishes one listener. Exact durable products, queue count, Host identity, and Host role match the preimage after recovery. The test does not capture state immediately between failure and retry or remote peer state; keep PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 119. `AUX-067.sync` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Automatically restart Direct Host listener; Listener startup fails/stops; Host remains active, no stop requested or restart already scheduled. Restart listener rather than replay business mutation.
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Assert the exact event payload, serialized section, receiving application state or ACK required by this operation’s indexed contract.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 120. `AUX-069.cross_module` — PARTIAL

- **Routing:** `TEST_ONLY`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Roll back provisional Direct pairing identity/settings on failed initial snapshot or exception, only after successful provisional claim; distinct recovery outcome, not another m… (full delta linked)
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_direct_setup_success_flow_test.dart:17; rev d58ac9e5b72d1d0958a69d076ed99d7d1f6ef45e; sha256 abf4b34acb40115c937402efe8e53096051789e1c8b4b5dfef1e7f779cb1d632; selector Sync Setup completes a successful Direct pairing and snapshot
- **Evidence/blocker:** The unrun success-flow witness drives the actual Sync Setup route through claim, manifest/chunk relay, Client identity, and Direct settings. The snapshot is generated from the same fixture, so it does not establish a distinct Host business-data postimage at the receiving Client. This covers part of the cross-module path only; keep PARTIAL and open. Execution remains NOT_RUN.
- **Next/resume:** Write/extend existing test on exact route, verify assertions and source compatibility; if contradiction escalate as defect.

### 121. `AUX-069.concurrency` — PARTIAL

- **Routing:** `TEST_ONLY`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Roll back provisional Direct pairing identity/settings on failed initial snapshot or exception, only after successful provisional claim; distinct recovery outcome, not another m… (full delta linked)
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_direct_setup_claim_concurrency_test.dart:19; rev fc65d6609fe38c544c4069aeefb7ead20aaa1577; sha256 ba995549c48ea217284d54fb23b4951a8b051a68699f64049871fc3d7a629033; selector overlapping Direct Setup taps issue only one pending claim
- **Evidence/blocker:** The unrun witness holds the first claim response, overlaps a second Connect tap, and checks that the busy UI disables the action and only one claim request reaches the control plane. It then injects HTTP 400 before any claim succeeds. This proves pre-claim UI exclusion, not concurrent post-claim snapshot rollback or server claim serialization. Keep PARTIAL and open. Execution remains NOT_RUN.
- **Next/resume:** Write/extend existing test on exact route, verify assertions and source compatibility; if contradiction escalate as defect.

### 122. `AUX-069.failure_atomicity` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Roll back provisional Direct pairing identity/settings on failed initial snapshot or exception, only after successful provisional claim; distinct recovery outcome, not another m… (full delta linked)
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_direct_pairing_provisional_rollback_test.dart:17; rev 44d1bccdbeb6959f7a92279ab913fe0e8bb895d8; sha256 7b7e2c468d6112f53769630a0a96c46288442a76eae7b7b9bae8cf5cf3e9de32; selector failed post-claim Direct snapshot restores provisional identity and settings
- **Evidence/blocker:** The actual SyncSetupPage Direct claim succeeds and a first unified snapshot succeeds, then an injected later snapshot-manifest failure triggers rollback. The test confirms the full in-memory pre-claim identity and prior Direct peer/setup settings return, but does not independently read durable identity or compensate the already successful remote claim; keep PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 123. `AUX-070.cross_module` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Attempt host snapshot publication/pending push after backup import, only Host + Direct enabled + configured; best-effort, logs failure; this is an embedded restore-specific trig… (full delta linked)
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Drive the initiating operation and assert the named receiving module, ledger, inventory, artifact or consumer outcome.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 124. `AUX-070.retry_idempotency` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Attempt host snapshot publication/pending push after backup import, only Host + Direct enabled + configured; best-effort, logs failure; this is an embedded restore-specific trig… (full delta linked)
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Replay the same intent with stable identity or a supported replay model and check resulting cardinality and side effects.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 125. `AUX-070.concurrency` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Attempt host snapshot publication/pending push after backup import, only Host + Direct enabled + configured; best-effort, logs failure; this is an embedded restore-specific trig… (full delta linked)
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Overlap work on the pertinent boundary and assert the outcomes of all relevant operations and durable invariants.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 126. `AUX-075.cross_module` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Attempt repair of legacy Direct device-to-Host links when advanced sync monitoring initializes/refreshes: Host + configured control plane + trusted locally paired/registered non… (full delta linked)
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Drive the initiating operation and assert the named receiving module, ledger, inventory, artifact or consumer outcome.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 127. `AUX-075.retry_idempotency` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Attempt repair of legacy Direct device-to-Host links when advanced sync monitoring initializes/refreshes: Host + configured control plane + trusted locally paired/registered non… (full delta linked)
- **Evidence on record:** test/runtime_audit_t01c_m03_w3_direct_repair_retry_identity_test.dart:13; rev 86691f365df7ad3b6a801bdcab0279c7263af32d; sha256 4324aa041f8dd0df252355124de766eac214036fd60582838225459aeef9d28c; selector M03 replayed Direct legacy-link repair sends the same client IDs
- **Evidence/blocker:** The Host-side repair service receives the same stable linked-client intent twice and the MockClient captures two identical POST bodies, proving the client re-dispatches the replay. Receiver dedupe, persisted remote cardinality, and the owning Settings page repair/relist route are not observed; keep PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 128. `AUX-075.concurrency` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Attempt repair of legacy Direct device-to-Host links when advanced sync monitoring initializes/refreshes: Host + configured control plane + trusted locally paired/registered non… (full delta linked)
- **Evidence on record:** test/runtime_audit_t01c_m03_w3_direct_repair_retry_identity_test.dart:13; rev a8238629e7dee88ea9ffe0dabb82df91b2114ca6; sha256 10106f66d9524633e4bebd6e2025718f39e3aaf33e7008a7af218f30926a00a8; selector M03 overlapping Direct legacy-link repairs preserve both requests
- **Evidence/blocker:** Two Host-side repair calls are gated until both POST requests reach the MockClient. Both distinct client IDs and the same Host ID are present in the request bodies and both mocked responses return success. Receiver-side concurrent semantics and durable registry effects are not observed; keep PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 129. `AUX-075.failure_atomicity` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Attempt repair of legacy Direct device-to-Host links when advanced sync monitoring initializes/refreshes: Host + configured control plane + trusted locally paired/registered non… (full delta linked)
- **Evidence on record:** test/runtime_audit_t01c_m03_w3_direct_repair_retry_identity_test.dart:14; rev a865a13c9f4600fe81f33eebb0267b25efc5d9b6; sha256 c2cb582d1e5f091661f11a20449a53827c8cea91f6c9262b799e6d725920dbe7; selector M03 failed Direct legacy-link repair leaves local SQLite unchanged
- **Evidence/blocker:** The Host-side repair POST receives a mocked 503 and returns failure; an independent ordered query of all local_key_values key/value rows is identical before and after the operation. This proves no local SQLite mutation on the failed service response, but cannot establish remote atomicity or partial server repair state; keep PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 130. `AUX-076.permissions` — PARTIAL

- **Routing:** `FUNCTIONAL_DECISION`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Adopt and refresh Direct device registry locally during monitoring: Host only, existing registered non-revoked clients refresh names/last-seen; new clients adopted only if expli… (full delta linked)
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_direct_monitoring_permissions_test.dart:18; rev b9c9644408dd7712331d520d4d7b3ba883df67aa; sha256 8880309cfd998d0fdb4699d96ab07263080d3cd1a5e7b2371eba5172d101c6f2; selector view-only Host monitoring still performs automatic registry adoption
- **Evidence/blocker:** A Host with syncView and no syncManage mounts monitoring; the actual section automatically requests Direct devices and adopts a linked client into durable registry state. This proves a view-only remote read and local write path that has no syncManage check; it is a documented permission boundary gap, not proof of the intended authorization gate. Execution remains NOT_RUN.
- **Next/resume:** Implement approved D01–D09 rule if exact source contract permits; resolve remaining implementation specifics without speculative redesign; provide scoped witness.

### 131. `AUX-076.failure_atomicity` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Adopt and refresh Direct device registry locally during monitoring: Host only, existing registered non-revoked clients refresh names/last-seen; new clients adopted only if expli… (full delta linked)
- **Evidence on record:** test/runtime_audit_t01c_m03_w1_direct_monitoring_failure_atomicity_test.dart:15; rev d3b75c54d5858c79e827b0844f33c0dbfc636218; sha256 e06d71436c8879b9612ae4f39c47fa440b33a88f8cfa1955e0c37cf072581404; selector failed local Direct registry adoption leaves no partial row
- **Evidence/blocker:** The monitoring section performs the Direct read, then an SQLite abort trigger rejects the local LAN registry settings write; a fresh read shows no registry setting/row was partially persisted. The remote source state and successful adoption after recovery are not asserted, so failure atomicity remains PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 132. `AUX-076.sync` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W1`; execution `NOT_RUN`.
- **Requirement:** Adopt and refresh Direct device registry locally during monitoring: Host only, existing registered non-revoked clients refresh names/last-seen; new clients adopted only if expli… (full delta linked)
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Assert the exact event payload, serialized section, receiving application state or ACK required by this operation’s indexed contract.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 133. `AUX-077.permissions` — PARTIAL

- **Routing:** `FUNCTIONAL_DECISION`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Pairing-code expiry/consumption monitoring while settings mounted: timer every second, Direct status polling at least five seconds apart while code valid; consumed Direct code t… (full delta linked)
- **Evidence on record:** test/runtime_audit_t01c_m03_w2_pairing_code_view_permission_test.dart:14; rev 3b8ad8956694191ecb3c33e00cb7b642ffa651d6; sha256 786d6df218dfb9e22c14fb5b8c8c851f1f0eaf3acbddccbd6a9b4ec24c2fa1ae; selector AUX-077.permissions sync-view actor can reveal the Direct pairing code
- **Evidence/blocker:** The unrun Settings Sync witness applies settingsView and syncView without syncManage, seeds a live persisted Direct pairing code, opens the actual Sync settings route, and shows the code in the UI while the stored value remains unchanged. This documents a restricted-actor access path, but the owner-approved authorization rule for revealing a live pairing code is unresolved; keep PARTIAL and open. Execution remains NOT_RUN.
- **Next/resume:** Implement approved D01–D09 rule if exact source contract permits; resolve remaining implementation specifics without speculative redesign; provide scoped witness.

### 134. `AUX-077.cross_module` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Pairing-code expiry/consumption monitoring while settings mounted: timer every second, Direct status polling at least five seconds apart while code valid; consumed Direct code t… (full delta linked)
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Drive the initiating operation and assert the named receiving module, ledger, inventory, artifact or consumer outcome.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 135. `AUX-077.concurrency` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Pairing-code expiry/consumption monitoring while settings mounted: timer every second, Direct status polling at least five seconds apart while code valid; consumed Direct code t… (full delta linked)
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Overlap work on the pertinent boundary and assert the outcomes of all relevant operations and durable invariants.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 136. `AUX-077.failure_atomicity` — MISSING

- **Routing:** `SOURCE_TRACE`; triage lane `M03-W2`; execution `NOT_RUN`.
- **Requirement:** Pairing-code expiry/consumption monitoring while settings mounted: timer every second, Direct status polling at least five seconds apart while code valid; consumed Direct code t… (full delta linked)
- **Evidence on record:** No pinned witness path, revision, selector, or source hash is recorded in the selected requirement/R9 row.
- **Evidence/blocker:** Inject failure at a relevant commit stage and compare the durable, application-visible and queue effects within the affected transaction.
- **Next/resume:** Trace indexed source and existing historical candidates, create targeted witness if compatible; escalate only evidenced defects or policy decisions.

### 137. `AUX-078.retry_idempotency` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Refresh Direct subscription entitlement at sync settings entry: account session refresh when cached token present, cache successful response; fallback to server entitlement chec… (full delta linked)
- **Evidence on record:** test/runtime_audit_t01c_m03_w3_direct_entitlement_cache_test.dart:133; rev 76ca8eea02c43fcc58fae421f38c060946394e9c; sha256 9903adcefc9d9de619f79f913ca529a5de4598f6b3f20ea1a148dec2a149b0ee; selector M03 successful Direct entitlement refresh persists account cache result
- **Evidence/blocker:** The same stable refresh token is sent in two identical /api/auth/session POSTs; both controlled success results are decoded and cached, leaving the same account token and Direct entitlement. Server-side token rotation/dedupe and the Settings-page retry are unobserved, so keep PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 138. `AUX-078.concurrency` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Refresh Direct subscription entitlement at sync settings entry: account session refresh when cached token present, cache successful response; fallback to server entitlement chec… (full delta linked)
- **Evidence on record:** test/runtime_audit_t01c_m03_w3_direct_entitlement_cache_test.dart:14; rev 9e78cab5dd479d7e7765a30a4eaa3968c2663d85; sha256 9dac3ddb2711da2d4029d2335e943604ceda1c1366e2e037eff3cce33dc0b33a; selector M03 overlapping Direct entitlement refreshes persist one coherent cache
- **Evidence/blocker:** Two overlapping Direct entitlement refreshes send the same service request, receive the controlled token/entitlement response, and concurrently write the cache. An independent SQLite query confirms one persisted account_auth_cache_v1 row with Direct enabled and the refreshed token. The Settings-page overlapping route and remote token-rotation behavior remain unobserved; keep PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

### 139. `AUX-078.failure_atomicity` — PARTIAL

- **Routing:** `EVIDENCE_REVIEW`; triage lane `M03-W3`; execution `NOT_RUN`.
- **Requirement:** Refresh Direct subscription entitlement at sync settings entry: account session refresh when cached token present, cache successful response; fallback to server entitlement chec… (full delta linked)
- **Evidence on record:** test/runtime_audit_t01c_m03_w3_direct_entitlement_cache_test.dart:73; rev 9e03e91839315af48ad1a4006e2338f38f9f2515; sha256 810af289033d4dde9505a32aadc26193a50dcf19acc7492ba2dc4b2142f5f582; selector M03 failed Direct entitlement refresh preserves cached session state
- **Evidence/blocker:** A Direct entitlement refresh receives a mocked 503 and returns failure; the guarded cacheOnlineResult branch does not run, and an independent read shows byte-identical account_auth_cache_v1 JSON plus unchanged loaded account token and entitlement. This proves local cache preservation only; remote endpoint atomicity and the Settings fallback path remain unknown, so keep PARTIAL/open. Execution remains NOT_RUN.
- **Next/resume:** Fetch immutable witness and verify SHA/selector/semantic scope; repair reference or extend test; escalate source/contract blocker.

## Applicability and safety boundaries

- The register’s requirement descriptions and exact routing source remain the authority for whether Host, Client, Local, LAN, or Direct applies. Do not infer support for an inapplicable mode from a fixture for another mode.
- For recovery and sync assertions, static declarations must distinguish in-memory state, durable SQLite state, queue/outbox state, ACK/cursor state, and state after a fresh-process/store reload. A declared test is not proof of any result while `NOT_RUN`.
- Settings/service tests that require Google Drive, provider credentials, real HTTP services, Windows installation, or other external state remain environment-limited as stated by their route. Do not replace these with production access.
- Central defect cases are not fixed here. Their current implementation ownership remains with the central architect.

## Resume point

1. Begin from this branch HEAD and re-read the 139 requirement entries below alongside `requirements.csv`, `gap-triage.csv`, and R9. Do not resume any prior worker.
2. Start with the 62 source-trace and 34 evidence-review entries that have existing pinned candidates; inspect source/test declarations statically and update only this delivery report. Then handle test-only and environment cases by their recorded routes. Resolve decision cases only from already-approved contracts.
3. Treat the three R9-only defect rows as central-owned until the central architect revises the routing record. Keep the other 26 gap-triage defects out of this scope.
4. If source review identifies a new implementation defect, document the exact source path, failure boundary, and affected persisted/visible state here; route it to the central architect without changing application code.
5. Keep every test result `NOT_RUN`. Final acceptance and any canonical ledger mutation belong to the central reviewer.

**Round 3 result:** 0 requirements promoted by this report; 139 individually dispositioned below; 136 within M03 architect evidence scope and 3 deferred to central defect ownership. All 139 remain at their recorded ledger statuses pending central review.

## Batch 2 — final static reconciliation

- Delivery inventory was cross-checked against the three supplied CSVs by exact `requirement_id`; the selected scope has 139 unique keys and no key missing from `requirements.csv` or the M03 R9 routing rows.
- Status totals remain 113 `PARTIAL`, 20 `MISSING`, and 6 `BLOCKED` within the 139-key scope. No canonical status, reason, or witness field was edited.
- `gap-triage.csv` and R9 classification disagreement is preserved as an explicit central-routing hold for the three listed keys; no defect repair is attempted in this branch.
- Source/test paths and hashes in this report are inherited evidence references from the supplied ledger. They were not executed. The branch carries documentation only.
- Resume at the 139 entries above, starting with exact pinned-source verification and static test-declaration review. A later central reviewer must decide whether any requirement can move status; the current delivery makes no acceptance claim.
