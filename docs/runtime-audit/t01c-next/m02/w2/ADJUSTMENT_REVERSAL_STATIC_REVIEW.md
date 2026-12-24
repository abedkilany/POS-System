# M02-W2 manual adjustment reversal review

The existing owner-path test posts a manual adjustment, edits that same operation, and reads SQLite movement history to verify the original +5 movement, its linked -5 reversal, and the +2 replacement. It also verifies the final physical quantity and rejects a stale edit version. This supports `INV-004.reversal` without inferring behavior from neighboring actions.

This is source-only evidence and remains NOT_RUN. No test, analyzer, build, app, or Actions execution occurred.
