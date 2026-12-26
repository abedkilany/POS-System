# M03-W3 proposal — `AUX-031.invalid_boundary`

- **Pinned central current:** `PARTIAL / TEST_ONLY`, reason `W22-UPDATE-ENTRY-POINT`; source snapshot `21992f8889976dc2c9a5988d39f2944eca8e1af2`; execution `NOT_RUN`.
- **Proposed:** `ACCEPTED_NOT_RUN / TEST_ONLY` for the incomplete-manifest boundary on the exact Settings action. Source revision `8d5afb224fd4feabbe0443719a9781759c7746fd`. In `test/runtime_audit_t01c_m03_w3_settings_update_and_entitlement_entry_test.dart:89-104`, the widget state is reset and the actual Check for updates action receives a 200 response missing the Windows installer fields; it asserts no latest update, no downloaded path, and that Check for updates remains rendered. Full-file SHA-256 `c228ca432e7bfffc36ae1aa8a75167a2c07a25cc47cfd6f5fdb09b3c40f251e1`. Manager-supported for central review; execution stays `NOT_RUN`.
- **Indexed route:** `lib/features/settings/settings_page_update_widgets.dart:366-375` and `_check` at `:85-143`.
- **Fixture:** `test/runtime_audit_t01c_m03_fixture.dart`, file SHA-256 `108a753cc46ef70f6e0078fa43c1b0e84ab5a7c58650f0360348d0f4783c397a`; Settings UI uses the fixture store; `http.runWithClient` controls the manifest response.
- **Limit:** Windows-only service support; no additional invalid-response variants are claimed. Candidate is authored and unexecuted.
