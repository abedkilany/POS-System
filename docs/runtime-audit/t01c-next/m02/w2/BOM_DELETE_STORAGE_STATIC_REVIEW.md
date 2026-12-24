# M02-W2 BOM delete storage review

The existing direct owner-path delete test reads the exact `bill_of_materials` SQLite row after an injected delete failure and after successful deletion. It verifies that the live row survives failure and that exactly one durable tombstone remains after deletion. This supports `MFG-003.physical_reads_writes`; the adjacent claims in that test are not repeated here.

This scoped evidence remains NOT_RUN. No test, analyzer, build, app, or Actions execution occurred. No owner-policy assumption was added.
