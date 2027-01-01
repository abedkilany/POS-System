# T02 R3 — focused static resolution of 170 cases (2027-01-01)

## Authority and scope
- Repository abedkilany/POS-System. Read this protocol and PARALLEL_R3_ASSIGNMENTS.csv from central audit/t02/review-wave01, without merging or editing that branch. R2 central gate at 3c32347f6905ec8f7c98b695c3da39275edfe1f5, docs/runtime-audit/t02/PARALLEL_R2_CENTRAL_QUALITY_GATE.md. Immutable reviewed production/test tree 3c35b69e9b701540b6454530f9715f19e36290f5.
- Scope is exactly 131 R2 inconclusive + 39 R2-valid cases with nonexistent references = 170 unique requirements. 41 cases from A03 are independently reassigned: 39 flagged VALID and two QUO-002 inconclusive cases to keep that group together. No other case or defect queue is included.
- Read the original owner's R2 evidence by the exact r2_commit recorded per row. Do not rely on any stale reference. Original R1/R2 evidence is immutable.
- Do not reopen other cases or repair findings. Remaining 2488 R2 valid candidates are NOT centrally accepted; 88 defect candidates are handled by a separate repair review.

| Owner | Assigned | Branch | Starting R2 head |
|---|---:|---|---|
| A01 | 27 | audit/t02/parallel-r1-a01 | da00b7e59d2f5725299789aa726ac5502855c032 |
| A02 | 29 | audit/t02/parallel-r1-a02 | f1144c9c186c16c19ed5510e8f0ec3b8cac879f6 |
| A03 | 26 | audit/t02/parallel-r1-a03 | d77d0bfa384ed2c36d7231f9ce6846a6b096b2cb |
| A04 | 37 | audit/t02/parallel-r1-a04 | 04338733da4b07e7230676c7c3401331222969e4 |
| A05 | 25 | audit/t02/parallel-r1-a05 | e618d900cf292f31c37a7e713192de7d0b518e77 |
| A06 | 26 | audit/t02/parallel-r1-a06 | 7ea8c4bcc30a8c6f1200de3ad4748ca85d639c3b |
| Total | 170 | | |

A02 independently rechecks QUO-002 (12); A05 rechecks CUS-006 (6) and QUO-001 (10); A06 rechecks SUP-005 (6) and SAL-015 (7). Only those listed IDs, not other requirements of those functions. A03 must not review reassigned cases.

## Execution orders
- Work alone, no workers/subagents. Preferred Luna 6 High if available. 60-minute timebox; deliver early only if each assigned case has been substantively reviewed. No numerical target beyond assigned IDs. Never force a valid/defect result if genuinely insufficient evidence.
- Verify your branch starts at the pinned R2 head (or contains only legitimate subsequent R3 checkpoints). Do not merge, rebase onto a different tree or cherry-pick other architects' evidence. Read central gate, R1 protocol, exact assignment and original R2 row; inspect actual current production call chain, test selector, API, fixtures, persistence, independent assertions and the relevant normal/failure/retry/concurrency/permission boundary. Follow WAVE04 restored routes where applicable. Cite actual existing paths and exact relevant line ranges; verify referenced file existence and ranges before delivery.
- Dispositions: REVIEWED_VALID_NOT_RUN only with adequately supported static evidence for the exact axis, REVIEWED_DEFECT_NOT_RUN only for concrete source/witness defect, REVIEWED_INCONCLUSIVE_NOT_RUN when genuinely unresolved (explain exact missing evidence/scope), PENDING_R3 if not re-reviewed. Never claim runtime PASS. Explicitly explain why the R2 gap is now resolved or why it remains. Preserve prior judgment even when reevaluating another owner's case.
- Only allowed changes in your branch:
  docs/runtime-audit/t02/PARALLEL_R3_<OWNER>_EVIDENCE.csv
  docs/runtime-audit/t02/PARALLEL_R3_<OWNER>_REPORT.md
  Replace <OWNER> with your uppercase owner code. CSV exact header:
  requirement_id,r2_owner,r2_status,r3_status,production_source,witness,review_evidence_and_scope,disposition_reason,defect_ids,defect_location,execution
  One row per assigned ID, including PENDING_R3 when unfinished, exact R2 status copied from assignment. Cite current-tree paths and case-specific findings. For new defects namespace R3-A0X-D001 etc.; reuse same root ID within own batch and reference existing R2 ID if applicable. Record exact defect type (production/witness) and impact; do not fix.
- Checkpoint every 10 cases or 15 minutes, push [skip ci] only, verify remote head, no force push. Final report must give exact assigned/reviewed/pending, valid/defect/inconclusive totals, defect roots/affected IDs, elapsed time, old/new disposition reconciliation, zero duplicates/foreign IDs, and confirm that R1/R2 and central register remained unchanged. 
- Strict: no application or test changes, no Tests/Analyzer/Build/app/Actions, no workflow edits, no Main merge/update, no central register or assignment edits. All execution NOT_RUN. No T02/T03 closure or central acceptance. No runtime validation on Linux; Windows only with owner authorization in separate task. Deliver evidence, not invented results.

The objective is to close substantive review gaps, not inflate completion metrics. Central reviewer verifies new findings and assigns repairs separately.
