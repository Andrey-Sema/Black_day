"""Check the actual beta scenario names before building or launching Windows."""

import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "release"))
from release_playability import CASES, prepare_scenario  # noqa: E402


class ReleasePlayabilityScenarioTest(unittest.TestCase):
    def test_authored_scenarios_have_valid_short_names(self):
        with tempfile.TemporaryDirectory() as path:
            for key, (mission, *_rest) in CASES.items():
                with self.subTest(key=key):
                    source = ROOT / "tools" / "bench" / "scenarios" / f"{mission}_contact.json"
                    scenario, data = prepare_scenario(source, Path(path), key)
                    self.assertTrue(scenario.is_file())
                    self.assertLessEqual(len(data["name"]), 28)
                    self.assertTrue(data["name"].endswith("_" + key))
                    self.assertTrue(Path(data["save"]).is_file())
