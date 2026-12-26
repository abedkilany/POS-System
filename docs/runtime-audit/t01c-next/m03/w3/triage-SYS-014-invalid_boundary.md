# M03-W3 proposed triage — `SYS-014.invalid_boundary`

- **Central source:** pinned `requirements.csv` / `gap-triage.csv` at `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`, lane M03-W3.
- **Prior/current:** `PARTIAL / UNRESOLVED` (`HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF`); execution `NOT_RUN`.
- **Proposed:** `PARTIAL / TEST_ONLY`; no acceptance claim.
- **Owner route/source:** source revision `02b8cef554d2caf26b485b6813e366963d97ee49`, `lib/features/settings/settings_page_sync_connect_dialog.dart:187-203` trims the Direct code and returns with the dialog open for an empty value before invoking `UnifiedSyncFactory.directEngine(...).claimPairingCode(...)`. For nonempty input the claim service is in `lib/core/services/direct_peer_pairing_service.dart:141-191`.
- **Bounded witness plan:** enter whitespace as the code in the real dialog; assert no pairing request is sent, the dialog remains open, and persisted identity/active transport are unchanged. A nonempty invalid code response needs a controlled pairing endpoint if the invalid server-result path is included.
- **Evidence status:** no exact worker witness is linked in the central row. This deterministic empty-input boundary is locally testable; the candidate test has not been authored or run in this batch.
