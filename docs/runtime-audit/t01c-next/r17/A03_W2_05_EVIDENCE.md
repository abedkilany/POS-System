# R17-A03-W2-05 — AUX-035.restart

Execution: `NOT_RUN`.

Restart trace: the LoginGate release dialog fetches catalog items into a local list and calls `WindowsReleaseCatalogService().download(item)` when selected. In the web implementation, `download()` resolves the URL and clicks an anchor with a suggested filename; it returns `void`. Neither the page callback nor the web/stub catalog service records a download path, completion flag, checksum receipt, or other app-owned durable state. There is no SQLite, preferences, AppStore, or update-service record in this path to reopen with a fresh LoginGate/service instance.

This leaves two distinct boundaries: the LoginGate page and its in-memory release list are application state and have no download-resume record; the resulting file, if the browser saves it, belongs to browser/OS download handling and is not readable through this app callback. The code does not establish that a download completed or where the browser stored it. No browser/OS restart behavior or user-visible post-restart receipt contract is specified in the indexed source.

Blocker: there is no app-owned durable download state to inspect after restart, and the external browser/OS artifact boundary has no observer or callback that supplies a saved path/receipt. A restart witness would need a documented expected outcome plus a browser-capable test seam that captures completed output and can query it after a fresh page/app context. Without that, neither successful artifact survival nor loss after restart can be claimed. No app/browser/test was run.
