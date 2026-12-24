"""Check worker delivery manifests against the current T01c ledger.

This validates IDs, lane ownership, status freshness, duplicate claims, NOT_RUN,
and the shape of witness locators. It does not decide whether a witness proves
an engineering requirement.
"""

import argparse
import csv
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent


def read_ledger():
    with (ROOT / "requirements.csv").open(encoding="utf-8-sig", newline="") as stream:
        rows = list(csv.DictReader(stream))
    return {row["requirement_id"]: row for row in rows}


def witness_locator(item):
    witness = item.get("witness")
    if not isinstance(witness, dict):
        return None
    path = witness.get("test_path") or witness.get("path")
    selector = witness.get("selector")
    line = witness.get("line") or witness.get("lines") or witness.get("line_range")
    return path, selector, line


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifests", nargs="+", type=Path)
    args = parser.parse_args()
    ledger = read_ledger()
    errors = []
    checked = 0
    globally_seen = {}

    for manifest_path in args.manifests:
        try:
            document = json.loads(manifest_path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as error:
            errors.append(f"{manifest_path}: cannot read JSON: {error}")
            continue

        worker = document.get("worker") or document.get("lane")
        items = next((document.get(key) for key in ("requirements", "pairs", "items", "claims")
                      if isinstance(document.get(key), list)), None)
        if not isinstance(items, list):
            errors.append(f"{manifest_path}: no requirements/pairs/items/claims array")
            continue
        declared_size = document.get("bundle_size")
        summary = document.get("bundle_summary") or document.get("summary") or {}
        if declared_size is None and isinstance(summary, dict):
            declared_size = summary.get("bundle_size") or summary.get("pairs") or summary.get("keys")
        if declared_size is not None and declared_size != len(items):
            errors.append(f"{manifest_path}: declared bundle size {declared_size} != {len(items)} rows")

        seen = set()
        for index, item in enumerate(items, 1):
            checked += 1
            label = f"{manifest_path}:{index}"
            if not isinstance(item, dict):
                errors.append(f"{label}: item is not an object")
                continue
            key = item.get("requirement_id")
            if not isinstance(key, str) or key not in ledger:
                errors.append(f"{label}: unknown or missing requirement_id {key!r}")
                continue
            if key in seen:
                errors.append(f"{label}: duplicate requirement_id {key} within manifest")
            if key in globally_seen:
                errors.append(f"{label}: {key} overlaps {globally_seen[key]}")
            globally_seen[key] = str(manifest_path)
            seen.add(key)
            row = ledger[key]

            if item.get("axis") and item["axis"] != row["axis"]:
                errors.append(f"{label}: axis mismatch for {key}: {item['axis']} != {row['axis']}")
            if worker and row.get("tracking_lane") and row["tracking_lane"] != worker:
                errors.append(f"{label}: {key} is owned by {row['tracking_lane']}, not {worker}")
            claimed_status = item.get("current_status")
            if claimed_status and claimed_status != row["after_status"]:
                errors.append(f"{label}: stale status for {key}: manifest {claimed_status}, ledger {row['after_status']}")
            if row["after_status"] == "ACCEPTED_NOT_RUN":
                errors.append(f"{label}: {key} is already accepted in the central ledger")
            if item.get("execution", document.get("execution")) != "NOT_RUN":
                errors.append(f"{label}: execution must remain NOT_RUN for {key}")

            if not isinstance(item.get("verification_logic"), str) or not item["verification_logic"].strip():
                errors.append(f"{label}: verification_logic is missing for {key}")
            locator = witness_locator(item)
            if locator is not None:
                if not item.get("source_reference"):
                    errors.append(f"{label}: source_reference is missing for {key}")
                path, selector, line = locator
                if not isinstance(path, str) or not path.startswith("test/"):
                    errors.append(f"{label}: witness path for {key} must start with test/")
                if not isinstance(selector, str) or not selector.strip():
                    errors.append(f"{label}: witness selector is missing for {key}")
                if not (isinstance(line, int) and line > 0
                        or isinstance(line, list) and line and all(isinstance(n, int) and n > 0 for n in line)):
                    errors.append(f"{label}: witness line(s) missing for {key}")
                else:
                    repo = next((parent for parent in manifest_path.resolve().parents
                                 if (parent / "test").is_dir()), None)
                    if repo is not None and isinstance(path, str):
                        source_file = repo / path
                        if not source_file.is_file():
                            errors.append(f"{label}: witness file does not exist: {path}")
                        elif isinstance(selector, str) and selector not in source_file.read_text(encoding="utf-8", errors="replace"):
                            errors.append(f"{label}: selector not found in {path}: {selector}")

    if errors:
        print("Batch manifest structural check failed:")
        print("\n".join(f"- {error}" for error in errors))
        return 1
    print(f"{len(args.manifests)} manifest(s), {checked} unique open keys; IDs, lanes, statuses, locators, and NOT_RUN reconcile.")
    print("Structural validation only; engineering acceptance requires independent semantic review.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
