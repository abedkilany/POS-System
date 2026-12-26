# SET-008.cross_module — exact downstream consumer blocker

## Current disposition

- **Requirement/owner/lane:** `SET-008.cross_module` / M02 / M02-W3
- **Central row:** `PARTIAL / UNRESOLVED` at `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`
- **Candidate category:** `PARTIAL / UNRESOLVED`; no status change is proposed.
- **Execution:** static source review only; no test, analyzer, build, app, or Actions command was run.

## Concrete source evidence

`DocumentNumberingSettings.invoicePrefix` is declared, serialized, and restored in `lib/models/store_profile_split_01.dart:177-226`. The settings UI reads it and writes an edited value in `lib/features/settings/settings_page_financial_actions.dart:575-666`. A production-tree search for `invoicePrefix`, `prefix.*invoice`, invoice-number generators, and `invoiceNumber` found no non-settings production call site that applies this setting when creating an invoice or receipt. Existing tests store and reload the profile field, but those assertions do not establish a downstream consumer.

The indexed production tree therefore does not provide a supported route from the edited profile value to generated document output. There is no concrete owner route on which to add the requested cross-module oracle without inventing semantics or changing production source.

## Named next dependency

The next dependency is an owner-confirmed document-numbering contract and a source path for the intended invoice/receipt consumer (or confirmation that the profile setting is currently display-only). Once that consumer is identified, the witness should compare preview numbering and persisted invoice/receipt numbering under the same updated profile value. Until then this key remains unresolved.
