# M02-W2 continuation 180 — SET-022 invalid-default consumer candidate

**Candidate commit:** `02858795c1a92bf4e3c42a1aa9b92894feebd9b2` on `audit/t01c/closeout/m02/w2`.

**Proposal for manager review:** `SET-022.invalid_boundary` → `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`. This is a worker proposal only; central ledger/status unchanged. The test has not been run.

## Exact witness

- Test revision: `02858795c1a92bf4e3c42a1aa9b92894feebd9b2`
- Path: `test/runtime_audit_t01c_m02_w2_financial_defaults_ui_invalid_test.dart`
- Selector: `AUD-T01C-M02-W2-SET-022-I-03 invalid persisted financial defaults render safe editor values`
- Candidate lines: `18-123`
- Full-file SHA-256: `facbbfc85f0a1d590eed8176307e3010d7ec2b2a022d3f5134d749f1903ab501`
- Indexed route: Settings > Currency & Pricing > Edit, corresponding to `lib/features/settings/settings_page_financial_actions.dart:22-239` and its SettingsPage entry in `lib/features/settings/settings_page.dart:162-170`.
- Fixture: phase-5 SQLite AppStore; the authoritative `settings.store_profile_v5` and compatibility `local_key_values` row both receive malformed `NO-SUCH-CURRENCY` values for base, product, invoice, and payment defaults. The profile reload is followed by an actor with settings view/manage permissions.
- Direct UI outcome: the test opens the actual currency/pricing section and editor. It checks the base, default product, invoice, and payment currency dropdown initial values are all the valid `USD` fallback and that the unsupported code is absent from the editor.
- Durable invariant: independent post-action reads verify both saved profile rows remain byte-for-byte equal to the malformed preimage; opening the editor does not silently rewrite stored settings.

This closes the exact prior gap that the persisted-input candidate did not reach the Settings consumer. It proves the invalid input's normalized UI effect and the durable no-rewrite postimage without changing the oracle or choosing a new business policy. Execution remains `NOT_RUN`; no test, analyzer, build, app, runtime, or Actions command was run. No production code changed.
