# SET-002.failure_atomicity — Priority A UI witness proposal

## Disposition proposal

- **Requirement/owner/lane:** `SET-002.failure_atomicity` / M02 / M02-W3
- **Current central row:** `PARTIAL / UNRESOLVED` at `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`
- **Proposed manager disposition:** `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`, for organization-general profile save failure.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, or Actions command was run.

## Indexed route and failure postimage

At production revision `02b8cef554d2caf26b485b6813e366963d97ee49`, `_editOrganizationGeneral` in `lib/features/settings/settings_page_organization_actions.dart:102-179` collects the store name and related general fields, then saves through `_saveOrganizationProfile`. The profile persistence owner is `lib/data/app_store_persistence_sync_core_maintenance.dart:343-360`.

The new UI test opens SettingsPage's organization-general dialog, changes the name, and submits while a connection-local trigger aborts the exact `store_profile_v5` settings insert. It expects the callback error while the live profile, serialized profile, and all durable/in-memory profile sync projections remain at their preimage.

- **Test revision:** `11cecba5045adc52b16389dd95f426fadda206ee`
- **File:** `test/runtime_audit_t01c_m02_w3_organization_general_failure_ui_test.dart`
- **Selector:** `AUD-T01C-M02-W3-SET-002-FA-02 failed organization general save preserves profile preimage`
- **Relevant lines:** `35-142`
- **Full-file SHA-256:** `bc9aa3595b987ee5bf6b9d9f25ac56758828709180728a52066189fde15d27ee`
- **Direct checks:** callback exception; in-memory name/legal name; serialized `settings.store_profile_v5`; matching pending changes and sync events; sync queue rows joined through `sync_queue.change_id`; in-memory `store_profile` sync projection.

## Scope and limits

This is a scoped static proposal for failure during the organization-general form save. The UI callback is directly driven. It covers the profile-store failure boundary, not logo handling or concurrent profile saves. The candidate is unrun and central status remains unchanged pending review.
