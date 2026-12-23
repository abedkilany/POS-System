# M03 static evidence checkpoint

M03 started from `b621e7efb353d42f00a1fa99c1ae7e238adb425b`. The manifest assigns 636 requirement pairs and 122 historic dispositions across M03-W1, M03-W2, and M03-W3. The 104 historical planning gaps are included in the 636 pairs.

[evidence.json](evidence.json) lists proposed evidence by exact assigned requirement and literal test declaration. [disposition.json](disposition.json) records the status of every assigned pair and historic disposition. A proposal requires architect review. Historic items recorded as `PRESERVED_OWNER_PARTIAL` retain the original owner-approved disposition and add no coverage credit.

The database slice adds a restricted actor with an explicitly saved view-only role, the corresponding denied route, and a confirmed owner SQL update. Queries and filesystem output use isolated fixture rows and literal expected values. The confirmed write is observed directly through SQLite and the database audit row. Runtime status is `NOT_RUN` throughout.

The diagnostics slice covers both searchable log projections, actual clipboard output, independently read diagnostic files above the displayed-row cap, and exact technical-log delete controls with audit rows retained. The sync slice reads three SQLite tables to verify overlapping ACK settlement and compaction, a stable replay result, the exact peer sequence, and an unacknowledged control. Pinned W24 declarations provide scoped selected-restore and stale-queue evidence where their assertions cover the assigned pair.

The Settings recovery slice issues the real backup download and recovery identity actions, inspects their selected artifacts, and exercises successful selected-product restoration plus a selected-section restore transaction with a failure in the second section. The successful restore witness is limited to the selected product and preserved customer; the separate selected inventory, replay and reversal questions remain blocked. The product/commerce witness remains scoped because import replaces several inventory tables independently of the requested section. [blockers.json](blockers.json) records the source locations and owner decisions needed for the affected requirements. Every open disposition that has no specific review result retains its original assignment reason and source. Open dispositions carry no new evidence credit.

## Resume handoff

Resume manager integration from `audit/t01c/next/m03/integration` at the next published commit. The assigned worker lane keys are `M03-W1` on `audit/t01c/next/m03/w1`, `M03-W2` on `audit/t01c/next/m03/w2`, and `M03-W3` on `audit/t01c/next/m03/w3`; each lane owns the exact 212 pairs listed under that lane in `docs/runtime-audit/t01c-evidence-repair/M03_assignment.json`. Preserve the 122 `PRESERVED_OWNER_PARTIAL` historical rows and the source limits in `blockers.json` when resuming.
