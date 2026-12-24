# M02-W2 manual adjustment permission review

The existing direct owner-path test uses a view-only actor, asserts that `inventoryCorrectionsManage` is absent, invokes `adjustStock`, and expects denial. It checks the existing stock quantity and asserts no adjustment movement or journal is created. This supports `INV-004.permissions`; it does not claim normal authorized behavior or unrelated count semantics.

The evidence is source-only and remains NOT_RUN. No test, analyzer, build, app, or Actions execution occurred.
