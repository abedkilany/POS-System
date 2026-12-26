# M03-W3 proposal — `AUX-031.normal`

- **Pinned central current:** `PARTIAL / TEST_ONLY`, reason `W22-UPDATE-ENTRY-POINT`; source snapshot `21992f8889976dc2c9a5988d39f2944eca8e1af2`; execution `NOT_RUN`.
- **Proposed:** retain `PARTIAL / TEST_ONLY` with an added entry-point candidate. `test/runtime_audit_t01c_m03_w3_settings_update_and_entitlement_entry_test.dart:18-99`, selector `M03 Settings update action fetches and rejects an incomplete manifest`, file SHA-256 `2222ad85fb8d66411978a5cbba2d20a06cb632c9eadb982818dac04ce7c321`, mounts Settings, opens About, invokes Check for updates, supplies a controlled complete manifest and asserts it becomes the latest update with no error.
- **Indexed route:** `lib/features/settings/settings_page_update_widgets.dart:366-375` renders the action; `_check` calls the update service and publishes state at `:85-143`.
- **Limit:** the app update service is supported only on Windows; candidate skips other hosts. Test source was authored only and is not a runtime result. Keep open pending independent review/execution.
