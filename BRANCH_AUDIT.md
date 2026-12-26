# M04 Branch Audit

Repository: `abedkilany/POS-System`  
Snapshot: 2026-12-26 (UTC; refs fetched from GitHub)  
Initial remote branch count: **69**. The user-provided estimate of 69 is confirmed. Publishing this M04 branch adds one branch; current total is **70**, with this report branch treated as an additional `KEEP_ACTIVE` ref.

## Method and evidence

- Fetched all `refs/heads/*` from `origin`; local remote-tracking set contains 69 refs.
- Recorded full head SHA and committer timestamp for each branch. GitHub's Branch API returns no per-ref `updated_at`; the inventory therefore records **last commit committer date**, not a separately reported branch update timestamp.
- Protection state came from GitHub Branch API: `main=true`; the other 68 refs returned `false`.
- Compared each head's reachable commit set with the 16 explicitly approved heads. `unique_commits_vs_16=0` means all commits at that head are reachable from the union of those 16; positive values identify history not present in that union. This is a graph comparison, not a claim that a PR was merged.
- The 9 requested worker delivery short SHAs resolve to the full SHAs shown in `BRANCH_INVENTORY.csv`, and each maps to its exact branch.
- All branches outside the approved 16 are retained as annotated-tag archive candidates. `ARCHIVE_MERGED` still gets a tag to preserve its ref identity; `ARCHIVE_UNIQUE` has history outside the approved set.

## Classification totals

| Classification | Count |
|---|---:|
| `KEEP_ACTIVE` | 7 |
| `KEEP_DEPENDENCY` | 9 |
| `ARCHIVE_MERGED` | 9 |
| `ARCHIVE_UNIQUE` | 44 |
| `DELETE_CANDIDATE` | 0 |
| `BLOCKED` | 0 |

No branch is classified `DELETE_CANDIDATE`: the unique branches have distinct reachable history and the existence of tags alone does not establish that source branches can be removed without disrupting work. No branch will be deleted in this audit.

## PR and resume linkage

GitHub's `state=all` PR listing currently exposes PR #1 (`codex/p0-ci-auth` → `main`), which does not name any of the audited heads. No PR linkage was observed for the 69 refs in that listing. M01/M02/M03 resume integrity is protected by retaining the seven requested architect/current refs and all nine exact worker delivery refs. Other branches are tag-preserved; their work must be restored from tags if needed.

## Delivery and audit artifacts found at branch heads

A filename scan across the original 69 branch trees found `docs/runtime-audit` handover files in 18 heads, checkpoint files in 67, evidence files in 38, decision files in 67, and source review files in 67. The retained worker delivery and architect/resume refs are preserved directly; the other 53 historical heads are preserved by verified annotated tags. This confirms artifact presence but does not claim the semantic contents are identical across branches.

## Limitations

The repository contains many historical commits. This audit establishes ref names, heads, ancestry coverage against the approved 16, and immutable commit objects; it does not certify semantic equivalence of every cherry-pick or reimplementation. Therefore every unapproved head is retained, and deletion count is zero. `ARCHIVE_MANIFEST.csv` status is verified: 53 annotated tags are present on GitHub and each peeled target matches the original branch head SHA.
