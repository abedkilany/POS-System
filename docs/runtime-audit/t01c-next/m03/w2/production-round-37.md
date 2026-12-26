# M03-W2 production round 37 — failed updater target readback

- Requested worker model/reasoning: `gpt-6-luna / high`; runtime introspection is unverified.
- Authoritative row: `AUX-002.failure_atomicity`, M03-W2, from `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Old central disposition: `PARTIAL / UNRESOLVED` (`FAILED_NEWER_DOWNLOAD_PRESERVES_PRIOR_BUT_NEW_TEMP_RESIDUE_UNASSERTED`). Proposed disposition: retain `PARTIAL / UNRESOLVED`; execution `NOT_RUN`. This is stronger evidence for the open failure boundary, not a claim of atomic completion or central acceptance.
- Source revision/path/lines: `02b8cef554d2caf26b485b6813e366963d97ee49:lib/core/services/app_update_service_io.dart:275-295,316-388`. The service opens the target file before HTTP status validation and closes the sink in `finally`; the non-2xx path throws without deleting that target. The settings route and cleanup of the prior installer record are at `lib/features/settings/settings_page_update_widgets.dart:149-186`.
- Test revision/path/selector: `96e748315f8dada2ea3103592014e74d87362287:test/runtime_audit_t01c_m03_w2_update_failure_preserves_previous_test.dart:12-75`, `AUX-002 failed newer download preserves the prior installer record`.
- Full-file SHA-256: `780643b50b84669e6fa31d2e1d8ef43492da57607edf4dadc05931e1f0722907`.
- Fixture: `runtime_audit_t01c_m03_fixture.dart`, `M03Fixture.open()`, a controlled loopback HTTP server, and isolated temp installer files. It first downloads a seven-byte prior release and then returns HTTP 503 for a distinct newer release.
- Independently derived expected assertions: The newer call throws `StateError`; an independent filesystem read confirms the failed target exists with length zero; the prior installer still exists with the same bytes; and a fresh `getDownloadedInstallerPath(prior)` still returns the prior path. The added assertions are test lines 67-70. This records both retained prior state and the failed new artifact residue. The residue lacks an explicit cleanup/atomicity contract, so the key remains PARTIAL.
- No test, analyzer, build, application, or Actions were run. No production code changed.
