# R17-A03-W2-04 — AUX-035.physical_reads_writes

Execution: `NOT_RUN`.

Source-visible I/O path:

- `lib/core/services/windows_release_catalog_web.dart` issues `http.get` for `Uri.base.resolve('/releases/windows/index.json')`. On a non-2xx index response it tries `/releases/latest.json`; successful index JSON is parsed into release items.
- `lib/features/security/login_gate_page_methods_02.dart` renders each parsed item and wires its Download button to `WindowsReleaseCatalogService().download(item)`.
- The web service resolves `item.url` against `Uri.base`, sets an HTML anchor's `download` filename and target, and calls `.click()`. That expresses a browser download request; it does not read the response bytes in Dart or persist an app-side download record. No SQLite/table mutation is visible in this indexed route.

Available local artifacts: `web/releases/windows/index.json` contains the installer entry and declares size `26,100,826` and SHA-256 `b3d8ba949bf23e5bfdc18fd908e3b2c874b84053d48ee6e1d9aba1e0ee1c34bf`. The bundled installer exists at `web/releases/windows/VentioSetup-1.0.64-build64.exe`; its independently computed size and SHA-256 match those declarations. The index file SHA-256 is `355cd485b2e26bbcfec8551bbc0951b670fb791e4884f197349560f998b9f046`.

Observer gap: these are checked-in local file observations, not evidence that the runtime fetched the index or installer. No browser/network observer captured the HTTP requests, response status/bytes, or resulting downloaded artifact for the indexed button route. A deterministic observer needs an injectable catalog HTTP client plus a download-dispatch seam that records the resolved URI and filename; a browser-level request/download observer is needed to claim received output bytes. No runtime I/O was performed here.
