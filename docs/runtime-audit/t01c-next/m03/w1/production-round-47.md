# M03 W1 production round 47 — AUX-032 update route review

- Requested model / effort: `gpt-6-luna / high`.
- Runtime model / effort: the worker was assigned `gpt-6-luna / high`; environment-side introspection is unavailable.
- Execution state: `NOT_RUN`. No test, analyzer, build, app, or Actions command was run.
- Ownership: `M03-W1`; current central scope at `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Source snapshot reviewed: `02b8cef554d2caf26b485b6813e366963d97ee49` (the pinned central ledger's source revision).
- Proposed disposition: retain `MISSING / UNRESOLVED` for all four keys below. This static review does not claim a witness or acceptance.

## Shared source and available test

`lib/features/settings/settings_page_sections.dart:285-311` mounts `_WindowsUpdateStatusCard` in the Settings/About content. The widget hides itself when `AppUpdateService.isSupported` is false (`settings_page_update_widgets.dart:250`) and exposes check/download actions at lines 344-375. `_check` calls `fetchLatest`, restores a downloaded installer path, and updates visible status (`settings_page_update_widgets.dart:85-142`). `_downloadUpdate` calls the service and stores the returned path in widget state (`settings_page_update_widgets.dart:144-190`). The IO service is Windows-only (`app_update_service_io.dart:191`); manifest read and validation are at lines 193-207, and installer download rejects unsupported platforms at lines 259-279.

The only matching existing test is `test/runtime_audit_t01c_m03_w1_update_windows_boundary_test.dart`. It explicitly skips Windows, verifies the unsupported-platform no-request and throw behavior only, and does not drive the Settings route. Its SHA-256 is `86c4753a999b4a0d3d1a2c636dcbe91bb9447e34c09c6cf04638ccf696e33d0a`. The production source SHA-256 values at this snapshot are `c7ef22ed87a02defb71eae07c33398b72be1c29047b138030943ee4c77d58c51` (`settings_page_update_widgets.dart`), `dccdf3e592ebdcd8627d0ef2487d7618c3f855c66a39c0ee34a2145cf5a4308b` (`app_update_service_io.dart`), and `86eb20e677cfed8b086d74c5d970b4cdb6cab5652c8ff2f207e55b345a68f37e` (`settings_page_sections.dart`).

## Per-key disposition

| Requirement | Owner/lane | Old status/category | Proposed status/category | Direct source and lines | Rationale and remaining evidence |
|---|---|---|---|---|---|
| `AUX-032.normal` | M03 / M03-W1 | MISSING / UNRESOLVED | MISSING / UNRESOLVED | `02b8cef...`: `settings_page_sections.dart:285-311`; `settings_page_update_widgets.dart:85-142, 250, 344-375`; `app_update_service_io.dart:191-207` | The existing test only exercises the unsupported non-Windows guard. It does not prove manifest discovery through the visible Settings route or successful update status. A supported Windows fixture with a controlled manifest is still needed; no test execution is claimed. |
| `AUX-032.permissions` | M03 / M03-W1 | MISSING / UNRESOLVED | MISSING / UNRESOLVED | `02b8cef...`: `settings_page_sections.dart:285-311`; `settings_page_update_widgets.dart:250, 344-375` | The About card is the user action surface, but the available witness does not construct it with an authorized or restricted actor and does not inspect permission-gated visibility/access. Required: drive the actual Settings route with the indexed actor grants and assert whether the check/download action is available or denied, including side effects. |
| `AUX-032.physical_reads_writes` | M03 / M03-W1 | MISSING / UNRESOLVED | MISSING / UNRESOLVED | `02b8cef...`: `settings_page_update_widgets.dart:85-142, 144-190`; `app_update_service_io.dart:259-279, 358-390` | The current boundary test asserts an empty HTTP request list only on unsupported platforms. No supported-route download reads the installer back from its output path or independently checks its bytes. Required: route-level download with controlled bytes and an independent readback/hash of the installer artifact, plus any actual manifest request asserted. |
| `AUX-032.restart` | M03 / M03-W1 | MISSING / UNRESOLVED | MISSING / UNRESOLVED | `02b8cef...`: `settings_page_update_widgets.dart:85-125, 144-190`; `app_update_service_io.dart:358-390` | Existing test has no file-backed artifact or fresh widget/service reopen. Required: successful supported-platform download, fresh card/service instance, and independent recovery of the same version/path/artifact bytes after recreation. The current non-Windows-only test cannot establish this. |

## Limits and next step

No production seam or platform setting was changed. The supported download path uses `dart:io` `HttpClient` and `Directory.systemTemp`; the existing injectable `http.Client` controls the manifest service call but not that installer transfer. A deterministic positive download witness therefore needs a Windows test environment with a controlled local transport/filesystem seam, or a separately authorized production seam. Preserve these four open keys until that prerequisite exists and the actual route witness is reviewed.
