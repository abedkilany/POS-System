# Blockers and limits

- Branch-level `updated_at` is not exposed by the GitHub Branch API response; `BRANCH_INVENTORY.csv` uses each head commit's committer timestamp and labels it accordingly.
- PR listing returned only PR #1, unrelated to the audit branch refs. Any hidden/previously deleted PR relationship or external review artifact cannot be inferred from current branch refs.
- Unique commit history is preserved by exact annotated tags. Semantic equivalence is not needed for archive safety; all 44 unique-history heads remain recoverable from their tags.
- Filename presence was scanned across all 69 original trees: HANDOVER 18, CHECKPOINT 67, EVIDENCE 38, DECISION 67, source review 67. The individual contents and semantic equivalence of all these records were not manually reviewed. All historical heads are tag-preserved; conditional deletion is recommended after owner approval using the dependency map.
- Model and reasoning metadata: the task brief names `gpt-6-luna` / `high`, but this runtime does not expose verifiable model identity or reasoning telemetry. These values are recorded as requested metadata, not independently verified.

## M04 dependency review

- `DEPENDENCY_AUDIT.csv` maps all 53 archived branch names referenced in retained runtime-audit documents to their annotated tag and full SHA. No old branch-name reference was found outside `docs/runtime-audit` in the retained refs. The architecture branches were not edited; old strings remain historical text and need the map for resolution after deletion.
- M01 evidence/decision records contain `manager_head=d062b1e7869d9200a2208f4c8b69fdd43aaa6ecf`, which is not an available Git commit object or archive tag target. If this value was intended as a Git SHA, it needs owner clarification; it is not one of the 53 branch heads under review.

- The 12 active KEEP refs that had advanced since the initial inventory were verified as fast-forwards from their recorded old heads after refreshing current refs. See `KEEP_REFS_CURRENT.csv`; no architect or worker ref was modified. The 53 archive candidates matched their recorded heads in the 2026-12-26 01:27 UTC pre-publication check.

## Cleanup status

All 53 approved branch refs were deleted and verified absent. All 53 annotated tags remain and target their manifest SHAs. The M01 `manager_head` metadata ambiguity from the dependency audit remains unrelated to this cleanup.
