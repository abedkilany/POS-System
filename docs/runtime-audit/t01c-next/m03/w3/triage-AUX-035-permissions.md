# M03-W3 proposed triage — `AUX-035.permissions`

- **Central source:** `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`, central `requirements.csv` / `gap-triage.csv`, lane M03-W3.
- **Prior/current disposition:** `MISSING / UNRESOLVED` (`NO_WORKER_CLAIM`); execution `NOT_RUN`.
- **Proposed disposition:** `BLOCKED / FUNCTIONAL_DECISION`; no authorization behavior is inferred from source alone.
- **Indexed route/source:** `02b8cef554d2caf26b485b6813e366963d97ee49`, `lib/features/security/login_gate_page.dart:248-263` shows the release button on the unauthenticated login gate when running on web. `lib/features/security/login_gate_page_methods_02.dart:276-347` performs catalog fetch/download without a role check.
- **Owner question:** Should the Windows installer release action remain publicly available before authentication on the web LoginGatePage?
- **Evidence/options/recommendation:** Current placement makes the installer discoverable before login and source has no actor gate. Option A: treat installer retrieval as public and document/test unauthenticated access. Option B: restrict it to an authenticated/authorized actor and add an explicit gate. Recommend A if the public login page is the intended distribution surface; it minimizes access friction but exposes release metadata/artifacts to unauthenticated visitors. Option B changes who can obtain installers and needs a defined role. A browser witness cannot establish intended policy by itself.
- **Next step:** Owner selects the policy, then add a web route witness for the chosen actor and side effects. Keep blocked/open until that decision and evidence are available.
