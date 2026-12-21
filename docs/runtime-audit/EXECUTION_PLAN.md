# T01a / T01b execution plan

## Scope and guardrails

Work is limited to evidence-backed review and documentation in T01a and T01b on `audit/test-registry-v1`. Do not modify application code or existing tests, create tests, run an analyzer, test runner, build, app, or Actions, query production data, merge to `main`, or enter T01c. `NOT_RUN` remains the execution result until actual authorized execution occurs.

## Source of truth

At each resume, verify the branch HEAD and clean/dirty state, then read this plan, `TASK_QUEUE.json`, `CHECKPOINT.json`, `DECISIONS.md`, and `PROGRESS.md`. The pinned code at the registry baseline is the evidence target. Registry and obligations JSON are parsed with `tool/runtime_audit_inventory.py`; do not load them wholesale for routine progress calculations.

## Batch protocol

Each functional batch must:

1. Trace each indexed function to the pinned declaration and direct dependencies relevant to its bounded behavior, including actor/configuration, alternate triggers, background paths, and financial or inventory effects where applicable.
2. Review the 12 applicability axes and every relevant literal-unknown cell individually. Record direct source evidence and a bounded rationale for REQUIRED or N/A. Leave unresolved items open; do not infer business policy.
3. Review related test declarations and their assertions, expected results, risk/requirement links, and actual coverage type. Keep execution `NOT_RUN`.
4. Run only the static registry validator and read-only inventory script. Reconcile counts and structural references.
5. Update registry/obligations/matrices only where the evidence supports a precise change; update this plan's companion records and generated inventory.
6. Commit and push the completed documentation batch to `audit/test-registry-v1`, then verify the remote head before starting another batch.

## Work order

1. T01a function and applicability review, in the functional groups and IDs listed in `TASK_QUEUE.json`. Process unknown cells alongside their function, one cell at a time.
2. Independently recheck T01a acceptance counts and evidence links. T01b cannot start until T01a meets every requested closure threshold. If source evidence cannot resolve a product-policy question, log the exact evidence, choices, and dependency and continue independent groups.
3. T01b review all 600 legacy declarations. Validate selector and definition path against source, inspect assertions and expected result, classify behavior/integration/source contract/supporting, correct or remove inaccurate links, then map only supported links to functions, risks, and requirements. Inventory but do not alter the 374 authored runtime-audit scenarios created earlier.
4. Produce the coverage and gap matrix for T01c handoff, without entering T01c or adding tests.
5. Perform independent closure review. Claim `CLOSED` only when the measured requirements in the request are all satisfied.

## Pause condition

Do not stop at a batch boundary or because of context limits. Persist a checkpoint and continue. Ask the owner only after all independent evidence work is exhausted and a specific functional decision is the sole remaining blocker. If that occurs, keep phase status open and make the unresolved decision reviewable.
