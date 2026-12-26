# M03 W1 production round 57 — AUX-056 updater startup gaps

- Requested model / effort: `gpt-6-luna / high`.
- Runtime model / effort: worker assignment is `gpt-6-luna / high`; environment introspection is unavailable.
- Execution state: `NOT_RUN`. No tests, analyzer, build, app, or Actions command was run.
- Ownership: `M03-W1`; current central ownership ledger `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Source snapshot reviewed: `02b8cef554d2caf26b485b6813e366963d97ee49`.
- Proposed disposition: retain `MISSING / UNRESOLVED` for all seven current open AUX-056 axes; no behavior is accepted from source-string assertions.

## Owning route and available evidence

`MainShell.initState` registers the update listener and launches `_checkForUpdates` (`lib/app_split_02.dart:90-109`). The method guards on release mode, supported platform, and in-flight state (`:127-169`), then calls `checkForUpdate`, restores or clears the downloaded installer record, and updates shell state. The IO service is Windows-only (`app_update_service_io.dart:191`), fetches and validates the manifest (`:193-207`), restores a matching installer (`:358-390`), and its installer transfer creates a raw `HttpClient` and writes to system temp (`:259-347`).

`test/runtime_audit_update_tools_test.dart:109-125` checks source text for the startup guard and helper calls; it does not drive the shell or service. The only matching behavioral test, `test/runtime_audit_t01c_m03_w1_update_windows_boundary_test.dart:11-33`, deliberately skips on Windows and checks only the unsupported-platform branch. Its SHA-256 is `86c4753a999b4a0d3d1a2c636dcbe91bb9447e34c09c6cf04638ccf696e33d0a`. Source-test SHA-256 is `c1d85acb986236c38b2057a9c26da904be99266439ac7eaa22bb8bd482657d99`. No positive release-Windows route witness is linked.

## Per-key disposition

| Requirement | Owner/lane | Old status/category | Proposed status/category | Direct source at `02b8cef...` | Missing behavioral witness |
|---|---|---|---|---|---|
| `AUX-056.normal` | M03 / M03-W1 | MISSING / UNRESOLVED | MISSING / UNRESOLVED | `app_split_02.dart:90-109, 127-150`; `app_update_service_io.dart:191-207` | Supported Windows release startup reaches the real manifest response and visible available/no-update state. |
| `AUX-056.invalid_boundary` | M03 / M03-W1 | MISSING / UNRESOLVED | MISSING / UNRESOLVED | `app_update_service_io.dart:193-207`; `app_split_02.dart:127-169` | Actual route outcomes for malformed manifest, invalid version/installer URL, and HTTP failure, including no unsafe install action. |
| `AUX-056.physical_reads_writes` | M03 / M03-W1 | MISSING / UNRESOLVED | MISSING / UNRESOLVED | `app_update_service_io.dart:259-347, 358-390`; `app_split_02.dart:150-164` | Controlled supported download, independent installer-byte/hash readback, and durable download record observation. |
| `AUX-056.cross_module` | M03 / M03-W1 | MISSING / UNRESOLVED | MISSING / UNRESOLVED | `app_split_02.dart:94-109, 134-164, 354-417` | Actual startup check updates shared status and the visible shell update action/progress path. |
| `AUX-056.retry_idempotency` | M03 / M03-W1 | MISSING / UNRESOLVED | MISSING / UNRESOLVED | `app_split_02.dart:127-169`; `app_update_service_io.dart:209-257` | Repeated startup/check with same manifest identity preserves one installer artifact and does not duplicate download/install side effects. |
| `AUX-056.concurrency` | M03 / M03-W1 | MISSING / UNRESOLVED | MISSING / UNRESOLVED | `app_split_02.dart:127-134, 195-227` | Overlapping shell checks/download attempts reach the actual service and yield one bounded request/download with stable visible state. |
| `AUX-056.restart` | M03 / M03-W1 | MISSING / UNRESOLVED | MISSING / UNRESOLVED | `app_update_service_io.dart:182, 358-390`; `app_split_02.dart:150-160` | Fresh supported service/shell instance restores the exact installer only when version/build/hash and file bytes match after reopen. |

## Concrete seam and blocker

A safe positive witness needs a Windows release-mode environment, a controlled manifest endpoint, and an isolated temp directory/artifact observer. The shell gets a singleton service, while `downloadUpdate` uses raw `HttpClient` rather than the injected `http.Client`; the existing local test cannot control a real download. A deterministic route test therefore needs either a Windows test environment with a controlled loopback transport or a separately authorized seam. Do not run tests/build or change production source in this phase. Keep all seven keys MISSING / UNRESOLVED until route-level evidence can be supplied. Source SHA-256 values: `38ec679771fe2648983ddcb7e75081891f64ff98d943b1f9b88af6bc2c205747` (`app_split_02.dart`) and `dccdf3e592ebdcd8627d0ef2487d7618c3f855c66a39c0ee34a2145cf5a4308b` (`app_update_service_io.dart`).
