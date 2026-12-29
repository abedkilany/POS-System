# A03 W3-13 — SET-008.cross_module

- **Result:** PARTIAL / NOT_RUN. Source tracing found no production consumer
  of the five configured `DocumentNumberingSettings` prefixes. No document
  behavior or generated-output effect is claimed.
- **Settings producer:** The document settings editor reads and writes
  `invoicePrefix`, `quotePrefix`, `purchasePrefix`, `deliveryNotePrefix`, and
  `returnPrefix` as one `DocumentNumberingSettings` object, then persists it
  within `StoreProfile` (`lib/features/settings/settings_page_financial_actions.dart:574-668`).
  The settings section reads them to display values
  (`lib/features/settings/settings_page_sections.dart:317-356`). The profile
  model serializes the document-numbering object at
  `lib/models/store_profile_split_02.dart:119,485`.
- **Production consumer search:** No production code outside the settings
  editor/display and profile model reads `profile.documentNumbering` or any of
  the five prefix fields. Existing issuance paths build their own numbers:
  sales hardcode `INV-` plus a device prefix and invoice counter
  (`lib/data/app_store_sales_returns_create_sale.dart:168-172`); quotations
  hardcode `QTN-` plus a device prefix and list count
  (`lib/data/app_store_sales_returns.dart:31-35`); purchases hardcode `PO-`
  plus a device prefix and purchase counter
  (`lib/data/app_store_purchases_create.dart:89-93`); delivery notes hardcode
  `DLV-` plus a device prefix and note count
  (`lib/data/app_store_sales_returns.dart:211-215`). Purchase returns use
  `PR-` (`lib/data/app_store_purchases_return_create.dart:61-69`), and sale
  credit notes use `CN-` (`lib/data/app_store_sales_returns_create_return.dart:246-252`).
  None of these paths reads the configured prefixes. The generic
  `returnPrefix` has no identified production consumer, and the UI/model does
  not specify whether it should control purchase returns, credit notes, or
  another document type.
- **Concrete missing consumer:** Changing any of the five settings changes the
  serialized profile and the settings display, but current invoice, quote,
  purchase, delivery-note, and return creation paths do not use those values
  when assigning document numbers. The settings therefore have no demonstrated
  effect on issued documents. The intended mapping from each configurable
  prefix to an issuance function is absent; no patch is made to invent that
  mapping.
- **Continuation point:** Product ownership must define which generated
  document types each field controls, how existing sequences and migration
  behave, and whether current hardcoded formats remain defaults. Then thread
  the profile settings into the corresponding number allocators and verify
  resulting model values plus persisted/synced postimages. Until then, retain
  PARTIAL / NOT_RUN and do not assert cross-module application.
