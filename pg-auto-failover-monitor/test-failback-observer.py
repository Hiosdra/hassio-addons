"""Monotonic failback window tests with the deployment's real timing constants."""

import runpy
from pathlib import Path
import subprocess
import time
import unittest
from unittest.mock import Mock, patch

observer = runpy.run_path(str(Path(__file__).with_name("failback-observer.py")))
StabilityWindow = observer["StabilityWindow"]
MonitorSample = observer["MonitorSample"]
PAIR = (1, 2, 4, "primary-time", "secondary-time", 10)
NEW_EVENT = (1, 2, 4, "primary-time", "secondary-time", 11)


class FailbackWindowTest(unittest.TestCase):
    def test_requires_full_five_minutes(self):
        window = StabilityWindow()
        for seconds in range(0, 300, 5):
            self.assertEqual(window.observe(PAIR, seconds), "tracking")
        self.assertEqual(window.observe(PAIR, 300), "eligible")

    def test_a_failed_probe_restarts_the_window(self):
        window = StabilityWindow()
        for seconds in range(0, 300, 5):
            window.observe(PAIR, seconds)
        self.assertEqual(window.observe(None, 300), "waiting")
        for seconds in range(305, 605, 5):
            self.assertEqual(window.observe(PAIR, seconds), "tracking")
        self.assertEqual(window.observe(PAIR, 605), "eligible")

    def test_matching_roles_after_an_intervening_event_restart_the_window(self):
        window = StabilityWindow()
        for seconds in range(0, 300, 5):
            window.observe(PAIR, seconds)
        self.assertEqual(window.observe(NEW_EVENT, 300), "tracking")
        self.assertEqual(window.started, 300)

    def test_missed_samples_cannot_count_as_stability(self):
        window = StabilityWindow()
        window.observe(PAIR, 0)
        self.assertEqual(window.observe(PAIR, 300), "tracking")
        self.assertEqual(window.started, 300)

    def test_restarting_the_observer_discards_existing_stability(self):
        window = StabilityWindow()
        for seconds in range(0, 301, 5):
            window.observe(PAIR, seconds)
        self.assertEqual(StabilityWindow().observe(PAIR, 305), "tracking")


class GuardedPromotionTest(unittest.TestCase):
    def test_reads_stay_read_only_and_promotion_rechecks_the_same_episode(self):
        query = observer["monitor_query"]
        runner = Mock(return_value=Mock(stdout="true\n"))
        with patch.object(subprocess, "run", runner):
            query("formation-test", "preferred", "peer")
            self.assertIn("apply=false", runner.call_args.args[0])
            self.assertIn("default_transaction_read_only=on", runner.call_args.kwargs["env"]["PGOPTIONS"])
            query("formation-test", "preferred", "peer", PAIR)
            self.assertIn("apply=true", runner.call_args.args[0])
            self.assertIn('episode=[1, 2, 4, "primary-time", "secondary-time", 10]', runner.call_args.args[0])
            self.assertIn("default_transaction_read_only=off", runner.call_args.kwargs["env"]["PGOPTIONS"])

    def test_distinguishes_confirmed_promotion_an_unmet_guard_and_an_unknown_result(self):
        promote = observer["request_promotion"]
        unavailable = subprocess.TimeoutExpired("psql", 4)
        query = Mock(side_effect=["true", "", unavailable])
        with patch.dict(promote.__globals__, monitor_query=query):
            self.assertIn("accepted promotion", promote("test", "preferred", "peer", PAIR))
            self.assertIsNone(promote("test", "preferred", "peer", PAIR))
            self.assertIn("outcome unknown", promote("test", "preferred", "peer", PAIR))
        self.assertEqual(query.call_count, 3)

    def test_brief_wal_mismatch_preserves_the_window_and_the_final_guard(self):
        main = observer["main"]
        samples = Mock(side_effect=[MonitorSample(PAIR, False)] * 61 + [MonitorSample(PAIR, True)] * 3)
        attempted_at = []

        def promote(*args):
            attempted_at.append(samples.call_count)
            return None if len(attempted_at) == 1 else "monitor accepted promotion"

        args = ["observer", "--formation", "test", "--preferred", "preferred", "--peer", "peer", "--apply"]
        with (
            patch("sys.argv", args),
            patch("builtins.print"),
            patch.object(time, "CLOCK_BOOTTIME", 0, create=True),
            patch.object(time, "clock_gettime", side_effect=range(0, 320, 5), create=True),
            patch.object(time, "sleep", side_effect=[None] * 63 + [KeyboardInterrupt]),
            patch.dict(main.__globals__, monitor_sample=samples, request_promotion=promote),
            self.assertRaises(KeyboardInterrupt),
        ):
            main()

        self.assertEqual(attempted_at, [62, 63])


if __name__ == "__main__":
    unittest.main()
