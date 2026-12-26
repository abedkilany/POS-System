# M03-W3 T01c Production Round 27 — grouped TEST_ONLY review

## Scope and disposition

Reviewed the seven assigned rows against the pinned central ownership snapshot `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`: `AUX-022.permissions`, `AUX-022.physical_reads_writes`, `AUX-031.normal`, `AUX-031.invalid_boundary`, `AUX-058.concurrency`, `AUX-078.normal`, and `AUX-078.physical_reads_writes`. All seven are currently `PARTIAL / TEST_ONLY`. Proposals retain that status/category; no central ledger change or acceptance is claimed. Per-key evidence, source paths/lines, fingerprints, and remaining scope are in the seven `triage-*.md` records.

## Shared Settings entry candidate

Added `test/runtime_audit_t01c_m03_w3_settings_update_and_entitlement_entry_test.dart`, lines 15-171, full-file SHA-256 `2222ad85fb8d66411978a5cbba2d20a06cb632c9eadb982818dac04ce7c321`.

- For `AUX-031.normal` and `.invalid_boundary`, it mounts Settings, opens About, invokes the Check for updates button, and supplies a complete manifest followed by a 200 manifest missing Windows installer fields. It asserts the positive candidate state and that the incomplete boundary does not create a latest update or installer path. This is Windows-gated because the indexed update service is platform-supported only on Windows. It exercises the current UI action and fetch path that W22's manifest-only tests did not.
- For `AUX-078.normal` and `.physical_reads_writes`, it mounts Settings, opens Sync, and lets the actual card refresh a cached account session through a controlled HTTP client. It checks one refresh request, the positive Direct entitlement in the UI-backed flow, the independent SQLite cache JSON readback (including absence of tokens), and secure account/refresh token readback. It covers the positive account-session branch only; fallback entitlement and failure policy remain open.

Both are worker-authored, uncompiled, and unexecuted candidates. Execution remains `NOT_RUN`; there are no runtime claims.

## Reused witnesses and blockers

- `AUX-022.permissions`: the existing service test maps a mocked 403, but cannot establish authorization at the external admin endpoint. A repository-local restricted actor does not control server policy. Keep partial and open for a backend-owned authorization witness.
- `AUX-022.physical_reads_writes`: the existing Settings delete witness independently proves the client SQLite admin-cache row is unchanged after the mocked delete. The remote subscriber/account tables are not available for direct readback here. Keep partial and open for receiver-owned persistence evidence.
- `AUX-058.concurrency`: the existing file-backed manager witness proves overlapping shutdown-helper behavior and committed-row preservation. It does not reach the indexed Windows native close callback or active app exit guard. No new candidate is claimed for those edges.

No tests, analyzers, builds, app, browser, Actions, external service, or production data were run or contacted.

## Scope counts

W3 proposal totals remain 42 `PARTIAL`, 4 `MISSING`, 6 `BLOCKED`; categories remain 18 `UNRESOLVED`, 17 `TEST_ONLY`, 8 `IMPLEMENTATION_DEFECT`, 7 `ENVIRONMENT`, and 2 `FUNCTIONAL_DECISION`. This batch retains all seven `PARTIAL / TEST_ONLY` and changes no totals.
