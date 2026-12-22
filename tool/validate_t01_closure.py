#!/usr/bin/env python3
"""Read-only static acceptance audit for T01a/T01b registry records."""
import csv
import json
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
AUDIT = ROOT / "docs" / "runtime-audit"

def require(value, message):
    if not value:
        raise ValueError(message)

registry = json.loads((AUDIT / "registry.json").read_text(encoding="utf-8"))
obligations = json.loads((AUDIT / "obligations.json").read_text(encoding="utf-8"))
review = json.loads((AUDIT / "LEGACY_CASE_REVIEW.json").read_text(encoding="utf-8"))
cases = registry["testCases"]
legacy = [case for case in cases if case["id"].startswith("LEG-")]
authored = [case for case in cases if case["id"].startswith("AUD-")]
axes = [axis for row in obligations["axisObligations"] for axis in row["axes"].values()]
unknown = obligations["literalUnknownLedger"]["cells"]
require(len(registry["functions"]) == 383, "function count")
require(all(function["applicability"] == "REQUIRED" and function.get("applicabilityReviewStatus") == "ADJUDICATED" for function in registry["functions"]), "function applicability summary")
require(len(axes) == 4596, "applicability slot count")
require(not any(axis["applicability"] == "PENDING" for axis in axes), "pending applicability")
require(all(axis.get("reason") and axis.get("evidence") for axis in axes), "unsupported applicability evidence")
require(len(unknown) == 331 and all(c["status"] == "RESOLVED" and c.get("resolution") and c.get("evidence") for c in unknown), "unknown-cell closure")
partial_unknown = [cell for cell in unknown if cell.get("reviewStatus") == "RESOLVED_PARTIAL"]
require(len(partial_unknown) == 298 and all(cell.get("ownerDisposition") == "RESOLVED_PARTIAL_UNDER_APPROVED_OWNER_POLICY" for cell in partial_unknown), "partial unknown disposition census")
require(all("This cell remains OPEN" not in cell["resolution"] and "Leave OPEN" not in cell["resolution"] for cell in partial_unknown), "partial disposition wording conflict")
require(len(legacy) == len(review["cases"]) == 600, "legacy review census")
require(all(case["review"] == "REVIEWED_STATIC_CONTENT" for case in legacy), "unreviewed legacy cases")
require(all(case.get("mappingReview") in {"MAPPED_SCOPE_REVIEWED", "SUPPORTING_ONLY_REVIEWED"} for case in legacy), "unclassified legacy mapping")
require(all(set(case["functionIds"]) <= {f["id"] for f in registry["functions"]} for case in cases), "dangling function reference")
require(all(set(case["riskIds"]) <= {r["id"] for r in registry["risks"]} for case in cases), "dangling risk reference")
require(all(case["execution"] == "NOT_RUN" for case in cases), "unexpected execution claim")
review_authored = review["authoredAuditScenarios"]["cases"]
require(len(authored) == len(review_authored) == review["authoredAuditScenarios"]["count"], "authored scenario census")
require(
    {case["id"] for case in authored} == {case["caseId"] for case in review_authored},
    "authored scenario registry/review mismatch",
)
require(review["riskCoverageCount"] == 67 and all(review["riskCoverage"].get(f"R{i:02d}") for i in range(1, 68)), "risk coverage index")
require(len(review["coverageMatrix"]["rows"]) == 4596, "coverage matrix slot count")
authored_source_only = {
    case["caseId"] for case in review["authoredAuditScenarios"]["cases"]
    if case.get("coverageClaimType") == "SOURCE_CONTRACT_ONLY"
}
require(len(authored_source_only) == review["authoredAuditScenarios"]["sourceContractOnlyCount"], "authored source-contract census")
require(all(not authored_source_only.intersection(row["behavioralOrAuthoredCaseIds"]) for row in review["coverageMatrix"]["rows"]), "source contracts counted as behavioral coverage")
required_gap_keys = {
    (row["functionId"], row["axis"]) for row in review["coverageMatrix"]["rows"]
    if row["applicability"] == "REQUIRED" and row["coverageStatus"] != "PLANNED_NOT_RUN"
}
gaps = list(csv.DictReader((AUDIT / "T01C_GAPS.csv").open(encoding="utf-8")))
require(len(gaps) == len(required_gap_keys), "T01c actionable gap coverage")
require({(row["function_id"], row["axis"]) for row in gaps} == required_gap_keys, "T01c gap key mismatch")
require(len(gaps) == review["t01cGapList"]["gapCount"], "T01c gap export count")
require(
    registry["phaseStatus"] in (
        {"T01a": "CLOSED_STATIC", "T01b": "CLOSED_STATIC", "T01c": "READY_FOR_EXECUTION"},
        {"T01a": "CLOSED_STATIC", "T01b": "CLOSED_STATIC", "T01c": "IN_PROGRESS"},
    ),
    "phase status",
)
print(f"T01_CLOSURE_STATIC_OK functions=383 applicability=4596 pending=0 unknown_open=0 legacy_reviewed=600 unclassified=0 authored={len(authored)} source_contract_only={len(authored_source_only)} risk_ids=67 t01c_gaps={len(gaps)} execution=NOT_RUN")
