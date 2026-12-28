# A02 W1 progress

- `R12-B1-03` / `INV-003.invalid_boundary`: no direct UI caller exists. `SettingsPage._inventoryCostingCard` renders Unified Batch as fixed/locked and has no mutation callback; `rg` finds no `setInventoryCostingMethod` call under `lib/features/`. The public inventory port delegates to `AppStore.setInventoryCostingMethod`; its production guard rejects non-Batch methods when SQLite is authoritative. Therefore this invalid-boundary axis is not reachable through the indexed Settings route. No route test or source change was added. Static review only; runtime remains `NOT_RUN`.
