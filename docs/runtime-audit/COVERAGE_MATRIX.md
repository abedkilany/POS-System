# T01b Coverage Matrix

Static mapping review is complete. The row-level case and axis matrix is in [LEGACY_CASE_REVIEW.json](LEGACY_CASE_REVIEW.json). It separates behavioral assertions, source contracts, integration routes, and supporting-only cases. All legacy and authored test declarations remain `NOT_RUN`; no PASS is claimed.

## Reviewed inventory

- Legacy declarations reviewed: 600/600.
- Legacy classifications: 440 behavioral, 135 source-contract-only, 1 integration route, 24 supporting-only.
- Legacy function links: 576; the 24 supporting-only cases have documented reasons and no claimed function mapping.
- Unsupported or dangling function/risk references: 0 under the structural validator.
- Duplicate declaration bodies: LEG-438 duplicates LEG-436; LEG-439 duplicates LEG-437.
- Previously authored T01c scenarios preserved: 374/374, all `NOT_RUN`; 67/67 risk IDs have at least one authored scenario link.

## Required applicability coverage

The matrix contains 4,596 applicability slots: 3,428 REQUIRED and 1,168 N/A. Of REQUIRED slots, 1,268 have a linked behavioral or authored case design (all NOT_RUN). The remaining 2,160 are T01c-ready gaps: 2,065 have no case link, 74 have only a source contract, and 21 have only a supporting case. See [T01C_GAPS.csv](T01C_GAPS.csv) for one actionable row per function/axis.

This matrix describes planned assertions and source contracts. It does not certify behavior, pass status, or complete runtime coverage.
