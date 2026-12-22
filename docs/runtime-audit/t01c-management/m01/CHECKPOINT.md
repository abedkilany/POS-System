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
