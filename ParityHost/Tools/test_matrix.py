#!/usr/bin/env python3
"""A run that stops early never keeps an earlier run's results (finding D147 of the 2026-11-20
verification): `write_not_runnable(..., keep_from=started)` keeps only the results this run
wrote, and a configuration starts without result files.
Run with: python3 ParityHost/Tools/test_matrix.py
"""
import datetime
import json
import pathlib
import shutil
import sys
import tempfile
import types
import unittest

TOOLS = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))
import matrix  # noqa: E402


class StaleResultTests(unittest.TestCase):
    def setUp(self):
        self.results = pathlib.Path(tempfile.mkdtemp(prefix="matrix-test-"))
        self.options = types.SimpleNamespace(directions=["ltr"], inputs=["software"], scripts=["type", "clear"])

    def tearDown(self):
        shutil.rmtree(self.results, ignore_errors=True)

    def paths(self):
        return list(matrix.cell_paths(self.results, "17.5", "iPhone 15", "light", "L", self.options))

    def write(self, path, status, date):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps({"cell": {}, "status": status, "date": date}))

    def test_an_older_pass_is_overwritten_and_this_runs_result_is_kept(self):
        started = datetime.datetime.now(datetime.timezone.utc)
        old, fresh = self.paths()
        self.write(old, "pass", "2026-01-01T00:00:00+00:00")
        self.write(fresh, "pass", (started + datetime.timedelta(seconds=5)).isoformat())
        matrix.write_not_runnable(self.results, "17.5", "iPhone 15", "light", "L", self.options, "stopped", keep_from=started)
        self.assertEqual(json.loads(old.read_text())["status"], "not-runnable")
        self.assertEqual(json.loads(old.read_text())["reason"], "stopped")
        self.assertEqual(json.loads(fresh.read_text())["status"], "pass")

    def test_a_result_without_a_readable_date_is_overwritten(self):
        started = datetime.datetime.now(datetime.timezone.utc)
        undated, broken = self.paths()
        self.write(undated, "pass", "")
        broken.parent.mkdir(parents=True, exist_ok=True)
        broken.write_text("{not json")
        matrix.write_not_runnable(self.results, "17.5", "iPhone 15", "light", "L", self.options, "stopped", keep_from=started)
        self.assertEqual(json.loads(undated.read_text())["status"], "not-runnable")
        self.assertEqual(json.loads(broken.read_text())["status"], "not-runnable")

    def test_without_keep_from_every_cell_is_written(self):
        first, second = self.paths()
        self.write(first, "pass", datetime.datetime.now(datetime.timezone.utc).isoformat())
        matrix.write_not_runnable(self.results, "17.5", "iPhone 15", "light", "L", self.options, "no runtime")
        for path in (first, second):
            data = json.loads(path.read_text())
            self.assertEqual(data["status"], "not-runnable")
            self.assertEqual(data["cell"]["script"], path.stem)
            self.assertEqual(data["cell"]["input"], "software")


if __name__ == "__main__":
    unittest.main()
