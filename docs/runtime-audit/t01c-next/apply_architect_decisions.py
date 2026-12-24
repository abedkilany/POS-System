#!/usr/bin/env python3
"""Apply already-reviewed T01c static acceptance decisions to the central ledger.

This tool only reconciles explicit architect decisions. It does not judge whether
the cited witness proves a requirement; that review must happen before invocation.
All decisions remain NOT_RUN. The input is JSON with a `decisions` array; every
item supplies requirement_id, manager, manager_head, witness_revision, test_path,
line, end_line, selector, and the architect's scoped reason.
"""

from __future__ import annotations

import argparse
import csv
import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parent
ACCEPTED = "ACCEPTED_NOT_RUN"
REASON_CODE = "SCOPED_DIRECT_WITNESS"


def fail(message: str) -> None:
    raise ValueError(message)


def read_json(path: Path):
    with path.open(encoding="utf-8") as stream:
        return json.load(stream)


def read_csv(path: Path):
    with path.open(newline="", encoding="utf-8") as stream:
        rows = list(csv.DictReader(stream))
    if not rows:
        fail(f"{path.name} is empty")
    return list(rows[0]), rows


def write_csv(path: Path, fields, rows) -> None:
    with path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("decision_file", type=Path)
    args = parser.parse_args()
    payload = read_json(args.decision_file)
    decisions = payload.get("decisions")
    if not isinstance(decisions, list) or not decisions:
        fail("decision file must contain a nonempty decisions array")

    req_path = ROOT / "requirements.csv"
    gaps_path = ROOT / "gaps.csv"
    evidence_path = ROOT / "evidence.json"
    summary_path = ROOT / "summary.json"
    req_fields, requirements = read_csv(req_path)
    _, gaps = read_csv(gaps_path)
    evidence = read_json(evidence_path)
    summary = read_json(summary_path)
    by_id = {row["requirement_id"]: row for row in requirements}
    if len(by_id) != len(requirements):
        fail("requirements.csv has duplicate IDs")

    seen = set()
    prepared = []
    required = {
        "requirement_id", "manager", "manager_head", "witness_revision",
        "test_path", "line", "end_line", "selector", "reason",
    }
    for decision in decisions:
        missing = required - decision.keys()
        if missing:
            fail(f"decision missing fields: {', '.join(sorted(missing))}")
        rid = decision["requirement_id"]
        if rid in seen:
            fail(f"duplicate decision: {rid}")
        seen.add(rid)
        row = by_id.get(rid)
        if row is None:
            fail(f"unknown requirement ID: {rid}")
        if row["after_status"] == ACCEPTED:
            fail(f"{rid} is already accepted")
        if row["after_status"] not in {"PARTIAL", "MISSING"}:
            fail(f"{rid} is {row['after_status']}; blocked or other states need separate resolution")
        if row["execution"] != "NOT_RUN":
            fail(f"{rid} has a non-NOT_RUN execution state")
        if decision["manager"] != row["tracking_manager"]:
            fail(f"{rid} is not owned by {decision['manager']}")
        if not re.fullmatch(r"[0-9a-f]{40}", decision["manager_head"]):
            fail(f"{rid} has an invalid manager head")
        if not re.fullmatch(r"[0-9a-f]{40}", decision["witness_revision"]):
            fail(f"{rid} has an invalid witness revision")
        line, end_line = decision["line"], decision["end_line"]
        if not isinstance(line, int) or not isinstance(end_line, int) or line < 1 or end_line < line:
            fail(f"{rid} has an invalid witness line range")
        test_path = decision["test_path"]
        if not isinstance(test_path, str) or not test_path.startswith("test/"):
            fail(f"{rid} witness path must be under test/")
        source_result = subprocess.run(
            ["git", "show", f"{decision['witness_revision']}:{test_path}"],
            cwd=ROOT.parents[2], capture_output=True, check=False,
        )
        if source_result.returncode:
            fail(f"{rid} witness file is missing from {decision['witness_revision']}: {test_path}")
        source_bytes = source_result.stdout
        if decision["selector"].encode("utf-8") not in source_bytes:
            fail(f"{rid} selector is not present in {decision['witness_revision']}:{test_path}")
        source_hash = hashlib.sha256(source_bytes).hexdigest()
        selector, reason = decision["selector"], decision["reason"]
        if not isinstance(selector, str) or not selector.strip() or not isinstance(reason, str) or not reason.strip():
            fail(f"{rid} selector and architect reason must be nonempty strings")
        if row["after_status"] not in summary["after"]:
            fail(f"{rid} status {row['after_status']} is absent from summary")
        prepared.append((row, decision, source_hash, row["after_status"], row["historical_planning_gap"] == "true"))

    for row, decision, source_hash, old_status, old_historical in prepared:
        rid = row["requirement_id"]
        reason = decision["reason"]
        witness_path = decision["test_path"]
        for field, value in {
            "after_status": ACCEPTED,
            "reason_code": REASON_CODE,
            "reason": reason,
            "architect_status": ACCEPTED,
            "architect_reason_code": REASON_CODE,
            "witness_revision": decision["witness_revision"],
            "witness_path": witness_path,
            "witness_line": str(decision["line"]),
            "witness_selector": decision["selector"],
            "after_reason_code": REASON_CODE,
            "after_reason": reason,
            "manager_disposition": ACCEPTED,
            "manager_reason": reason,
            "manager_sources": json.dumps([decision["manager_head"]], separators=(",", ":")),
            "architect_sources": json.dumps([witness_path], separators=(",", ":")),
            "witness_source_sha256": source_hash,
            "candidate_count": "0",
        }.items():
            row[field] = value
        row["historical_planning_gap"] = "false"
        case = {
            "manager": decision["manager"],
            "head": decision["manager_head"],
            "requirement_id": rid,
            "witness_ref": decision["witness_revision"],
            "test_path": witness_path,
            "selector": decision["selector"],
            "reason": reason,
            "structural_issues": [],
            "notes": "Applied an explicit architect decision; execution remains NOT_RUN.",
            "disposition": ACCEPTED,
            "line": decision["line"],
            "end_line": decision["end_line"],
            "execution": "NOT_RUN",
        }
        evidence["architect_decisions"][rid] = {
            "status": ACCEPTED,
            "reason": reason,
            "case": case,
        }
        evidence["manager_evidence"].append(case)

    remaining = sorted(
        (row for row in requirements if row["after_status"] != ACCEPTED),
        key=lambda row: row["requirement_id"],
    )
    count = len(prepared)
    summary["after"][ACCEPTED] += count
    summary["newly_accepted"] += count
    summary["net_change"] += count
    summary["open_mandatory"] -= count
    summary["accepted_percent_after"] = round(
        summary["after"][ACCEPTED] * 100 / summary["mandatory_keys"], 4
    )
    for row, _, _, old_status, old_historical in prepared:
        summary["after"][old_status] -= 1
        if old_historical:
            summary["open_historical_planning"] -= 1
        manager = row["tracking_manager"]
        summary["remaining_by_responsibility"][manager] -= 1
        summary["manager_or_architect_newly_accepted"][manager] += 1

    write_csv(req_path, req_fields, requirements)
    write_csv(gaps_path, req_fields, remaining)
    evidence_path.write_text(json.dumps(evidence, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    summary_path.write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"Applied {count} architect decision(s); all remain NOT_RUN.")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (KeyError, TypeError, ValueError, json.JSONDecodeError) as error:
        print(f"decision reconciliation failed: {error}", file=sys.stderr)
        raise SystemExit(2)
