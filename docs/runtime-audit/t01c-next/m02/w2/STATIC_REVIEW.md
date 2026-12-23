# M02-W2 static witness review

## Claim

`MFG-002.cross_module` is supported by the new catalog to recipe test. The setup writes a component with catalog cost 7, changes that same catalog record to 11 through the catalog service, and then submits a recipe edit whose label and unit cost are intentionally stale. The manufacturing edit resolves the component from the catalog; the test checks the returned recipe and the independent SQLite component and recipe rows for the catalog name, component cost 11, and calculated unit cost 16.5.

## Scope and limits

The witness is source only. No test, analyzer, build, app, or Actions execution was performed. It makes no retry, atomicity, permission, inventory-posting, or sync claim. The W2 MFG-006 failure-atomicity, sync-delivery, and retry contract limits described in the manager checkpoint remain open and are outside this claim.
