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

    def test_a_result_dated_as_the_host_writes_it_is_kept(self):
        # The host's ISO8601DateFormatter ends in "Z", which `fromisoformat` refuses before 3.11.
        started = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)
        old, fresh = self.paths()
        self.write(old, "fail", "2026-01-01T00:00:00Z")
        self.write(fresh, "fail", (started + datetime.timedelta(seconds=5)).strftime("%Y-%m-%dT%H:%M:%SZ"))
        matrix.write_not_runnable(self.results, "17.5", "iPhone 15", "light", "L", self.options, "stopped", keep_from=started)
        self.assertEqual(json.loads(old.read_text())["status"], "not-runnable")
        self.assertEqual(json.loads(fresh.read_text())["status"], "fail")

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


class RefusedRunnerTests(unittest.TestCase):
    """A configuration is run again only when its log shows that no test code ran."""

    REFUSED = (
        "Testing failed:\n\tSimulator device failed to launch dev.ztron.searchengine.parityhost.uitests.xctrunner.\n"
        "\tParityHostUITests-Runner encountered an error (Failed to install or launch the test runner. "
        "(Underlying Error: The request was denied by service delegate (SBMainWorkspace) for reason: Busy\n"
        "** TEST EXECUTE FAILED **\n"
    )

    def test_a_runner_refused_at_launch_is_run_again(self):
        self.assertTrue(matrix.runner_was_refused(self.REFUSED))

    def test_a_run_that_reported_is_not(self):
        self.assertFalse(matrix.runner_was_refused(self.REFUSED + "ZTRON_PARITY: 55 cells compared, 16 failed\n"))

    def test_a_bundle_that_stopped_part_of_the_way_is_not(self):
        self.assertFalse(matrix.runner_was_refused("Test Case '-[ParityMatrixUITests testMatrix]' started.\n** TEST EXECUTE FAILED **\n"))


class SettledStateTests(unittest.TestCase):
    def states(self, *sequence):
        remaining = list(sequence)
        return lambda udid: remaining.pop(0) if len(remaining) > 1 else remaining[0]

    def test_a_simulator_that_is_shutting_down_is_waited_for(self):
        slept = []
        state = matrix.settled_state("X", read=self.states("Shutting Down", "Shutting Down", "Shutdown"), sleep=slept.append)
        self.assertEqual(state, "Shutdown")
        self.assertEqual(slept, [2, 2])

    def test_a_booted_simulator_is_not(self):
        slept = []
        self.assertEqual(matrix.settled_state("X", read=self.states("Booted"), sleep=slept.append), "Booted")
        self.assertEqual(slept, [])

    def test_the_wait_ends(self):
        slept = []
        self.assertEqual(matrix.settled_state("X", wait=6, read=self.states("Shutting Down"), sleep=slept.append), "Shutting Down")
        self.assertEqual(slept, [2, 2, 2])


if __name__ == "__main__":
    unittest.main()
