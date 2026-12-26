# SET-015.invalid_boundary — manager acceptance review 01

- **Central row:** `PARTIAL / UNRESOLVED / NOT_RUN` at `46eeb4aa84c3c2d4e806afa9fc6f23bf32cb053e`.
- **Manager disposition:** eligible to submit as `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`, limited to malformed persisted negative-cash policy rendering and denied cash outflow.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, runtime, or Actions execution occurred. Central ledger unchanged.

## Evidence verified

- **Indexed consumer:** negative-cash Settings switch in `lib/features/settings/settings_page_sections.dart:196-212` and its accounting policy gate.
- **Candidate:** W2 revision `abd64f780293d60e3dcf66e787dd1f3b031866ea`; file `test/runtime_audit_t01c_m02_w2_negative_cash_invalid_ui_test.dart`; selector `AUD-T01C-M02-W2-SET-015-I-02 malformed persisted cash policy renders safe Settings value`; lines `19-145`; SHA-256 `5986b000146b49ddab6f3de8683b91bd284f229e084b58ab111e5640419422ce`.
- The isolated SQLite fixture seeds a cash location with balance 10 and writes malformed `'true'` to the profile's authoritative and compatibility rows, then reloads and mounts the actual Settings page. It checks the switch and typed policy render false; direct reads confirm both stored malformed preimages remain unchanged. The same policy gate rejects a 25 outflow, and a direct cash-row read verifies balance remains at its prior value.

## Scope and limit

This witnesses only the malformed persisted value fallback and denied cash outflow; no silent repair, enabled-policy behavior, or remote sync/ACK claim. Candidate remains unrun.
