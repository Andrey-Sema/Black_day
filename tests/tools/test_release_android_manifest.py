"""Fixed fixtures for the Android APK release manifest contract."""

from pathlib import Path
import tempfile
import unittest

from tools.check_android_manifest import check_badging, declared_release


APP = ("com.example.fixture", 123, "1.2.3")
GOOD = """package: name='com.example.fixture' versionCode='123' versionName='1.2.3' compileSdkVersion='36'
minSdkVersion:'24'
targetSdkVersion:'36'
uses-permission: name='android.permission.INTERNET'
native-code: 'arm64-v8a'
"""


class AndroidManifestTest(unittest.TestCase):
    def test_expected_badging(self) -> None:
        check_badging(GOOD, *APP)

    def test_badging_rejects_regressions(self) -> None:
        cases = [
            ("com.example.fixture", "com.example.other", "name"),
            ("versionCode='123'", "versionCode='122'", "versionCode"),
            ("versionName='1.2.3'", "versionName='1.2.4'", "versionName"),
            ("minSdkVersion:'24'", "minSdkVersion:'26'", "min SDK"),
            ("targetSdkVersion:'36'", "targetSdkVersion:'35'", "target SDK"),
            ("native-code: 'arm64-v8a'", "native-code: 'arm64-v8a' 'x86_64'", "ARM64"),
            ("native-code: 'arm64-v8a'", "", "native-code"),
            (
                "native-code: 'arm64-v8a'",
                "application-debuggable\nnative-code: 'arm64-v8a'",
                "debuggable",
            ),
            ("uses-permission: name='android.permission.INTERNET'", "", "permissions"),
            (
                "uses-permission: name='android.permission.INTERNET'",
                "uses-permission: name='android.permission.INTERNET'\n"
                "uses-permission: name='android.permission.CAMERA'",
                "permissions",
            ),
            (
                "uses-permission: name='android.permission.INTERNET'",
                "uses-permission-sdk-23: name='android.permission.INTERNET'",
                "permission declaration",
            ),
        ]
        for good, bad, error in cases:
            with self.subTest(error=error), self.assertRaisesRegex(ValueError, error):
                check_badging(GOOD.replace(good, bad), *APP)

    def test_reads_apk_preset_not_android_store(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project = Path(tmp) / "project.godot"
            presets = Path(tmp) / "export_presets.cfg"
            project.write_text(
                '[application]\nconfig/version="1.2.3"\n'
                '[black_day]\nintegrity/android_package="com.example.fixture"\n',
                encoding="utf-8",
            )
            config = (
                '[preset.0]\nname="Android Store"\n'
                '[preset.0.options]\nversion/code=124\n'
                '[preset.7]\nname="Android"\n'
                '[preset.7.options]\npackage/unique_name="com.example.fixture"\n'
                'version/code=123\nversion/name="1.2.3"\n'
            )
            presets.write_text(config, encoding="utf-8")
            self.assertEqual(declared_release(project, presets), APP)
            presets.write_text(config.replace('version/name="1.2.3"', 'version/name="1.2.4"'), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "project and Android export versions differ"):
                declared_release(project, presets)


if __name__ == "__main__":
    unittest.main()
