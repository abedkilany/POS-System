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
    require(registry["baseline"] == matrix["baseline"], "baseline mismatch")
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
    unmapped = [x["id"] for x in functions + risks if not x["caseIds"]]
    if args.require_ready:
        require(not unmapped, "unmapped functions or risks remain")
        require(registry["acceptance"] == "READY_FOR_REVIEW",
                "registry must pass independent semantic review")
        require(registry["unknownEvidence"]["perCellOverlay"] == "RECONSTRUCTED",
                "current per-cell obligations not reconstructed")
        require(matrix["lineage"]["status"] == "REVIEWED",
                "field-level lineage not reviewed")
    print(f"STRUCTURAL_OK: {len(fids)} functions, {len(rids)} risks, "
          f"{len(unmapped)} without mapped cases; execution not assessed")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
