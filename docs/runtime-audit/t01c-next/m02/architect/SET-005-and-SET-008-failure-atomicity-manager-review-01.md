# SET-005 and SET-008 failure atomicity — manager review 01 (open)

- **Central rows:** both remain `PARTIAL / UNRESOLVED / NOT_RUN` at `46eeb4aa84c3c2d4e806afa9fc6f23bf32cb053e`.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, runtime, or Actions execution occurred. No central ledger change.

## SET-005.failure_atomicity — branding save

W3 added an indexed branding-dialog test at revision `548ecfd59f7cc02ca6bb2db06fba7cc7a58dca26`, `test/runtime_audit_t01c_m02_w3_branding_failure_ui_test.dart`, selector `AUD-T01C-M02-W3-SET-005-FA-02 failed branding dialog save preserves profile preimage`, lines `37-132`, SHA-256 `2e935dc6312ba1b5095d01ba8f6e56da8ecfd0933b1ffed238d35cf5f7807382`. It opens the actual branding dialog, changes the footer, and saves with a `store_profile_v5` trigger armed. It checks callback failure, in-memory and durable profile preimage, pending sync, events, and in-memory sync projection. It is relevant and appears to address the missing UI consumer.

Two remaining checks block acceptance: (1) the central row’s `required_evidence` points to `lib/features/settings/settings_page_financial_actions.dart:22-574`, while the exercised branding consumer is `settings_page_organization_actions.dart:286-464`; this mapping needs central clarification. (2) the witness should add a matching durable `sync_queue` pre/post assertion or record a source-backed reason this route cannot enqueue.

## SET-008.failure_atomicity — document numbering save

The existing W14 profile failure witness at `test/runtime_audit_w14_store_currency_test.dart:1083-1145`, SHA-256 `d03dc8727b311f17978f768b8fa0b62257859de73942b7b71a7d5b59966ffd8c`, calls `updateStoreProfile` directly and bypasses the indexed document-numbering dialog. W3 documented the exact UI extension in commits `0f81c942` and the source search at `0de6cc51`: drive the document-numbering dialog under the profile-write failure and assert the route outcome and profile preimage. Production search found no non-settings `invoicePrefix` consumer; the next dependency is owner-confirmed intended consumer/contract. Keep SET-008 open until that route/contract is clarified and witnessed.
