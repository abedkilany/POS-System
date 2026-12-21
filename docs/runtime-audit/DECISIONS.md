# T01a / T01b decisions and blockers

## Evidence rules

- The current checkout is pinned to the registry's baseline commit for source review. Registry entries and issue comments are indexes and provenance, not substitutes for the code at the pinned source lines.
- A static link or declaration is not a verified behavioral outcome. Existing case execution remains `NOT_RUN`.
- Do not resolve product policy by assumption. When code establishes reachable behavior but not the intended policy, record the exact function/cell, source evidence, competing outcomes, and owner dependency.
- N/A requires a source-backed explanation of why the axis does not apply to that bounded operation. Missing tests, missing evidence, or unavailable policy do not justify N/A.

## Current unresolved items

At the baseline reconciliation, 2,591 applicability cells remain `PENDING` and all 331 literal-unknown cells remain `OPEN`. Their presence is unresolved work, not owner decisions yet. Each must first be examined against its indexed function and actual source. Only source-insufficient policy questions should be escalated after independent code and test review is complete.

The registry's 600 legacy cases are all marked `PENDING` and `NOT_RUN`; 253 have no function link. Existing 51 `STATIC_LIMITED` and 3 `SUPPORTING_ONLY` mapping annotations are provisional, not reviewed decisions. No acceptance is inferred from current links.
