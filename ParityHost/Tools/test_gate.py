#!/usr/bin/env python3
"""What opens and what closes the gate (finding D28 of the 2026-11-20 verification).

Builds a complete synthetic results tree for one iOS version and device (800 cells, all
"pass", each describing its own cell) in a temporary directory and runs gate.py on it, then
on the same tree with one thing wrong at a time. Run with: python3 ParityHost/Tools/test_gate.py
"""
import itertools
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import unittest

TOOLS = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))
from summarize import SPEC  # noqa: E402

OS, DEVICE = "18.6", "iPhone 15"


def slug(text):
    return text.replace(" ", "-").replace("(", "").replace(")", "")


def cells():
    axes = ("appearance", "contentSize", "direction", "input", "script")
    for values in itertools.product(*(SPEC[axis] for axis in axes)):
        identity = dict(zip(axes, values), os=OS, device=DEVICE)
        relative = pathlib.Path(f"ios-{OS}") / slug(DEVICE) / identity["appearance"] / identity["contentSize"] \
            / identity["direction"] / identity["input"] / f"{identity['script']}.json"
        yield relative, identity


class GateTests(unittest.TestCase):
    def setUp(self):
        self.root = pathlib.Path(tempfile.mkdtemp(prefix="gate-test-"))
        for relative, identity in cells():
            self.write(relative, {"cell": identity, "status": "pass"})

    def tearDown(self):
        shutil.rmtree(self.root, ignore_errors=True)

    def write(self, relative, document):
        path = self.root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(document if isinstance(document, str) else json.dumps(document))

    def gate(self, *arguments):
        run = subprocess.run([sys.executable, str(TOOLS / "gate.py"), str(self.root), *arguments],
                             capture_output=True, text=True)
        return run.returncode, run.stdout

    def first(self):
        return next(cells())

    def test_every_cell_passing_opens_the_gate(self):
        code, out = self.gate("--os", OS, "--device", DEVICE)
        self.assertEqual(code, 0, out)
        self.assertIn("the gate is open", out)

    def test_an_unknown_status_closes_the_gate(self):
        relative, identity = self.first()
        for status in ("error", "passed", "PASS"):
            self.write(relative, {"cell": identity, "status": status})
            code, out = self.gate("--os", OS, "--device", DEVICE)
            self.assertEqual(code, 1, out)
            self.assertIn("invalid-status", out)

    def test_a_null_status_closes_the_gate(self):
        relative, identity = self.first()
        self.write(relative, {"cell": identity, "status": None})
        code, out = self.gate("--os", OS, "--device", DEVICE)
        self.assertEqual(code, 1, out)
        self.assertIn("invalid-status", out)

    def test_not_applicable_closes_the_gate_on_a_cell_the_specification_does_not_exclude(self):
        for relative, identity in cells():
            if identity["script"] == "type":
                self.write(relative, {"cell": identity, "status": "not-applicable"})
        code, out = self.gate("--os", OS, "--device", DEVICE)
        self.assertEqual(code, 1, out)
        self.assertIn("not-applicable-outside-spec", out)
        self.assertIn("80 not-applicable-outside-spec", out)

    def test_an_empty_selection_closes_the_gate(self):
        code, out = self.gate("--os", "", "--device", DEVICE)
        self.assertEqual(code, 1, out)
        self.assertIn("nothing was checked", out)

    def test_an_unreadable_or_misplaced_result_closes_the_gate(self):
        relative, identity = self.first()
        self.write(relative, '{"cell": {"os": "18.6"')
        code, out = self.gate("--os", OS, "--device", DEVICE)
        self.assertEqual(code, 1, out)
        self.assertIn("unreadable", out)
        other = dict(identity, script="clear")
        self.write(relative, {"cell": other, "status": "pass"})
        code, out = self.gate("--os", OS, "--device", DEVICE)
        self.assertEqual(code, 1, out)
        self.assertIn("misplaced", out)

    def test_a_missing_failing_or_not_runnable_cell_closes_the_gate(self):
        relative, identity = self.first()
        for status in ("fail", "not-runnable"):
            self.write(relative, {"cell": identity, "status": status, "reason": "because"})
            code, out = self.gate("--os", OS, "--device", DEVICE)
            self.assertEqual(code, 1, out)
            self.assertIn(f"1 {status}", out)
        (self.root / relative).unlink()
        code, out = self.gate("--os", OS, "--device", DEVICE)
        self.assertEqual(code, 1, out)
        self.assertIn("1 missing", out)


if __name__ == "__main__":
    unittest.main()
