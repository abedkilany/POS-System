# M02-W2 continuation 129

**Prior head:** `d60ad3c2ae845e9901c8e08b45a537d17f8011a6`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source-grounded permission-contract blocker refinement; structural checks only. No test, analyzer, build, application, or runtime execution. `SEC-014.permissions` remains MISSING / NOT_RUN.

## SEC-014 suspended-client recovery action

The button is visible while not checking and its callback enters `_checkSuspensionStatus`; the action checks only `runtime.identity.isClient`, then invokes the active sync engine (`lib/features/security/login_gate_page.dart:221-235`; `lib/features/security/login_gate_page_methods_01.dart:67-92`). It does not inspect a session principal or permission. Since a suspended client may need this path to recover access, the absence of a gate alone does not define a failure: the allowed actor could intentionally be the client device regardless of login status. No approved contract identifies the allowed actor and expected denied outcome, so a behavioral permission assertion would be speculative. Keep the row open until that recovery contract exists.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
