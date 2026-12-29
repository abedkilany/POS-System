# R17-A03-W2-01 — AUX-035.invalid_boundary

Execution: `NOT_RUN`.

Source trace: `lib/features/security/login_gate_page_methods_02.dart`, `_showWindowsInstallerReleases()` (release selection and the `WindowsReleaseCatalogService().download(item)` callback); `lib/core/services/windows_release_catalog_web.dart`, `WindowsReleaseItem.fromJson()` and `WindowsReleaseCatalogService.download()`.

The web parser rejects a missing, non-string, or whitespace-only release name. A missing, non-string, or whitespace-only URL is replaced with `/releases/windows/$name`; any nonempty URL string is trimmed and accepted without URI, scheme, or host validation. On selection, `download()` resolves the URL against `Uri.base`, sets the anchor download name, and clicks a DOM anchor. The route does not define or display an outcome for malformed nonempty URLs.

Blocker: this route constructs the catalog service directly and the web implementation depends on `dart:html`; the non-web implementation is a no-op stub. There is no deterministic way in the current route to supply an invalid catalog item and observe its selected-download dispatch or browser outcome, and no documented contract specifies whether malformed or external nonempty URLs should be rejected. A test against `fromJson()` alone would not exercise the indexed caller.

Unblocker: add an injectable catalog/service seam to the LoginGate state or widget and an injectable download dispatcher that records the resolved URI and suggested filename. Then define the invalid-URL result (reject with visible feedback, or another documented behavior) and author a route-level test that supplies the invalid release through that seam and asserts the result and that no download dispatch occurs when rejected.
