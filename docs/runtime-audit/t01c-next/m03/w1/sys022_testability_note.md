# M03-W1 SYS-022 testability note

Status effect: none. This is a testability observation only; no requirement status or acceptance decision changes.

The SYS-022 source route is `SettingsPage`'s Direct pairing-code action in `settings_page_sync_pairing_actions.dart`. The action calls `UnifiedSyncFactory.directEngine(widget.store).createPairingCode(...)`, then persists the returned code and expiry in `LocalDatabaseService`.

The factory signature accepts Direct settings and an `http.Client`, but the current implementation constructs a cached `DirectSyncTransportAdapter(store)` without forwarding either argument. The adapter creates its own `DirectPeerPairingService` and, after the control-plane HTTP response, starts the Host signaling/WebRTC listener before returning the code to the SettingsPage. This means a fake HTTP client cannot currently be supplied through the actual SettingsPage path, and a local fake endpoint must also satisfy the listener's websocket/peer readiness path.

Under the test-only lane restriction, a direct service witness would not exercise the indexed SettingsPage action or its local code persistence, while the actual UI path has no injectable control-plane seam. SYS-022 physical-read and cross-module paths therefore remain unverified by this lane. An app-side testability seam or an existing end-to-end fake signaling harness would be needed to construct those witnesses. Execution remains NOT_RUN.
