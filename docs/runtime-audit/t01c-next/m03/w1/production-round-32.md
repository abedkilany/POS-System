# M03-W1 production round 32

- Open keys: `AUX-012.normal`, `AUX-012.sync` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Technical blocker: the parent background route waits 15 seconds after login, checks the user/session state, then invokes both backup due workers (`lib/app_split_01.dart:143-168`). Each child due worker also relies on wall-clock `DateTime.now()` and fixed local thresholds without an injectable clock. The current test environment cannot deterministically reach the scheduled path while preserving the app lifecycle; app execution is prohibited. Existing local/Drive worker witnesses cover child artifact behavior but do not invoke the after-login background wrapper. No distinct event payload/ACK contract is exposed at this parent boundary beyond those child operations.
- Disposition: no behavioral declaration or status change claimed; keep both open pending a controlled after-login/due-time seam or permitted runtime observation.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
