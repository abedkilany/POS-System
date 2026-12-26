# SET-022.invalid_boundary — manager acceptance review 01

- **Central row:** `PARTIAL / UNRESOLVED / NOT_RUN` at `46eeb4aa84c3c2d4e806afa9fc6f23bf32cb053e`.
- **Manager disposition:** eligible to submit as `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`, limited to malformed persisted currency defaults rendered safely by the Settings editor without rewriting storage.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, runtime, or Actions execution occurred. Central ledger remains unchanged.

## Evidence verified

- **Indexed consumer:** Currency & Pricing editor in `lib/features/settings/settings_page_financial_actions.dart:22-239`, opened from the SettingsPage section.
- **Candidate:** W2 revision `02858795c1a92bf4e3c42a1aa9b92894feebd9b2`; file `test/runtime_audit_t01c_m02_w2_financial_defaults_ui_invalid_test.dart`; selector `AUD-T01C-M02-W2-SET-022-I-03 invalid persisted financial defaults render safe editor values`; lines `18-123`; SHA-256 `facbbfc85f0a1d590eed8176307e3010d7ec2b2a022d3f5134d749f1903ab501`.
- The isolated SQLite fixture writes the same malformed `NO-SUCH-CURRENCY` value into the authoritative and compatibility profile rows for base, product, invoice, and payment defaults, reloads the AppStore, and opens the actual editor. The four currency dropdowns initialize to valid `USD` fallback values; the invalid code is absent from the editor. Independent post-action reads confirm both profile rows remain byte-for-byte equal to the malformed preimage, so opening the editor does not silently alter persisted settings.

## Scope and limit

This directly witnesses invalid persisted currency defaults at the actual editor boundary and the no-rewrite durable invariant. It does not claim successful save normalization or other invalid financial inputs. Candidate remains unrun.
