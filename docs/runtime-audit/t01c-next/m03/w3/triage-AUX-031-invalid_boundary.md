# M03-W3 proposal — `AUX-031.invalid_boundary`

- **Pinned central current:** `PARTIAL / TEST_ONLY`, reason `W22-UPDATE-ENTRY-POINT`; source snapshot `21992f8889976dc2c9a5988d39f2944eca8e1af2`; execution `NOT_RUN`.
- **Proposed:** retain `PARTIAL / TEST_ONLY` with the same entry-point candidate as `AUX-031.normal`. In `test/runtime_audit_t01c_m03_w3_settings_update_and_entitlement_entry_test.dart:84-95`, the widget state is reset and the actual Check for updates action receives a 200 response missing the Windows installer fields; the candidate expects no latest update or downloaded path.
- **Indexed route:** `lib/features/settings/settings_page_update_widgets.dart:366-375` and `_check` at `:85-143`.
- **Limit:** Windows-only service support; candidate is authored and unexecuted. Keep open pending independent review/execution.
