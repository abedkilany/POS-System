# M03 W1 production round 53 — functional decisions

- Requested model / effort: `gpt-6-luna / high`.
- Runtime model / effort: worker assignment is `gpt-6-luna / high`; environment introspection is unavailable.
- Execution state: `NOT_RUN`. No tests, analyzer, build, app, or Actions command was run.
- Ownership: `M03-W1`; current central ownership ledger `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- The questions below record owner decisions. Both current central statuses remain open; no acceptance or status change is proposed.

## `SYS-022.retry_idempotency`

- Old and proposed disposition: `PARTIAL / FUNCTIONAL_DECISION` → `PARTIAL / FUNCTIONAL_DECISION`.
- Evidence: the Settings action checks `syncManage`, verifies Host/Direct state, posts a pairing-create request, and stores the returned one-time code and expiry (`settings_page_sync_pairing_actions.dart:528-579`). The service generates a fresh local code on every call and posts it without an idempotency key (`direct_control_plane_service_methods_01.dart:417-461`). Existing unrun candidate `test/runtime_audit_t01c_m03_w1_direct_pairing_code_success_replay_test.dart`, selector `successful Direct pairing-code replay creates a second one-time code`, lines 13-59, calls the service twice and observes two requests and distinct codes. Its SHA-256 is `3e65f1b1d200c7440ef0f0d5efaf8276ed9f52e5c64f840be2414732c5c0950f`; it does not inspect server active-code cardinality or whether a second user tap means intentional reissue.
- **Owner question:** Should every deliberate “Direct pairing code” action issue and supersede/revoke the previous code, or should an uncertain retry of the same action return the original code? Options: (A) every tap is a new one-time code; (B) retries reuse a stable intent key while explicit reissue is a separate action. Recommendation: (B), preserving intentional reissue while making transport retries idempotent. Impact: server active-code cardinality, prior-code validity, and the expected replay oracle for `SYS-022.retry_idempotency`.

## `AUX-076.permissions`

- Old and proposed disposition: `PARTIAL / FUNCTIONAL_DECISION` → `PARTIAL / FUNCTIONAL_DECISION`.
- Evidence: the monitoring card starts a Direct device refresh in `initState` (`settings_page_sync_monitoring.dart:18-44`); `_loadAndAdoptDirectDevices` performs the remote list, then adopts returned devices (`:46-63`). `_adoptDirectRegistryDevices` saves changed Host Registry state (`:108-166`). The existing unrun `test/runtime_audit_t01c_m03_w1_direct_monitoring_permissions_test.dart`, selector `view-only Host monitoring still performs automatic registry adoption`, lines 14-80, mounts the view with `syncView` and no `syncManage`, records at least one remote GET, and sees the linked device in the persisted host registry. Its SHA-256 is `8880309cfd998d0fdb4699d96ab07263080d3cd1a5e7b2371eba5172d101c6f2`.
- **Owner question:** May a user with `syncView` cause monitoring's automatic Direct read to update the durable Host Registry, or must `syncView` remain read-only? Options: (A) allow this bounded reconciliation as part of viewing monitoring; (B) require `syncManage` for adoption/update and keep view-only results transient. Recommendation: (B), or define a separate permission for registry reconciliation, because the current `syncView` path performs a durable write. Impact: whether mounting/refreshing monitoring may mutate `lan_sync_settings_v2` for a view-only actor, and the expected permission oracle for `AUX-076.permissions`.

## Limits

These are policy questions with source and unrun candidate evidence. The tests were not executed, and neither key is closed. Source hashes: `3035747cceb99eca1467e79dab5a1f9460a4118eaf23d129b627c650ceb2c851` (`settings_page_sync_pairing_actions.dart`), `cec01cc90592902f35f4dbb1823e6a3fdfa37948764b2869ced01e66ea710182` (`direct_control_plane_service_methods_01.dart`), and `73c54d4e6bc38289938c10b65672df64da9531684af163b87817f1d0969ca614` (`settings_page_sync_monitoring.dart`).
