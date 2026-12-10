#!/usr/bin/env python3
"""The gate of milestone 4: section 15.7 thresholds on the full 12.5 matrix.

Exits 0 only when every cell of the matrix, for the iOS versions and devices asked for, has a
readable result whose status is "pass". Nothing else opens the gate: a cell that failed, could
not run, was never attempted, has a result that cannot be read or that does not describe the
cell at its path, or carries a status other than the four the harness writes, all keep it
closed; so does an empty selection. "not applicable" is accepted only for the cells the
specification itself excludes (12.5: the tokenCopying(.enabled) cell), and no script of the
matrix exercises tokenCopying, so today no cell may be not applicable.

Usage: Tools/gate.py RESULTS_DIR [--os 17.5,18.6] [--device "iPhone 15"]
"""
import argparse
import itertools
import json
import pathlib
import sys

from summarize import SPEC

# The statuses the harness writes (ParityResult.swift, matrix.py).
KNOWN_STATUSES = ("pass", "fail", "not-runnable", "not-applicable")
# Scripts whose cells the specification marks not applicable (12.5): none of the ten.
SPEC_EXCLUDED_SCRIPTS = frozenset()
AXES = ("appearance", "contentSize", "direction", "input", "script")


def slug(text):
    return text.replace(" ", "-").replace("(", "").replace(")", "")


def verdict(path, identity):
    """(status, reason) of one cell; a status other than "pass" and an allowed "not-applicable" blocks."""
    if not path.exists():
        return "missing", "no result file"
    try:
        data = json.loads(path.read_text())
    except (OSError, ValueError) as error:
        return "unreadable", f"unreadable result file ({error})"
    if not isinstance(data, dict) or not isinstance(data.get("cell"), dict) or "status" not in data:
        return "malformed", "result file without a cell and a status"
    status = data["status"]
    if not isinstance(status, str) or status not in KNOWN_STATUSES:
        return "invalid-status", f"status {status!r} is not one of {', '.join(KNOWN_STATUSES)}"
    recorded = data["cell"]
    mismatched = [key for key, value in identity.items() if recorded.get(key) != value]
    if mismatched:
        return "misplaced", "the result describes another cell (" + ", ".join(f"{key}={recorded.get(key)!r}" for key in mismatched) + ")"
    if status == "not-applicable" and identity["script"] not in SPEC_EXCLUDED_SCRIPTS:
        return "not-applicable-outside-spec", "not applicable, but the specification does not exclude this cell"
    return status, data.get("reason") or ""


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("results")
    parser.add_argument("--os", default=",".join(SPEC["os"]))
    parser.add_argument("--device", action="append", help="repeatable; default: every device of the matrix")
    options = parser.parse_args()
    results = pathlib.Path(options.results)
    versions = [part.strip() for part in options.os.split(",") if part.strip()]
    devices = options.device or SPEC["device"]
    if not versions or not devices:
        print("no iOS version or no device selected: nothing was checked\n\nthe gate is closed")
        return 1

    counts = {}
    examples = {}
    for version in versions:
        for device in devices:
            for values in itertools.product(*(SPEC[axis] for axis in AXES)):
                identity = dict(zip(AXES, values), os=version, device=device)
                path = (results / f"ios-{version}" / slug(device) / identity["appearance"] / identity["contentSize"]
                        / identity["direction"] / identity["input"] / f"{identity['script']}.json")
                status, reason = verdict(path, identity)
                counts[status] = counts.get(status, 0) + 1
                if status != "pass" and not (status == "not-applicable"):
                    examples.setdefault(status, []).append(f"{path.relative_to(results) if path.exists() else path.name}: {reason}")

    total = sum(counts.values())
    print(f"{total} cells: " + ", ".join(f"{count} {status}" for status, count in sorted(counts.items(), key=lambda item: -item[1])))
    for status, lines in examples.items():
        print(f"\n{status} ({len(lines)}):")
        for line in lines[:20]:
            print("  " + line[:300])
        if len(lines) > 20:
            print(f"  ...and {len(lines) - 20} more")
    passes = counts.get("pass", 0) + counts.get("not-applicable", 0)
    blocked = total - passes
    if total == 0 or blocked:
        print(f"\nthe gate is closed: {blocked} of {total} cells are not passes")
        return 1
    print("\nthe gate is open")
    return 0


if __name__ == "__main__":
    sys.exit(main())
