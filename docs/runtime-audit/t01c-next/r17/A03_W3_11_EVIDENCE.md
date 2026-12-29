# A03 W3-11 — SET-007.concurrency

- **Result:** PARTIAL / NOT_RUN. The indexed exchange-rate save has an
  isolated full-snapshot store witness, but there is no Flutter dialog
  concurrency execution or field-level merge contract.
- **Exact UI route and fields:** The exchange-rate section's add and edit
  actions call `_editExchangeRate(context, profile[, rate])`
  (`lib/features/settings/settings_page_sections.dart:624-660`). The dialog
  initializes source/target currency, rate, note, and active state from that
  `profile`/optional `rate`. Save accepts only a parsed positive rate and
  distinct currencies, and creates a `CurrencyExchangeRate` with id, source,
  destination, numeric rate, effective timestamp, `manual` source, active
  flag, and note (`lib/features/settings/settings_page_financial_actions.dart:448-557`).
  After closing, it removes the matching rate ID from the dialog's original
  `profile.exchangeRates`, appends the result, updates legacy `usdToLbpRate`
  for USD→LBP, and passes the full copied profile to `_saveProfileIntent`
  (`:559-571`). The dialog has no overlap lock; two dialogs can submit
  different full snapshots derived from the same old profile.
- **Immutable W14 reconciliation:** `AUD-T01C-W14-SET-007-C-01` is mapped in
  `docs/runtime-audit/t01c-evidence-repair/reevaluations.json` to
  `test/runtime_audit_w14_store_currency_test.dart:491-544`, test commit
  `dc015c3112b3f4bc8c9a7420fe483de9cec566f9`. Its profile A includes the
  `exchangeRates` list with a USD→LBP value of 92,000 (effective 2026-01-01),
  while profile B changes country from the same initial profile. After
  concurrent calls and reload, its A branch asserts the selected exchange
  rate plus legal name, logo, branch, document numbering, and invoice currency;
  its B branch asserts that exchange rates and other selected fields remain
  at their initial values. This is relevant store-level evidence for the rate
  field, but it is a shared selector and does not exercise this dialog's
  same-rate-id replacement semantics or assert the entire serialized profile.
- **Focused witness:**
  `test/runtime_audit_r17_a03_w3_set007_concurrency_test.dart` forms the exact
  post-dialog profile shape twice from one initial snapshot, using the same
  rate ID and USD→LBP pair with different numeric rate/note values. It
  dispatches distinct receipt IDs concurrently, reloads the store, and checks
  the complete runtime profile and durable `store_profile_v5` are exactly one
  full input winner. The witness is authored and NOT_RUN; it exercises the
  profile-store boundary rather than Flutter dialogs.
- **Conclusion/limit:** Source and the focused witness support serialized
  persistence of a complete exchange-rate profile snapshot. They do not prove
  that two open dialogs merge unrelated edits or preserve both rate changes;
  the last serialized stale full-profile snapshot can replace the earlier
  snapshot. No field-merge policy is defined by the current source.
- **Continuation point:** If the contract requires merging concurrent rate
  changes, introduce a revision-aware or rate-ID-scoped store operation and
  exercise two dialogs opened from the same profile. Otherwise retain the
  serialized full-snapshot winner behavior and verify the actual dialog route
  when UI execution is authorized.
