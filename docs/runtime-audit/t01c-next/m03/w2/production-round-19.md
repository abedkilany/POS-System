# M03-W2 production round 19

The current architect ledger lists `AUX-002.permissions` as M03-W2 / `MISSING`, with no accepted witness, worker claim, or existing candidate. This batch covers only the Windows updater route as a settings viewer without `settings.manage`.

Candidate declaration: `test/runtime_audit_t01c_m03_w2_update_settings_view_permission_test.dart` — `M03 settings viewer without settings.manage can reach the updater action`. The test applies only `settings.view`, seeds a newer update in the service state, opens the About Ventio settings section, and asserts that the enabled Install Update action is present while the installer path remains unset. It does not start a download or install. The test is platform-gated to Windows because the updater card is unsupported on other platforms.

This is a scoped permission-access candidate and does not establish the owner policy for every authenticated role. Execution remains `NOT_RUN`.

Required model setting: `gpt-6-luna` / `high`. Actual worker runtime model and reasoning effort: unverified; runtime introspection is unavailable in this session.

No application code changed. No test, analyzer, build, app, or action was run.
