# R17-A03-W2-03 — AUX-035.permissions

Execution: `NOT_RUN`.

The indexed route begins at `lib/features/security/login_gate_page.dart`: in web mode, the bottom-bar `windows_installer_versions` button is rendered with `_showWindowsInstallerReleases` as its callback. This branch has no `_authCache`, role, or permission predicate. The callback in `login_gate_page_methods_02.dart` fetches releases and gives each displayed item an active Download button; the web catalog service has no actor or authorization input. The same control is present on the login gate, including the suspended-client page path.

The D08 text in `docs/runtime-audit/t01c-next/OWNER_DECISIONS_D01_D09_2026-12-27.md` gives general least-privilege guidance, but its explicit key list does not include `AUX-035.permissions`. Prior R12 A06-W1 F1-05 says no approved actor/permission policy was established for this route. The R17 assignment's D08 reference therefore does not establish whether an unauthenticated user, suspended client, or logged-in role may download a public installer.

Blocker: the route source shows that access is currently ungated, but there is no approved actor matrix or expected denial/allow behavior against which to judge that implementation. No actor-controlled test seam exists at the page/service boundary, and a browser download result was not observed.

Unblocker: document the intended installer-download access policy for login, suspended-client, and authenticated/role states. If access is restricted, add an injectable authorization decision at the LoginGate route and an injectable download dispatcher; a deterministic route test can then prove both denial with zero dispatch and permitted dispatch for the named actor. If the installer is intentionally public, record that policy and test that the public path is available without exposing protected application data or state.
