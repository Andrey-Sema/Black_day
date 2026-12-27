"""Fixed version metadata fixtures; independent of the real catalog or release number."""
import importlib.util
from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location(
    "check_core_package", ROOT / "tools/release/check_core_package.py"
)
check = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(check)


def fixture(version="1.2.3", code=10, cpp=7, gd=7, export=None, heading=None):
    files = {
        check.PROJECT: f'config/version="{version}"\n',
        check.EXPORTS: (
            f'version/code={code}\nversion/name="{export or version}"\n'
            f'version/code={code}\nversion/name="{export or version}"\n'
        ),
        check.CPP: f"static constexpr int64_t OWNER_VERSION = {cpp};\n",
        check.GD: f"const VERSION: int = {gd}\n",
        check.CHANGELOG: f"# Changes\n## {heading or version} — changes\n## 1.0.0 — old\n",
    }
    return check.snapshot(files.__getitem__)


class CorePackageTest(unittest.TestCase):
    def test_native_changes_detected_but_binary_only_not(self):
        self.assertTrue(check.native_changed(["native/src/battle.cpp"]))
        self.assertTrue(check.native_changed(["native/src/battle.hpp"]))
        self.assertTrue(check.native_changed(["native/SConstruct"]))
        self.assertFalse(check.native_changed(["bin/libblackday.so", "docs/ARCHITECTURE.md"]))

    def test_version_increases_together(self):
        self.assertEqual(check.validate(fixture(), fixture("1.2.4", 11, 8, 8)), [])

    def test_game_and_export_versions_required(self):
        self.assertIn("game version did not increase", check.validate(fixture(), fixture(code=11, cpp=8, gd=8)))
        self.assertIn(
            "export version/code did not increase for each existing preset",
            check.validate(fixture(), fixture("1.2.4", 10, 8, 8)),
        )

    def test_unsynced_changelog_or_export_is_refused(self):
        self.assertIn(
            "project, exports and newest changelog version differ",
            check.validate(fixture(), fixture("1.2.4", 11, 8, 8, export="1.2.3")),
        )
        self.assertIn(
            "project, exports and newest changelog version differ",
            check.validate(fixture(), fixture("1.2.4", 11, 8, 8, heading="1.2.3")),
        )

    def test_owner_must_increase_and_match(self):
        self.assertIn(
            "native owner version did not increase",
            check.validate(fixture(), fixture("1.2.4", 11, 7, 7)),
        )
        self.assertIn(
            "C++ and GDScript owner version differ",
            check.validate(fixture(), fixture("1.2.4", 11, 8, 9)),
        )


if __name__ == "__main__":
    unittest.main()
