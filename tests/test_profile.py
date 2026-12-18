"""Offline fixtures for the replay summary. Run python3 tests/test_profile.py."""
import io
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from scripts.profile import summarize


HEADER = ("frame,simulation_hz,phase,marker,scene_vertices,ui_vertices,vertex_bytes,"
          "host_frame_us,begin_us,update_us,submit_us,peak_rss_bytes\n")


def sample(i, us, phase="roll", marker="", hz=30):
    return f"{i},{hz},{phase},{marker},120,12,4752,{us},250,375,125,{4096+i}\n"


class FrameProfile(unittest.TestCase):
    def test_percentiles_and_budget_counts(self):
        csv = HEADER + "".join(sample(i, (100 - i) * 1000) for i in range(100))
        result = summarize(io.StringIO(csv))
        total = result["overall"]
        self.assertEqual(total["host_frame_ms"], {"p50": 50, "p95": 95, "p99": 99, "max": 100})
        self.assertEqual(total["update_ms"]["p99"], .375)
        self.assertEqual(total["submit_ms"]["p50"], .125)
        self.assertEqual(total["over_60hz_budget"], 84)
        self.assertEqual(total["over_30hz_budget"], 67)
        self.assertEqual(result["peak_rss_bytes"], 4195)
        self.assertEqual(result["slowest_frames"], [0, 1, 2, 3, 4])

    def test_phases_markers_and_budget_edges(self):
        csv = HEADER + sample(0, 16666, "door") + sample(1, 16667, "aim", "12-aim")
        csv += sample(2, 33333, marker="14-impact") + sample(3, 33334, marker="14-impact")
        result = summarize(io.StringIO(csv))
        self.assertEqual(result["overall"]["over_60hz_budget"], 3)
        self.assertEqual(result["overall"]["over_30hz_budget"], 1)
        self.assertEqual(result["phases"]["roll"]["frames"], 2)
        self.assertEqual(result["phases"]["door"]["host_frame_ms"]["p95"], 16.666)
        self.assertEqual(result["phases"]["aim"]["vertex_bytes"]["max"], 4752)
        self.assertEqual(result["markers"], {"12-aim": [1], "14-impact": [2, 3]})

    def test_incomplete_or_inconsistent(self):
        for data in ("", sample(1, 5000), sample(0, -1), sample(0, 5000) + sample(1, 5000, hz=15)):
            with self.subTest(data=data), self.assertRaises(ValueError):
                summarize(io.StringIO(HEADER + data))


if __name__ == "__main__":
    unittest.main()
