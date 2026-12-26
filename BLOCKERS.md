# Blockers and limits

- Branch-level `updated_at` is not exposed by the GitHub Branch API response; `BRANCH_INVENTORY.csv` uses each head commit's committer timestamp and labels it accordingly.
- PR listing returned only PR #1, unrelated to the audit branch refs. Any hidden/previously deleted PR relationship or external review artifact cannot be inferred from current branch refs.
- Commit ancestry cannot prove semantic equivalence for cherry-picks or reimplementations. The 44 unique-history heads are preserved, and no delete candidate is proposed.
- Filename presence was scanned across all 69 original trees: HANDOVER 18, CHECKPOINT 67, EVIDENCE 38, DECISION 67, source review 67. The individual contents and semantic equivalence of all these records were not manually reviewed. All historical heads are tag-preserved; no deletion is recommended.
- Model and reasoning metadata: the task brief names `gpt-6-luna` / `high`, but this runtime does not expose verifiable model identity or reasoning telemetry. These values are recorded as requested metadata, not independently verified.
