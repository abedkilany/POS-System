# T01b Coverage Matrix

Static mapping review is complete. The row-level case and axis matrix is in [LEGACY_CASE_REVIEW.json](LEGACY_CASE_REVIEW.json). It separates behavioral assertions, source contracts, integration routes, and supporting-only cases. All legacy and authored test declarations remain `NOT_RUN`. No PASS is claimed.

## Reviewed inventory

- Legacy declarations reviewed: 600/600.
- Legacy classifications: 451 behavioral, 144 source-contract-only, 4 integration routes, 1 supporting.
- Legacy function links: 576; 24 are documented supporting-only cases with no claimed function mapping.
- Unsupported or dangling function/risk references: 0 under the structural validator.
- Duplicate declaration bodies: LEG-438 duplicates LEG-436; LEG-439 duplicates LEG-437.
- Previously authored T01c scenarios preserved: 374/374, all `NOT_RUN`; 67/67 risk IDs have at least one authored scenario link.
- Authored scenarios independently classified as source-contract-only: 148. They remain useful architecture checks, with no behavioral coverage credit by themselves.

## Required applicability coverage

The matrix contains 4,596 applicability slots: 3,428 REQUIRED and 1,168 N/A. Of REQUIRED slots, 972 have a linked behavioral or authored case design (all NOT_RUN). The remaining 2,456 are actionable T01c gaps: 2,065 have no case link, 370 have only source-contract cases, and 21 have only supporting cases. See [T01C_GAPS.csv](T01C_GAPS.csv) for one row per uncovered function/axis.

This matrix describes planned assertions and source contracts. It does not certify behavior, pass status, or complete runtime coverage.
