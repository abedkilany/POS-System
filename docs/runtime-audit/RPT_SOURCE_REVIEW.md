# RPT source review notes (T01a)

Evidence target: baseline `02b8cef554d2caf26b485b6813e366963d97ee49`. The review classifies source scope and applicability. Report contents, formulas, ledger reconciliation and UI outcomes have not been executed or accepted.

## Financial and ledger reports

- **RPT-001–005:** trial balance, income statement, balance sheet, cash flow and tax screens invoke bounded date/range queries in `accounting_page_financial_statements.dart` and `accounting_page_cash_tax_reports.dart`, backed by `accounting_service_ledger_reports.dart`. Input/date boundaries and formula checks apply; service/report reads do not post financial mutations. Balance sheet, cash flow, tax, and source-derived report families cross accounting and operating transaction boundaries as indexed. Retained ledger lineage and period/role history obligations remain unverified.
- **RPT-006/007:** general ledger filters and journal summary/details read journal entries/lines, status, source and reversal references (`accounting_service_ledger_reports.dart#L3-L337`). RPT-007 cross-module lineage is REQUIRED because journal references originate in distinct business modules. Neither operation changes the referenced entries.
- **RPT-008/009:** customer/supplier aging query posted unreversed journal lines and derive as-of balances (`accounting_aging_service.dart#L19-L90`). Cross-domain customer/supplier settlement history and date cutoffs apply. No report mutation is shown.
- **RPT-010–012:** cash/bank movement, drawer variance and transfer audit are loaded via the advanced-accounting report service (`accounting_page_advanced.dart#L25-L60`; cash report UI `accounting_page_cash_tax_reports.dart#L14-L68`). These are report reads of cash locations, transfers, drawers and ledger data; they do not create or reverse those records.
- **RPT-013–016:** inventory valuation, manufacturing cost/waste and count variance are report queries (`accounting_service_inventory_reports.dart#L3-L273`). The source derives quantities and valuations and filters manufacturing/count state; inventory/manufacturing cross-domain boundaries and arithmetic apply. The output does not post stock or journal movements.

## Operational, dashboard and output routes

- **RPT-017:** reports snapshot derives sales, purchase, expenses, stock, cash, aging and income metrics (`reports_snapshot_service.dart#L46-L280`). Cross-module calculations and date/empty boundaries apply. It maintains in-memory summary/future caches; this is not durable business state or application sync. Cache refresh/concurrency obligations stay applicable and existing in-flight revision scenarios remain unexecuted.
- **RPT-018:** operational summary print builds lines from the report snapshot and invokes `SimpleReportPdfService.printReport` (`reports_page.dart#L20-L40`). Calculation and output failure/empty boundaries apply; business-state reversal, restart persistence and application data sync do not apply. External printer delivery remains unobserved.
- **RPT-019:** selected accounting report print uses the current report view data and print service. It reads/exports report output without posting accounting state; external output completion remains unobserved.
- **RPT-020:** dashboard snapshot composes sales, purchases, expenses, cash, inventory, income and aging metrics (`dashboard_snapshot_service_methods_01.dart#L1-L460`). Cross-module calculations and in-flight cache refresh concurrency apply. Dashboard reads do not mutate source business data or sync it.
- **RPT-021/022:** cash-location balances and open drawers are loaded by advanced-accounting report queries and rendered as monitoring panels (`accounting_page_advanced.dart#L25-L60`, `#L130-L137`). They read/aggregate existing accounting state and do not execute cash operations.
- **RPT-023:** the registry label was corrected to “View and manage chart of accounts.” The page includes create/edit/activate/deactivate/delete handlers (`accounting_page_chart_of_accounts.dart#L68-L460`); SQLite service validates code/type/parent and protected/used accounts, writes account rows, invalidates caches and writes audit logs (`accounting_service_accounts_settings.dart#L19-L250`). These are persistent local accounting mutations, unlike report observers. Their applicable validation, cross-module history, retry/concurrency, atomicity, reversal and restart boundaries are retained. The service does not record application data-sync changes. The historical R unknown remains OPEN under OD-013 because accepted same-ID reversal semantics are not specified by source.

## Residuals

All 23 RPT functions were source-reviewed. 157 applicability cells were dispositioned for report/read/output paths; RPT-023's mutation boundaries were corrected to the actual chart page. Four read/output-only historical R cells (RPT-017/018/019/020) were individually resolved N/A. RPT-023.R remains OPEN. T01a remains open; report calculations and assertions remain unexecuted.

## Evidence-field reconciliation

Added direct report/service evidence for RPT-001/002/004/005 database-read and cross-domain findings and RPT-006 general-ledger query/lineage. Reclassified RPT-006 failure_atomicity to N/A because the bounded view performs reads/display only and has no persistent mutation or external durable output boundary. Report arithmetic remains unexecuted.
