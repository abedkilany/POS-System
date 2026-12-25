# M02-W2 continuation 32

**Prior head:** `2259dd14c1b12c29057cba4ab1e975513e2e45bc`

**Agent configuration:** spawned with `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** evidence remains `NOT_RUN`; no application source changed. Only source inspection, structural CSV parsing, and `git diff --check` were used.

## INV-003.invalid_boundary remains PARTIAL

The API parameter is the closed `InventoryCostingMethod` enum, so callers cannot supply a string or unknown code directly. The policy has a production-only boundary: non-batch requests throw only when both test-store flags are false; `_runtimeInventoryCostingMethod` otherwise returns the requested method unchanged (`lib/data/app_store_pricing_costing_policy.dart:209-219,486-503`).

The existing SQLite fixture initializes a fresh test database (`test/phase5_manufacturing_transfer_test.dart:54-93`), and the service exposes its test flag as a read-only getter (`lib/core/services/local_database_service_impl_01.dart:31-36`). Existing W11 costing transitions therefore exercise the test-enabled branch; they do not exercise the production rejection of FIFO or another non-batch enum value. No supported seam was found for a test to run the owner with both test flags false while preserving the rest of the SQLite fixture. The row remains `PARTIAL` / `NOT_RUN` pending a controlled production-mode boundary seam or another permitted behavioral route; no invalid-boundary result is claimed.
