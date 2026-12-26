# M03-W3 proposed triage — `SYS-014.permissions`

- **Central source:** pinned `requirements.csv` / `gap-triage.csv` at `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`, lane M03-W3.
- **Prior/current:** `PARTIAL / UNRESOLVED` (`HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF`); execution `NOT_RUN`.
- **Proposed:** `PARTIAL / TEST_ONLY`; no acceptance claim.
- **Owner route/source:** source revision `02b8cef554d2caf26b485b6813e366963d97ee49`, `lib/features/settings/settings_page_sync_pairing_actions.dart:528-543` checks `AppPermission.syncManage` before Direct code creation and before any API call. The connect-dialog Direct claim handler is `lib/features/settings/settings_page_sync_connect_dialog.dart:186-203`.
- **Bounded witness plan:** mount the exact action under an active restricted actor without `syncManage`; assert permission denial, unchanged pairing-code and identity rows, and no request to the controlled local endpoint. The permission branch is local and does not require a live service.
- **Evidence status:** source establishes the gate, but the central row has no worker behavioral witness for a restricted actor. The candidate test has not been authored or run in this batch.
