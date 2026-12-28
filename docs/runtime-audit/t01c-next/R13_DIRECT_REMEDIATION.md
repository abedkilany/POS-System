# R13 direct defect remediation — 2026-12-28

Base: a1966feb14e83d9cbf2481fabdd6f1741fb1ca0d. This is implementation, not an acceptance promotion. All tests NOT_RUN. No Actions, analyzer, build, app, PR, or main merge.

| Requirement axis | Source correction | Candidate witness / remaining limitation |
|---|---|---|
| EXP-001.failure_atomicity | Native SQLite draft row, audit hash chain and sync event/queue in same transaction, cache published after commit. | runtime_audit_r13_exp001_draft_atomicity_test.dart; late outbox failure; exact widget and alternate storage paths remain open. |
| EXP-001.retry_idempotency | Same entity and unchanged draft fields are no-op, no duplicate event; distinct entity or changed current draft remains valid. | Same test; no durable request receipt across intervening edits, restart and actual UI route remain open. |
| RPT-004.invalid_boundary | Cash-flow service rejects reversed date range before reads. | runtime_audit_tax_cash_flow_reports_test.dart, ordered range and journal count; UI confirmation remains open. |
| RPT-017.invalid_boundary | General ledger service rejects reversed date range; existing UI date-range picker already orders dates. | Same test; exact widget route remains open. |
| AUX-032.invalid_boundary | Invalid/incomplete manifest raises error rather than up-to-date. Settings uses authoritative check status; valid older releases clear stale state. | runtime_audit_r12_a06_w1_aux032_invalid_manifest_test.dart (Windows). |
| AUX-032.permissions | Settings update card/actions require settings.manage. | Same test, settings.view-only actor; native startup/update policy unchanged. |
| SYS-029.concurrency | Serialize settings reads, saves, disconnect and credential refresh publication; preserve current settings on refresh. | runtime_audit_r13_drive_settings_atomicity_test.dart; provider upload/account/folder identity still open. |
| SYS-029.failure_atomicity | Secure write/delete failures propagate, scalar mirrors commit together, rollback only to secure storage, durable fail-closed recovery marker. | Same test, late scalar failure; native platform rollback/crash tests still needed. |
| SYS-031.failure_atomicity | Disconnect uses same transactional/recovery boundary; explicit local credential reset after ambiguous state. | Same test, secure delete failure and scalar failure. Remote revocation and live provider reconciliation not claimed. |

Scope choices: existing expense compatibility fallback retained; no generalized request-ID infrastructure or accounting reversal invented. Update card uses existing settings management permission for operator action. Drive recovery explicitly disconnects local credentials and needs reauthorization; no legacy plaintext restoration and no live provider access. Interrupted secure/scalar commit is not globally atomic across stores; recovery marker prevents use of mixed local state. Static source review only; tests and compilation unverified.

Official count unchanged: 3,066/3,428 accepted, 362 open. These nine previously-open axes have bounded source repairs and unexecuted candidates; they are not nine confirmed acceptance promotions. The R12 central register continues to track all other open axes. Next implementation targets: durable request receipts, bulk pricing/movement atomicity, selected restore and actual LAN receiver, scoped Drive upload reconciliation and remaining evidence.
