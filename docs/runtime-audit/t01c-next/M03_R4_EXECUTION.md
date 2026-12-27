# M03 R4 Execution Checkpoint

**Protocol:** R10 at `ca70c8a96c23209604fcbdfbe91495d8e868286a`
**Branch:** `audit/t01c/next/arch-m03-r4`
**Base:** `audit/t01c/next/architect-delivery` at `ca70c8a96c23209604fcbdfbe91495d8e868286a`

R10 prohibits running tests, Analyzer, Build, app, or Actions. This checkpoint records source/test declarations only; every execution remains `NOT_RUN`, no requirement is claimed accepted, and the central ledger is unchanged. Application source was not edited.

## Batch 1 — first five IDs

### 1. `AUX-002.failure_atomicity` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w2_update_failure_preserves_previous_test.dart`; selector: AUX-002 failed newer download preserves the prior installer record
- **Source revision:** `5f354fab00ae0865664ef7992747494ecfcec0ba`; candidate SHA-256: `2b37477cf73914ee81acadc46aa0cb32fc4d82b86b7be4ad3de72f0940c771c3`.
- **Review note:** Extended after static comparison with the current updater cleanup transaction: a valid HTTP body with a short declared target size fails after attempt-directory creation; the candidate checks no attempt directory survives, the older installer bytes/path remain, and the failed release has no registered path.

### 2. `AUX-021.restart` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_admin_subscriber_edit_behavior_test.dart`; selector: admin subscriber edit sends the scoped update and reloads it
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; candidate SHA-256: `c7d3b9908332e242a4e2a94487aa0668b7a1acd6c25c9d458937051defb96c3d`.
- **Review note:** The witness disposes and recreates AdminSubscribersPage and observes the mock API return the updated value. It does not reopen a fresh application process, service, or durable control-plane state. This supports only widget recreation/readback, not the required restart persistence contract. Keep PARTIAL and open; execution remains NOT_RUN.

### 3. `AUX-022.permissions` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w3_admin_subscriber_delete_boundary_test.dart`; selector: M03 subscriber delete returns the endpoint permission denial
- **Source revision:** `874d70dc90f496892a16a8bd68a1812c8f0bbdba`; candidate SHA-256: `465c921da454a28e7aca785fcdce1d4f735c8ba8120ec875c3c3ffc6ff183445`.
- **Review note:** The service forwards the supplied token and returns the mocked endpoint 403 with its message, which characterizes error mapping. It does not create an authenticated restricted actor or prove the endpoint role gate, so authorization remains PARTIAL/open. Execution remains NOT_RUN.

### 4. `AUX-022.physical_reads_writes` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w3_admin_subscriber_delete_physical_reads_test.dart`; selector: M03 subscriber deletion leaves the persisted local admin cache unchanged
- **Source revision:** `874d70dc90f496892a16a8bd68a1812c8f0bbdba`; candidate SHA-256: `629882a885e9bae8853fe2420f1bbf516b88f1cb2acf44394fac9c5bd81a5b9c`.
- **Review note:** The unrun widget witness confirms a DELETE at a mock receiver, then independently queries SQLite and compares the exact persisted AccountAuthCache row before and after. This establishes the client's local cache no-mutation boundary, but the receiving server storage is mocked and not independently read. Keep PARTIAL and open. Execution remains NOT_RUN.

### 5. `AUX-022.restart` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w2_admin_subscriber_delete_restart_test.dart`; selector: M03 confirmed subscriber deletion remains absent after page remount
- **Source revision:** `5f354fab00ae0865664ef7992747494ecfcec0ba`; candidate SHA-256: `5bf4ebc5a359b6582801447a5b49a5520c24d169cf8e3dc1b6876dabbe07551f`.
- **Review note:** The unrun UI witness confirms a server-backed subscriber deletion and remounts the Admin Subscribers page, which issues a fresh GET and shows the subscriber remains absent. This establishes receiver state across a page remount but not a fresh application/service process or local durable-store reopen. Keep PARTIAL and open. Execution remains NOT_RUN.

## Resume point

Batch 1 still has IDs 6–20. The next key is `AUX-025.concurrency`; continue in R10 assignment order, recording a precise source or environment boundary for any item that cannot be strengthened and then move to the next ID. Commit each 5–10 ID slice and keep the ledger and application source unchanged.
