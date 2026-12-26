# M02-W2 continuation 181 — SET-015 invalid-policy consumer candidate

**Candidate commit:** `abd64f780293d60e3dcf66e787dd1f3b031866ea` on `audit/t01c/closeout/m02/w2`.

**Proposal for manager review:** `SET-015.invalid_boundary` → `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`. This is a worker proposal only; central ledger/status unchanged. The test has not been run.

## Exact witness

- Test revision: `abd64f780293d60e3dcf66e787dd1f3b031866ea`
- Path: `test/runtime_audit_t01c_m02_w2_negative_cash_invalid_ui_test.dart`
- Selector: `AUD-T01C-M02-W2-SET-015-I-02 malformed persisted cash policy renders safe Settings value`
- Candidate lines: `19-145`
- Full-file SHA-256: `5986b000146b49ddab6f3de8683b91bd284f229e084b58ab111e5640419422ce`
- Indexed consumer: Settings > General switch at `lib/features/settings/settings_page_sections.dart:196-212`; `AccountingService.ensureCashOutflowAllowed` is independently called on the same malformed profile postimage.
- Fixture/input: one cash drawer with durable opening balance 10; the saved profile is changed to malformed string `'true'` in both `settings.store_profile_v5` and the `local_key_values` compatibility row. AppStore reload occurs before the actual Settings General UI is mounted.
- Expected UI/runtime result: the actual `SwitchListTile` displays false, the typed AppStore policy is false, and the AccountingService consumer denies an outflow of 25.
- Independent durable assertions: direct post-action reads preserve the exact malformed profile preimage in both durable stores, and the cash-location `current_balance` remains equal to its pre-policy-attempt value after the denied outflow.

This adds the missing actual Settings consumer to the existing malformed persisted-cash witness. It preserves the no-repair contract and documents both the UI fallback and denied-policy durable postimage. No production code changed. Execution is `NOT_RUN`; no test, analyzer, build, app, runtime, or Actions command was run.
