#!/usr/bin/env python3
"""Read-only inventory for the Ventio runtime audit registry and obligations."""
from __future__ import annotations

import collections
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
AUDIT = ROOT / "docs" / "runtime-audit"
registry = json.loads((AUDIT / "registry.json").read_text(encoding="utf-8"))
obligations = json.loads((AUDIT / "obligations.json").read_text(encoding="utf-8"))

functions = registry["functions"]
risks = registry["risks"]
cases = registry["testCases"]
legacy = [case for case in cases if case.get("kind") == "existing_test_source_declaration"]
written = [case for case in cases if case not in legacy]
slots = [axis for row in obligations["axisObligations"] for axis in row["axes"].values()]
unknown = obligations["literalUnknownLedger"]["cells"]

print(f"baseline={registry['baseline']}")
print(f"functions={len(functions)} risks={len(risks)} test_cases={len(cases)}")
print(f"legacy_cases={len(legacy)} authored_audit_cases={len(written)}")
print(f"function_classifications={dict(sorted(collections.Counter(f['class'] for f in functions).items()))}")
print(f"function_statuses={dict(sorted(collections.Counter(f['status'] for f in functions).items()))}")
print(f"legacy_review={dict(sorted(collections.Counter(c['review'] for c in legacy).items()))}")
print(f"legacy_execution={dict(sorted(collections.Counter(c['execution'] for c in legacy).items()))}")
print(f"legacy_linked={sum(bool(c['functionIds']) for c in legacy)} legacy_unlinked={sum(not c['functionIds'] for c in legacy)}")
print(f"legacy_mapping_status={dict(sorted((str(k), v) for k, v in collections.Counter(c.get('mappingStatus') or 'UNSPECIFIED' for c in legacy).items()))}")
print(f"all_case_review={dict(sorted(collections.Counter(c['review'] for c in cases).items()))}")
print(f"all_case_execution={dict(sorted(collections.Counter(c['execution'] for c in cases).items()))}")
print(f"applicability_slots={len(slots)} applicability={dict(sorted(collections.Counter(s['applicability'] for s in slots).items()))}")
print(f"unknown_ledger_cells={len(unknown)} open_unknown_cells={sum(c['status'] == 'OPEN' for c in unknown)} resolved_unknown_cells={sum(c['status'] == 'RESOLVED' for c in unknown)} unknown_status={dict(sorted(collections.Counter(c['status'] for c in unknown).items()))}")
print("legacy_by_file:")
for path, count in sorted(collections.Counter(c['path'] for c in legacy).items()):
    print(f"  {path}: {count}")
