#!/usr/bin/env python3
"""Validate the audit registry's structural integrity. No application execution."""
import argparse
import json
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "docs" / "runtime-audit"

def require(condition, message):
    if not condition:
        raise ValueError(message)

def unique(rows, key, expected):
    values = [row[key] for row in rows]
    require(len(values) == expected and len(set(values)) == expected,
            f"{key}: expected {expected} unique rows")
    return set(values)

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--require-ready", action="store_true")
    args = parser.parse_args()
    registry = json.loads((ROOT / "registry.json").read_text(encoding="utf-8"))
    matrix = json.loads((ROOT / "matrices.json").read_text(encoding="utf-8"))
    obligations = json.loads((ROOT / "obligations.json").read_text(encoding="utf-8"))
    require(registry["baseline"] == matrix["baseline"] == obligations["baseline"], "baseline mismatch")
    functions = registry["functions"]
    risks = registry["risks"]
    fids = unique(functions, "id", 383)
    rids = unique(risks, "id", 67)
    require(rids == {f"R{i:02d}" for i in range(1, 68)}, "risk ID gap")
    require(Counter(x["class"] for x in functions) ==
            {"U": 320, "B": 38, "C": 12, "P": 9, "A": 4}, "class counts")
    require(Counter(x["evidence"] for x in risks) ==
            {"D": 44, "C": 17, "Q": 6}, "risk evidence counts")
    unique(registry["legacyTestFiles"], "path", 142)
    require(sum(x["estimatedCases"] for x in registry["legacyTestFiles"]) == 615,
            "legacy count drift; document changes explicitly")
    require(sum(registry["unknownEvidence"]["vector"]) ==
            registry["unknownEvidence"]["count"], "unknown count mismatch")
    for key in ("settings", "reports"):
        for row in matrix[key]:
            require(row["functionId"] in fids, f"unknown function in {key}")
    for key in ("lifecycle", "accounting", "plannedScenarios"):
        for row in matrix[key]:
            require(set(row["functionIds"]) <= fids, f"unknown function in {key}")
            require(set(row.get("riskIds", [])) <= rids, f"unknown risk in {key}")
    cases = registry["testCases"]
    tids = {x["id"] for x in cases}
    require(len(tids) == len(cases), "duplicate test ID")
    for case in cases:
        require(set(case["functionIds"]) <= fids, "case has unknown function")
        require(set(case["riskIds"]) <= rids, "case has unknown risk")
        require(case["execution"] in {"NOT_RUN", "PASS", "FAIL", "BLOCKED"},
                "invalid execution state")
    for row in functions + risks:
        require(set(row["caseIds"]) <= tids, f"unknown case link: {row['id']}")
    axis_rows = obligations["axisObligations"]
    require(unique(axis_rows, "functionId", 383) == fids, "axis function coverage")
    axes = set(registry["axes"])
    require(len(axes) == 12, "axis definition count")
    for row in axis_rows:
        require(set(row["axes"]) == axes, "axis gap: " + row["functionId"])
        for axis in row["axes"].values():
            require(axis["applicability"] in {"PENDING", "REQUIRED", "N/A"}, "axis state")
            require(set(axis["caseIds"]) <= tids, "axis case link")
            if axis["applicability"] == "N/A":
                require(axis["reason"] and axis["evidence"], "unjustified N/A")
    ledger = obligations["literalUnknownLedger"]
    unknowns = ledger["cells"]
    unique(unknowns, "id", 331)
    open_cells = [cell for cell in unknowns if cell["status"] == "OPEN"]
    resolved_cells = [cell for cell in unknowns if cell["status"] == "RESOLVED"]
    require(len(open_cells) == ledger["count"], "open residual cell count mismatch")
    require([sum(x["field"] == f for x in open_cells) for f in "EGIWTODR"] ==
            ledger["enumeratedVector"], "open residual vector drift")
    require(ledger["reportedVector"] == registry["unknownEvidence"]["vector"],
            "reported vector mismatch")
    for cell in unknowns:
        require(cell["functionId"] in fids and cell["id"] ==
                cell["functionId"] + "." + cell["field"], "invalid cell")
        require(cell["status"] in {"OPEN", "RESOLVED"}, "invalid cell status")
        if cell["status"] == "OPEN":
            require(cell.get("resolution") is None, "open cell has a resolution")
        else:
            require(bool(cell.get("resolution")) and bool(cell.get("evidence")),
                    "resolved cell lacks evidence")
        require(set(cell["caseIds"]) <= tids, "cell case link")
    for case in cases:
        for fid in case["functionIds"]:
            require(case["id"] in next(x["caseIds"] for x in functions if x["id"] == fid),
                    "missing reverse function case link")
        for rid in case["riskIds"]:
            require(case["id"] in next(x["caseIds"] for x in risks if x["id"] == rid),
                    "missing reverse risk case link")
    unmapped = [x["id"] for x in functions + risks if not x["caseIds"]]
    if args.require_ready:
        require(not unmapped, "unmapped functions or risks remain")
        require(ledger["status"] == "RECONCILED" and
                ledger["enumeratedVector"] == ledger["reportedVector"],
                "residual W/T discrepancy unresolved")
        for row in axis_rows:
            for axis in row["axes"].values():
                require(axis["applicability"] != "PENDING", "axis not adjudicated")
                if axis["applicability"] == "REQUIRED":
                    require(axis["caseIds"], "required axis lacks case")
        for cell in unknowns:
            require(cell["status"] == "RESOLVED" and cell["resolution"] and cell.get("evidence"),
                    "residual field not resolved: " + cell["id"])
        require(registry["acceptance"] == "READY_FOR_REVIEW",
                "registry must pass independent semantic review")
        require(registry["unknownEvidence"]["perCellOverlay"] == "RECONSTRUCTED",
                "current per-cell obligations not reconstructed")
        require(matrix["lineage"]["status"] == "REVIEWED",
                "field-level lineage not reviewed")
    print(f"STRUCTURAL_OK: {len(fids)} functions, {len(rids)} risks, "
          f"{len(unmapped)} without mapped cases; {len(open_cells)} unknown cells open; execution not assessed")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
