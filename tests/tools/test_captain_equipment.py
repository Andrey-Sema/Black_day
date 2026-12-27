"""Contract checks for inactive equipment authoring data."""
from collections import Counter
from copy import deepcopy
import importlib.util
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("captain_gear", ROOT / "tools/check_captain_equipment.py")
gear = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gear)


class CatalogTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.catalog = gear.read_catalog()
        cls.labels = gear.read_labels()
        cls.items = gear.validate(cls.catalog, cls.labels)
        cls.by_id = {row["id"]: row for row in cls.items}

    def test_forge_eligibility_is_derived_from_each_fixed_slot(self):
        counts = Counter()
        for row in self.items:
            sources = gear.sources_for(row["slot"])
            self.assertIn("market", sources)
            if "forge" in sources:
                self.assertNotIn(row["slot"], ("ring", "pendant", "cloak"))
                counts[row["tier"]] += 1
        self.assertEqual(len(self.items), len(self.labels))
        self.assertEqual(counts, Counter({1: 44, 2: 28, 3: 13}))
        self.assertEqual(len(self.items) - sum(counts.values()), 70)

    def test_duplicates_and_random_affixes_are_rejected(self):
        altered = deepcopy(self.catalog)
        altered["items"][1]["id"] = altered["items"][0]["id"]
        with self.assertRaisesRegex(ValueError, "duplicate ID"):
            gear.validate(altered, self.labels)
        altered = deepcopy(self.catalog)
        altered["items"][1]["bonuses"] = altered["items"][0]["bonuses"]
        with self.assertRaisesRegex(ValueError, "duplicate bonus profile"):
            gear.validate(altered, self.labels)
        altered["items"][1]["affix_roll"] = [1, 20]
        with self.assertRaisesRegex(ValueError, "incorrect fields"):
            gear.validate(altered, self.labels)

    def test_an_equal_price_or_cheaper_item_cannot_eclipse_the_same_role(self):
        changed = deepcopy(self.catalog)
        item = next(row for row in changed["items"] if row["id"] == "ring_war_rhythm")
        cheaper = self.by_id["ring_storm_edge"]
        self.assertGreaterEqual(item["price"], cheaper["price"])
        item["role"] = cheaper["role"]
        item["bonuses"] = {**cheaper["bonuses"], "officer_attack_percent": 2}
        with self.assertRaisesRegex(ValueError, "eclipsed by cheaper/equal ring_storm_edge"):
            gear.validate(changed, self.labels)

    def test_prices_and_bonus_amounts_are_strict_integer_values(self):
        altered = deepcopy(self.catalog)
        altered["items"][0]["price"] = 499
        with self.assertRaisesRegex(ValueError, "price outside"):
            gear.validate(altered, self.labels)
        altered["items"][0]["price"] = 500
        altered["items"][0]["bonuses"]["officer_hp_percent"] = True
        with self.assertRaisesRegex(ValueError, "officer_hp_percent outside"):
            gear.validate(altered, self.labels)

    def test_three_rings_share_the_same_all_slot_caps(self):
        ids = ["ring_unbroken_seal"] * 3 + ["chest_oath_plate", "pendant_command_medal"]
        items = [self.by_id[item_id] for item_id in ids]
        raw, capped = gear.audit_loadout(items, "foot")
        self.assertGreater(raw["company_morale"], 4)
        self.assertEqual(capped["company_morale"], 4)
        self.assertEqual(capped["officer_hp_percent"], raw["officer_hp_percent"])
        with self.assertRaisesRegex(ValueError, "slot capacity"):
            gear.audit_loadout([self.by_id["ring_unbroken_seal"]] * 4, "foot")
        with self.assertRaisesRegex(ValueError, "slot capacity"):
            gear.audit_loadout([self.by_id["chest_oath_plate"]] * 2, "foot")

    def test_role_gate_does_not_apply_to_personal_bonuses(self):
        medallion = self.by_id["pendant_forge_medallion"]
        for role in ("engine", "mounted", None):
            _raw, caps = gear.audit_loadout([medallion], role)
            self.assertEqual(caps["officer_attack_percent"], 1)
            self.assertEqual(caps["company_damage_percent"], 3 if role == "engine" else 0)

    def test_missing_translation_and_duplicate_json_fields_fail_closed(self):
        labels = dict(self.labels)
        labels.pop("Plain Vow Band")
        with self.assertRaisesRegex(ValueError, "labels do not match"):
            gear.validate(self.catalog, labels)
        with TemporaryDirectory() as folder:
            path = Path(folder) / "duplicate.json"
            path.write_text('{"version": 1, "version": 1, "items": []}', encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "duplicate JSON field"):
                gear.read_catalog(path)


if __name__ == "__main__":
    unittest.main()
