# M02-W2 continuation 144

**Prior head:** `d2f5efc2dcf7c722049f151e4d08283efceda794` (the architect CSV confirms this distinct row remains open).

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** strengthened an unrun independent mirror-read witness; structural checks only. No test, analyzer, build, application, or runtime execution. `SET-012.physical_reads_writes` remains PARTIAL / NOT_RUN.

## SET-012 persisted printer profile mirror

The existing candidate saves and resolves sales-invoice print settings through the W15 profile path. It now independently reads `local_key_values.store_profile_v5` and asserts format `mm80`, printer ID `w15-printer`, `directPrint=true`, and two copies from the serialized invoice document settings (`test/runtime_audit_w15_device_policy_test.dart:354-391`). This supplements the existing settings-table/profile and print-selection checks; no platform output dispatch is claimed.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
