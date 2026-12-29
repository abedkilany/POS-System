# R17-A03-W2-02 — AUX-035.normal

Execution: `NOT_RUN`.

The checked-in release index `web/releases/windows/index.json` supplies a valid catalog row for `VentioSetup-1.0.64-build64.exe`, URL `/releases/windows/VentioSetup-1.0.64-build64.exe`, declared size `26,100,826` bytes. The matching file is present in `web/releases/windows/` at that size. `scripts/build_windows_installer.ps1` writes these fields into the release index.

Source route: `lib/features/security/login_gate_page_methods_02.dart` fetches and renders the selected release; its button calls `WindowsReleaseCatalogService().download(item)`. The web service requests `/releases/windows/index.json`, accepts the valid row, resolves the release URL against `Uri.base`, and clicks an anchor with the selected filename.

Blocker: the local index and installer establish a valid packaged candidate, but not that the index or installer is served, that the selected button emits the request, or that a browser receives the expected file. The caller constructs the service directly, and the web implementation uses a DOM anchor; the current test route has no deterministic observer for either HTTP response or download completion. Prior R12 A06-W1 F1-05 recorded the same browser-effect boundary and left AUX-035 without a code or runtime witness.

Unblocker: inject a release-catalog service and download dispatcher into the indexed LoginGate route. A deterministic route test can supply the valid index row, capture the resolved URI and suggested filename, and assert the dispatched request against controlled response bytes. That would establish app-side request dispatch and controlled bytes; a browser download completion claim still requires a browser-capable observer. No such dispatch or download was run here.
