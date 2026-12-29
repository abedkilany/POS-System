"""Verify the published T01c ledger using only its CSV and JSON artifacts."""

import csv
import json
import re
from collections import Counter
from pathlib import Path


ROOT = Path(__file__).resolve().parent
ACCEPTED = "ACCEPTED_NOT_RUN"
NOT_APPLICABLE = "NOT_APPLICABLE_OWNER_APPROVED"


def read_csv(name):
    with (ROOT / name).open(encoding="utf-8", newline="") as stream:
        return list(csv.DictReader(stream))


def read_json(name):
    return json.loads((ROOT / name).read_text(encoding="utf-8"))


def require(condition, description):
    if not condition:
        raise SystemExit(description)


def main():
    requirements = read_csv("requirements.csv")
    summary = read_json("summary.json")
    historical = read_json("historical.json")
    by_id = {row["requirement_id"]: row for row in requirements}
    require(len(by_id) == len(requirements) == summary["mandatory_keys"],
            "Requirement IDs or mandatory total do not reconcile.")

    for column, summary_key in (("launch_status", "before"), ("after_status", "after")):
        counts = Counter(row[column] for row in requirements)
        require(counts == summary[summary_key], f"{column} totals do not reconcile.")
    require(all(row["execution"] == "NOT_RUN" for row in requirements),
            "The ledger contains an unexpected execution status.")

    excluded = [row for row in requirements if row["after_status"] == NOT_APPLICABLE]
    decisions = summary.get("owner_approved_non_applicable", [])
    require({row["requirement_id"] for row in excluded} == {d["requirement_id"] for d in decisions},
            "Non-applicable owner decisions do not reconcile.")
    require(all(d.get("decision_ref") and d.get("status") == NOT_APPLICABLE for d in decisions),
            "Missing owner decision reference.")
    require(summary.get("applicable_mandatory_keys", len(requirements)) == len(requirements) - len(excluded),
            "Applicable denominator does not reconcile.")
    if excluded:
        require(round(summary["after"][ACCEPTED] * 100 / (len(requirements) - len(excluded)), 4) == summary["accepted_percent_applicable"],
                "Applicable acceptance percentage does not reconcile.")
    gaps = [row for row in requirements if row["after_status"] not in (ACCEPTED, NOT_APPLICABLE)]
    gaps.sort(key=lambda row: row["requirement_id"])
    published_gaps = sorted(read_csv("gaps.csv"), key=lambda row: row["requirement_id"])
    require(gaps == published_gaps, "Published gaps differ from the full ledger.")
    require(len(gaps) == summary["open_mandatory"], "Open mandatory total does not match.")
    historic_gaps = sum(row["historical_planning_gap"] == "true" for row in gaps)
    require(historic_gaps == summary["open_historical_planning"],
            "Open historical planning total does not match.")

    added = reopened = 0
    for row in requirements:
        key = row["requirement_id"]
        prior = row["launch_status"] == ACCEPTED
        accepted = row["after_status"] == ACCEPTED
        added += accepted and not prior
        reopened += prior and not accepted
        if accepted:
            require(
                bool(re.fullmatch(r"[0-9a-f]{40}", row["witness_revision"]))
                and row["witness_path"].startswith("test/")
                and row["witness_line"].isdigit()
                and int(row["witness_line"]) > 0
                and bool(row["witness_selector"].strip()),
                f"{key} has no complete static witness locator.",
            )
    require(added == summary["newly_accepted"], "Newly accepted total does not match.")
    require(reopened == summary["reopened_or_unanchored"], "Reopened total does not match.")
    require(added - reopened == summary["net_change"], "Net change does not match.")

    for name, key in (("before", "accepted_percent_before"), ("after", "accepted_percent_after")):
        percentage = round(summary[name][ACCEPTED] * 100 / len(requirements), 4)
        require(percentage == summary[key], f"{name} acceptance percentage does not match.")

    require(len({cell["id"] for cell in historical}) == len(historical)
            == summary["historical_cells"], "Historical cell total or IDs do not match.")
    supported = [cell for cell in historical if cell.get("related_accepted_keys")]
    require(len(supported) == summary["historical_cells_with_additional_support"],
            "Historical cells with support do not match.")
    for cell in supported:
        for key in cell["related_accepted_keys"]:
            row = by_id.get(key)
            require(row is not None and row["after_status"] == ACCEPTED
                    and row["function_id"] == cell["function_id"],
                    f"{cell['id']} does not link to an accepted witness for its function.")

    print(
        f"{len(requirements)} mandatory pairs, {summary['after'][ACCEPTED]} "
        f"statically accepted, {len(gaps)} open, {len(historical)} historical cells. "
        "Execution status remains NOT_RUN."
    )


if __name__ == "__main__":
    main()
