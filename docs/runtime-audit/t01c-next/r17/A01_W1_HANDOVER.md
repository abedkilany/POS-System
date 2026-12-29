# A01 W1 handover — R17

Worker settings: `gpt-6-luna`, high. W1 queue exhausted: 14/14 keys. Every authored test remains `NOT_RUN`; no tests, analyzer, build, app, or Actions were run.

Proposed task dispositions are `PARTIAL`: authored witnesses and source remediation are present, but runtime execution is not authorized and the expense catalog tests use a production mutation/storage seam rather than mounting the Flutter dialog.

| Task | Requirement | Delivery commit | Witness | Remaining gap |
|---|---|---|---|---|
| R17-A01-W1-01 | ACC-016.retry_idempotency | `6fe68975c69208b1b35d84bcab47224e85b1648c` | `runtime_audit_r17_a01_w1_acc016_retry_test.dart:88` | A03 owns `updateTaxConfiguration`; identical profile selection still writes profile sync/VAT side effects. Exact patch request is in `A01_PATCH_REQUESTS.md`. Witness NOT_RUN. |
| R17-A01-W1-02 | CSH-002.reversal | `d5444462afd20d861cf690ec6177f61c1a0a325e` | `runtime_audit_r17_a01_w1_csh002_reversal_test.dart:43` | The linked transfer and reconciliation reversals are separate sequential service calls; no atomic combined close-compensation API was added. Witness NOT_RUN. |
| R17-A01-W1-03 | EXP-012.concurrency | `61c9fe77b1815c3282a5848e90716d9942c923c7` | `runtime_audit_r17_a01_w1_exp012_concurrency_test.dart:9` | Added shared serialized load/edit/save coordinator used by startup merge and category/type managers. Witness forces coordinator overlap but does not mount two dialogs. |
| R17-A01-W1-04 | EXP-012.failure_atomicity | `d2782a2abb15349d4b72159f337c4233a79dc070` | `runtime_audit_r17_a01_w1_exp012_failure_atomicity_test.dart:29` | Pair persistence and service-visible rollback/retry covered through production storage seam; dialog lifecycle NOT_RUN. |
| R17-A01-W1-05 | EXP-013.failure_atomicity | `33b328d10a5eee859486796877a4d52dd0c4de10` | `runtime_audit_r17_a01_w1_exp012_failure_atomicity_test.dart:94` | Category create mutation plus late companion mirror failure/retry covered through production coordinator; dialog lifecycle NOT_RUN. |
| R17-A01-W1-06 | EXP-014.failure_atomicity | `8d99b62d3368086dbb54af8556fa4c41b45b3fe8` | `runtime_audit_r17_a01_w1_exp012_failure_atomicity_test.dart:164` | Category rename and dependent type-map move rollback/retry covered through production coordinator; dialog lifecycle NOT_RUN. |
| R17-A01-W1-07 | EXP-015.concurrency | `c6b6f4c1b13879ebd59c2e07e8598fcbdb056bb1` | `runtime_audit_r17_a01_w1_exp015_concurrency_test.dart:31` | Used-category archive and unused-category deletion overlap covered through coordinator; dialog lifecycle NOT_RUN. |
| R17-A01-W1-08 | EXP-015.failure_atomicity | `dba05018028626a8198f1afda4ddb63c36b337f6` | `runtime_audit_r17_a01_w1_exp012_failure_atomicity_test.dart:234` | Both archive and removal late-write failure/retry covered through production storage seam; dialog lifecycle NOT_RUN. |
| R17-A01-W1-09 | EXP-015.retry_idempotency | `f350caecaf54010b408a762db4d5a5455faf2631` | `runtime_audit_r17_a01_w1_exp015_retry_test.dart:36` | Repeat archive/removal return unchanged and trigger no extra mirror writes; dialog lifecycle NOT_RUN. |
| R17-A01-W1-10 | EXP-016.failure_atomicity | `f47ac73bdef703d9d90c4a8ec4e4e1a7685493d2` | `runtime_audit_r17_a01_w1_exp012_failure_atomicity_test.dart:351` | Type create late-write failure/retry covered through production coordinator; dialog lifecycle NOT_RUN. |
| R17-A01-W1-11 | EXP-018.concurrency | `ec34cc9d6068f849b58f354fbf97801da6f2e96a` | `runtime_audit_r17_a01_w1_exp018_concurrency_test.dart:37` | Used-type archive and unused-type deletion overlap covered through coordinator; dialog lifecycle NOT_RUN. |
| R17-A01-W1-12 | EXP-018.failure_atomicity | `a7bb6d95d3dbb6703ec2f4d824861816ed146b41` | `runtime_audit_r17_a01_w1_exp012_failure_atomicity_test.dart:430` | Both type archive and removal late-write failure/retry covered through production storage seam; dialog lifecycle NOT_RUN. |
| R17-A01-W1-13 | EXP-018.retry_idempotency | `175e315c6201f1b4f28131e5e37bc58589e0258c` | `runtime_audit_r17_a01_w1_exp015_retry_test.dart:128` | Repeat type archive/removal return unchanged and trigger no extra mirror writes; dialog lifecycle NOT_RUN. |
| R17-A01-W1-14 | SUP-002.retry_idempotency | `ad80b4b1c6b00eaf2a36973488a80de769c1dd5d` | `runtime_audit_r17_a01_w1_sup002_retry_test.dart:45` | A02-W2 owns supplier persistence. Current code repeats sync, save, and audit effects; exact no-op patch request is in `A01_PATCH_REQUESTS.md`. Witness NOT_RUN. |

The two owner-bound follow-ups are the only source changes blocked by file ownership: A03 for ACC-016 and A02-W2 for SUP-002. All other W1 task witnesses and the expense catalog implementation changes are on this worker branch.
