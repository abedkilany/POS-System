# M02-W2 continuation 67

**Prior head:** `43263b6e69a9bfa720cf830ce39b8510c5713612`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source review only. No test, analyzer, build, application, or runtime execution. `SEC-014.sync` remains MISSING / NOT_RUN.

## SEC-014.sync source map

The LoginGate action calls the active sync engine and reports whether the local suspended projection cleared (`lib/features/security/login_gate_page_methods_01.dart:67-92`). Source review found these transport branches:

- Direct control-plane handling decodes `suspended` / `authorized`; a suspended response calls `markSuspendedByHost`, while an accepted response calls `clearSuspendedByHost` (`lib/core/services/direct_control_plane_service_methods_03.dart:194-203`).
- LAN handling recognizes a suspended response and marks local suspension (`lib/core/services/lan_sync_service_io_methods_03.dart:199-204`). Its successful pull path applies authoritative changes, saves the cursor, sends a Host ACK, and then clears local suspension (`lan_sync_service_io_methods_04.dart:140-160`). Its successful push path decodes `ackIds` and records push acknowledgement (`lan_sync_service_io_methods_03.dart:304-314`).

These references map relevant payload and ACK source paths but do not independently prove their exact contents, the receiving Host outcome, or durable local suspension keys for the LoginGate action. The concrete transport is not injected at the UI seam. No behavioral witness was added or executed; the row remains open.
