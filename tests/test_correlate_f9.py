import importlib.util
import io
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location(
    "corr", Path(__file__).resolve().parents[1] / "tools/correlate_f9_presentmon.py"
)
corr = importlib.util.module_from_spec(spec)
spec.loader.exec_module(corr)


class CorrelatorTest(unittest.TestCase):
    def setUp(self):
        self.base = corr.date_usec("2026-12-16T08:01:00Z", None)
        self.frame = {
            "frame_us": 81_000, "end_relative_us": -4_919_000,
            "process_us": 4000, "to_pre_draw_us": 3000,
            "draw_signal_span_us": 73_000, "after_draw_us": 1000,
        }
        self.flight = {"schema": 1, "trigger_unix_s": (self.base + 5_000_000) / 1e6,
                       "slowest_frames_readable": [self.frame]}

    def fixture(self, second_chain=False):
        return io.StringIO(
            "CPUStartDateTime,ProcessID,SwapChainAddress,DisplayedTime,MsGPUBusy\n"
            "2026-12-16 10:00:59.990000000,120,0xabc,5.02,1.1\n"
            "2026-12-16 10:01:00.005000000,777,0x999,5.00,1.2\n"
            "2026-12-16 10:01:00.009000000,120,0xabc,NA,1.2\n"
            "2026-12-16 10:01:00.082000000,120,0xabc,70.0,1.3\n"
            "2026-12-16 10:01:00.090000000,120,0xabc,5.00,1.3\n"
            + ("2026-12-16 10:01:00.006000000,120,0x333,5.00,1.2\n" if second_chain else "")
        )

    def test_spike_and_coverage(self):
        _, rows, bad = corr.read_present(self.fixture(), 120, None, corr.offset_timezone("+02:00"))
        self.assertEqual(bad, 0)
        self.assertEqual(len(rows), 4)
        one, = corr.correlate(self.flight, rows, 8000, 33_000)
        self.assertTrue(one["csv_covers_f9_window"])
        self.assertEqual(one["largest_f9_segment"], "draw_signal_span_us")
        self.assertEqual(one["largest_cpu_start_gap_ms"], 73.0)
        self.assertNotIn("DisplayedTime", one["presentmon_neighbors_and_brackets"][1]["metrics_ms"])
        self.assertEqual(one["presentmon_neighbors_and_brackets"][2]["metrics_ms"]["DisplayedTime"], 70.0)
        one, = corr.correlate(self.flight, rows[1:], 8000, 33_000)
        self.assertFalse(one["csv_covers_f9_window"])
        self.assertIsNone(one["largest_cpu_start_gap_ms"])

    def test_wrong_clock_or_ambiguous_swap_chain_fail_loudly(self):
        with self.assertRaisesRegex(ValueError, "has no offset"):
            corr.read_present(self.fixture(), 120, None, None)
        with self.assertRaisesRegex(ValueError, "Multiple swap chains"):
            corr.read_present(self.fixture(True), 120, None, corr.offset_timezone("+02:00"))
        address, rows, _ = corr.read_present(
            self.fixture(True), 120, "0x333", corr.offset_timezone("+02:00")
        )
        self.assertEqual((address, len(rows)), ("0x333", 1))

    def test_empty_or_unrelated_timeline(self):
        _, rows, _ = corr.read_present(self.fixture(), 120, None, corr.offset_timezone("+03:00"))
        one, = corr.correlate(self.flight, rows, 8000, 33_000)
        self.assertFalse(one["csv_covers_f9_window"])
        self.assertEqual(one["presentmon_cpu_start_candidates_in_window"], 0)
        self.assertEqual(corr.correlate(self.flight, rows, 8000, 82_000), [])


if __name__ == "__main__":
    unittest.main()
