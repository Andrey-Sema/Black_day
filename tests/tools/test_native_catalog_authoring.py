"""Verify draft generation; does not qualify gameplay in either owner."""
from copy import deepcopy
import importlib.util
import json
from pathlib import Path
import unittest

TOOLS = Path(__file__).resolve().parents[2] / "tools/qa/native_campaign"
spec = importlib.util.spec_from_file_location("author_catalog", TOOLS / "author_catalog.py")
generator = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generator)


class DraftTest(unittest.TestCase):
    def setUp(self):
        self.base = {
            "entries": [
                {"id": "keep", "seed": 2, "at": [0, 0], "nested": {"hp": 100}},
                {"id": "ford", "seed": 3, "at": [1, 2]},
            ],
            "act_opponents": ["ruler", "marshal"],
        }
        self.spec = {"master_seed": 42, "maps": [
            {"id": "new_keep", "template": "keep", "act": 1, "name": "Port",
             "scene": [{"speaker": "warden", "line": "Draft"}],
             "checks": ["day"], "next": ["new_ford"]},
            {"id": "new_ford", "template": "ford", "act": 2, "name": "Ford",
             "scene": [{"speaker": "warden", "line": "Draft"}],
             "checks": ["orders"], "next": []},
        ]}

    def test_deterministic_copy_does_not_write_or_reuse_legacy(self):
        untouched = deepcopy(self.base)
        data, report = generator.draft(self.base, self.spec)
        self.assertEqual(self.base, untouched)
        self.assertEqual(data, generator.draft(self.base, self.spec)[0])
        self.assertEqual([row["id"] for row in data["entries"]], ["new_keep", "new_ford"])
        self.assertTrue({2, 3}.isdisjoint(row["seed"] for row in data["entries"]))
        self.assertEqual([r["mode"] for r in report["routes"]], ["defense", "assault"])
        self.assertTrue(all(r["qualification"] == "not_run" for r in report["routes"]))
        self.assertEqual(json.loads(json.dumps(data)), data)

    def test_legacy_name_rejected(self):
        self.spec["maps"][0]["id"] = "keep"
        with self.assertRaisesRegex(ValueError, "not an independent ID"):
            generator.draft(self.base, self.spec)

    def test_legacy_only_opening_not_silently_removed(self):
        self.base["entries"][0]["opening"] = {"kind": "escort"}
        with self.assertRaisesRegex(ValueError, "legacy-only opening"):
            generator.draft(self.base, self.spec)

    def test_wrong_lane_not_detected_as_same_mode(self):
        self.spec["maps"][0]["at"] = [0, 2]
        with self.assertRaisesRegex(ValueError, "may not change template mode"):
            generator.draft(self.base, self.spec)

    def test_broken_route_rejected(self):
        self.spec["maps"][0]["next"] = ["missing"]
        with self.assertRaisesRegex(ValueError, "bad forward links"):
            generator.draft(self.base, self.spec)


if __name__ == "__main__":
    unittest.main()
