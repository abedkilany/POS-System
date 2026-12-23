# M01 checkpoint

M01 started from b621e7efb353d42f00a1fa99c1ae7e238adb425b. The assignment contains 898 required pairs and 95 historical dispositions. The first review identified 68 candidate pairs in 28 inherited test declarations across accounting, reporting, purchasing, refunds, quotations, and delivery. Each claim records an exact selector and an explanation tied to its assertions. Architect approval and execution remain pending.

Four pairs still carry externally blocked dispositions. ACC-015.sync, ACC-021.sync and ACC-022.sync require the missing same-company master-data synchronization. ACC-020.invalid_boundary depends on the owner’s reversed-date contract.

The machine inventory records the remaining pairs and the inherited historical dispositions individually. A candidate declaration can support more than one pair when its distinct assertions exercise each axis. Historical dispositions and candidate pair counts remain separate.

## Second checkpoint

The candidate inventory now contains 76 pairs across 31 unique declarations. The manager wrote five declarations in four new test files for late journal failure, overlapping journal posts, repeat delivery, purchase-return cash collection and cash balance reporting. Each new case observes physical records or report output. All evidence remains unexecuted.

The purchase-return refund replay test expects the initial receipt amount after the entire entitlement is used. The public wrapper and payment service both return zero before consulting the completed matching receipt. This is an implementation blocker for the listed replay behavior. The distinct-key concurrency path computes the remaining entitlement outside the write transaction. Both requests may reach the balance write with the same entitlement, so the original concurrency assertion is withheld pending correction or adjudication.

The cash-transfer audit query selects the persisted per-transfer value. The new case independently reconciles opposite-direction transfers with each location and the two posted journals. The listed transfer-report calculation axis remains open pending the applicability decision. The separate cash-balance monitoring claim asserts both post-movement balances and conservation of the funded total.
