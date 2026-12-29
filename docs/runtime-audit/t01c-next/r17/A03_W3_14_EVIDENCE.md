# A03 W3-14 — SET-012.sync

- **Result:** PARTIAL / NOT_RUN. This note traces the print profile producer,
  local consumer, and source receiver path. No transport, remote peer,
  receiver readback, or physical printer was exercised.
- **Exact fields:** `PrintSettings` persists global flags
  `showOptionsBeforePrint`, `askBeforeSalesInvoicePrint`, and
  `printSalesInvoiceAfterSave`, a printer list (`id`, `name`, `url`), and a
  document-key map. Each `PrintDocumentSettings` carries `format`,
  `printerId`, `directPrint`, and `copies`
  (`lib/models/print_settings.dart:92-169,172-238`).
- **Producer and local outbox:** The Settings printer editor begins from
  `store.runtime.profile.printSettings`, merges printers discovered from this
  machine, edits global/document values, and saves a current profile snapshot
  with `copyWith(printSettings: result)` at
  `lib/features/settings/settings_printer.dart:74-92,94-202`. The public save
  route is `_saveProfileIntent` → `updateStoreProfile`. That method serializes
  the profile, writes the `store_profile` entity and a SyncChange through
  `_persistBusinessAndSync`, persists the profile, and publishes it locally
  (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-415`). The
  event contains the profile payload; presence in a local sync stream/outbox
  establishes producer persistence only.
- **Local consumer side effect:** `PrintService.resolveSelection` reads the
  configured format, printer ID, direct-print flag, and copies for a document
  key (`lib/core/services/print_service.dart:30-59`). `printPdf` resolves the
  configured printer and may call the platform printing API for each copy
  (`:61-109`). The prior immutable witness
  `AUD-T01C-W15-009 persisted invoice print settings select configured output`
  at `test/runtime_audit_w15_device_policy_test.dart:235-254` races two same
  local profile writes, reloads the local AppStore, asserts local invoice
  selection fields, and observes a local `store_profile` event's
  `printSettings.documents[salesInvoice].printerId`. It does not deliver an
  event to a separate peer or read back a peer profile, and it does not perform
  physical printing. Configured printer `url` and ID may refer to a local
  machine; cross-device printer identity policy is not established.
- **Receiver/application source path:** The SQLite remote-change consumer's
  `store_profile` case saves the received payload to local `store_profile_v5`
  and marks the profile for refresh (`lib/core/services/sqlite_sync_state_service_methods_03.dart:134-142`).
  The AppStore remote apply path also marks `storeProfileChanged`, routes it
  through the local dirty persistence/refresh path, and notifies listeners
  (`lib/data/app_store_sync_apply_remote_changes.dart:78-80,255-308`). This is
  an available receiver path. No authorized controlled sender→receiver run or
  independent receiver readback evidence is present here, so remote
  application remains unproved.
- **Prior drawer evidence is separate:** The W15-019 drawer link/unlink
  witness (`test/runtime_audit_w15_device_policy_test.dart:522-547`) installs
  an `AccountingService` mutation listener and asserts `cash_accounting_delta`
  payload rows under `collections.cashLocations` for `device_id` link/unlink.
  That is the exact accounting-drawer delta path, not the `store_profile`
  printer settings path. It cannot certify print-settings delivery or printer
  behavior.
- **Conclusion/limit:** Local profile persistence, outbox creation, and local
  `PrintService` consumption are source-backed; W15-009 covers a local profile
  event/selection witness. Receiver code exists, but peer acceptance,
  persistence/readback, and whether a receiving device can resolve a sender's
  printer ID/URL are not established. Keep PARTIAL / NOT_RUN.
- **Continuation point:** With an approved D09 route and controlled receiver,
  send the exact store-profile print payload, independently read back all
  configured fields on the receiver, then call its `PrintService` selection
  seam with matching and absent printer IDs. Preserve the distinction between
  received profile state, selected print options, and actual physical print
  completion.
