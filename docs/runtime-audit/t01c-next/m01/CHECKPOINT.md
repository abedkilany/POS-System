# M01 checkpoint

M01 started from b621e7efb353d42f00a1fa99c1ae7e238adb425b. The assignment contains 898 required pairs and 95 historical dispositions. The first review identified 68 candidate pairs in 28 inherited test declarations across accounting, reporting, purchasing, refunds, quotations, and delivery. Each claim records an exact selector and an explanation tied to its assertions. Architect approval and execution remain pending.

Four pairs still carry externally blocked dispositions. ACC-015.sync, ACC-021.sync and ACC-022.sync require the missing same-company master-data synchronization. ACC-020.invalid_boundary depends on the owner’s reversed-date contract.

The machine inventory records the remaining pairs and the inherited historical dispositions individually. A candidate declaration can support more than one pair when its distinct assertions exercise each axis. Historical dispositions and candidate pair counts remain separate.

## Second checkpoint

The candidate inventory now contains 76 pairs across 31 unique declarations. The manager wrote five declarations in four new test files for late journal failure, overlapping journal posts, repeat delivery, purchase-return cash collection and cash balance reporting. Each new case observes physical records or report output. All evidence remains unexecuted.

The purchase-return refund replay test expects the initial receipt amount after the entire entitlement is used. The public wrapper and payment service both return zero before consulting the completed matching receipt. This is an implementation blocker for the listed replay behavior. The distinct-key concurrency path computes the remaining entitlement outside the write transaction. Both requests may reach the balance write with the same entitlement, so the original concurrency assertion is withheld pending correction or adjudication.

The cash-transfer audit query selects the persisted per-transfer value. The new case independently reconciles opposite-direction transfers with each location and the two posted journals. The listed transfer-report calculation axis remains open pending the applicability decision. The separate cash-balance monitoring claim asserts both post-movement balances and conservation of the funded total.

## Third checkpoint

The review identified 103 candidate pairs in 36 unique declarations. Nine historical dispositions now link to scoped witnesses while retaining the owner-approved partial resolutions. The actual administrative controls were compared as an accounting manager and a read-only accounting user with explicit effective grants, including separate chart create/edit/status/delete controls.

The seven assigned account and accounting master-data atomicity pairs remain blocked. The durable account or master row is written and listeners are notified before an independent audit write; a late audit failure can escape with the earlier state committed. The same source limitation affects the inherited ACC-020.failure_atomicity classification. Its existing trigger fails the first insert and does not cover the later audit write. That pair was outside the M01 manifest and referred to the architect for independent disposition.

The machine inventory still includes the original blockers and each outstanding pair with its reason. Proposed claims and the owner’s partial historical dispositions are separate. No test ran.

## Fourth checkpoint

The ledger now contains 105 unique pairs with one canonical claim each, across 37 declarations. The supplier Direct trace witness exercises both Add and Edit in the production widget, the blank-input boundary and the local transport branch. It captures the exact outbound clipboard text in a fixture. Thirteen historical items now link to a scoped witness, including the original shared-caller field AUX-030.G. The trace fixture supplies commerce state and diagnostics. The owner’s partial dispositions for supplier recovery, triggers and external output remain in place.

## Manager resumption review

Resumed from the published manager history at `caacb61651278a5049e598ae182264cc01489f1d` and reviewed the sole later integration delta through `513b75fbe7f22ecfb61370611392782144dcafde`. The later delta adds the supplier Direct trace witness and its scoped AUX-030 historical links. The evidence inventory has 105 claims and 13 historical links; execution remains `NOT_RUN`. ACC-015.normal, ACC-021.normal and ACC-022.normal each have one canonical claim. Their duplicate-code supporting locator is recorded in notes on each canonical claim; no duplicate normal claim remains. No application source or executed-test result is asserted here.

Outstanding actionable work remains in the assigned manifest beyond these 105 candidate pairs and 13 linked historical items. Keep the known synchronization and owner-contract blockers open. Continue by adding one exact requirement-axis witness at a time, then link only the historical cell whose field is directly exercised. The three assigned ownership lanes remain M01-W1 (`audit/t01c/next/m01/w1`), M01-W2 (`audit/t01c/next/m01/w2`) and M01-W3 (`audit/t01c/next/m01/w3`); resume each from its manifest list and do not recreate accepted claims.
