"""The APK guard must catch shipped source art without rejecting live atlas paths."""
from io import BytesIO
from pathlib import Path
import sys
import unittest
from zipfile import ZipFile

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools"))
from check_android_apk import verify_payload


class AndroidPayloadTest(unittest.TestCase):
    def _verify(self, *paths: str) -> None:
        buffer = BytesIO()
        with ZipFile(buffer, "w") as apk:
            for path in paths:
                apk.writestr(path, "")
        with ZipFile(buffer) as apk:
            verify_payload(apk)

    def test_editor_only_paths_are_rejected(self):
        for path in (
            "assets/docs/art/soldier_views/sheet.png.import",
            "assets/assets/art/units/painted/views/parts/archer_front.json",
            "assets/tests/run_tests.gdc",
            "assets/tools/replay_run.gdc",
            "assets/scenes/dev/art_acceptance.tscn.remap",
        ):
            with self.subTest(path=path), self.assertRaisesRegex(ValueError, "editor-only payload"):
                self._verify(path)

    def test_runtime_paths_are_kept(self):
        self._verify(
            "assets/assets/art/units/army/views/unit_archer_front_atlas.png.import",
            "assets/assets/art/units/army/unit_archer_atlas.png.import",
            "assets/assets/art/ui/title/title_backdrop.png.import",
            "assets/data/i18n/ru.po",
            "assets/scenes/sandbox/battle_sandbox.tscn.remap",
            "assets/docs/",
            "lib/arm64-v8a/libblackday.android.template_release.arm64.so",
        )


if __name__ == "__main__":
    unittest.main()
