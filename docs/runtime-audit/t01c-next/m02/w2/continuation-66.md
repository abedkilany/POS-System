# M02-W2 continuation 66

**Prior head:** `6bcf406cb226c5117cf4c733c759b1327267df45`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source review only. No test, analyzer, build, application, or runtime execution. `SEC-014.restart` remains MISSING / NOT_RUN.

## SEC-014.restart source blocker

The user action `lib/features/security/login_gate_page_methods_01.dart:67-92` calls the active sync engine and branches on the resulting local suspension projection. The projection is backed by three persisted scalar keys (`lib/core/sync_unified/sync_device_state.dart:732-761`), and SQLite-backed `setString` persists via the business store before updating its mirror (`lib/core/services/local_database_service_impl_03.dart:108-117`).

Those persistence paths make restart testing applicable, but manually setting the keys and reopening the database would only test the state store. A requirement-specific restart witness must invoke the resume-status action, receive a controlled Host response, then reopen the relevant database and assert the returned suspension state and associated keys. `UnifiedSyncFactory.activeEngine` chooses concrete Direct/LAN transports without an injected response fixture (`lib/core/sync_unified/unified_auto_sync_controller.dart:121-132`). No restart postimage for this action can therefore be certified from the current seam; the row remains open.
