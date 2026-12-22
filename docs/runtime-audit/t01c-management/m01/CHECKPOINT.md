# M01 checkpoint — launch batch 1

- Preparation ref: `audit/t01c/preparation` at `d0d097c474d1e33cbb9852edf1facc1bd6d52eb3`.
- Pinned baseline `578b9281841d620c112d2af5b7b497e1e48a6f8c` is an ancestor of preparation.
- Static-only command: `python tool/validate_t01_closure.py`.
- Static result: `T01_CLOSURE_STATIC_OK`; 383 functions, 4,596 applicability slots, 999 planned rows, 2,429 T01c gaps; execution remains `NOT_RUN`.
- M01 integration branch: `audit/t01c/m01/integration`, created from preparation and pushed.
- Worker branches W01–W08: created from preparation and pushed.
- Active first wave: W01 Sales (117), W02 Purchases (111), W03 Accounts & journals (96), each isolated in its own worktree and assigned to GPT-6 Luna High.
- Queued: W04–W08 (125, 83, 109, 91, 131 gaps), to be launched automatically as capacity frees.
- No tests, analyzer, build, application or Actions were run. No application files or central records changed.
- Isolated worktrees for queued W04–W08 are provisioned at their assignment branches; they remain queued until first-wave capacity is available.
- Interim worker updates (not acceptance): W01 reported 6 candidate pairs, W02 7 candidate pairs, W03 reported initial cases across ACC-001/003/004/006/007/014/015. Each continues; no worker is accepted and all executions remain `NOT_RUN`.
- Persistent worker checkpoints: W01 test commit `89cb8f1ab9e9ec216bcbf6f05fdff06192d34065` and delivery metadata commit `775171c`; 17 claims / 100 remaining. W03 test commit `567adb0` and metadata commit `f4df4ab`; 36 claims / 60 remaining. Both are partial, not accepted, and continue on their branches.
- W02 interim report: 10 claims / 101 remaining; worker asked to push its current partial checkpoint before continuing. None of these counts indicates closure; all execution remains `NOT_RUN`.
- W02 latest reported checkpoint: branch head `524e76a` contains 13 claims; the worker reports a later unpushed draft at 22 claims / 89 remaining. Do not integrate until a durable, reviewed, manifest-consistent delivery is pushed.
- W02 checkpoint pushed to branch head `9fa8e35`: 24 claims / 87 remaining (delivery says `NOT_RUN`). Partial and not accepted; worker continues.
- W03 later checkpoint pushed through `2513b3d`: 50 claims / 46 remaining; includes a file-backed close/reopen persistence scenario. Partial and not accepted; no runtime execution.
- Engineering review of W01 partial metadata found a blocking structural issue: duplicate `caseId` values across claims and placeholder `testDeclaration` strings that do not match literal test declarations. Returned to W01 for correction; no acceptance or merge.
- Static metadata check found W02 and W03 partial delivery case IDs unique and referenced declarations present in their test files; semantic review remains pending and partial scopes are not accepted.
