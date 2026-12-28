#!/usr/bin/env python3
"""Check the release APK manifest contract, using aapt2 dump badging on stdin."""

import argparse
import configparser
from pathlib import Path
import re
import sys

MIN_SDK = "24"
MIN_TARGET_SDK = 36
ALLOWED_PERMISSIONS = {"android.permission.INTERNET"}


def only_line(badging: str, prefix: str) -> str:
    matches = [line[len(prefix):].strip() for line in badging.splitlines() if line.startswith(prefix)]
    if len(matches) != 1:
        raise ValueError(f"expected exactly one {prefix} entry, found {len(matches)}")
    return matches[0]


def check_badging(badging: str, app_id: str, version_code: int, version_name: str) -> None:
    package = dict(re.findall(r"(\w+)='([^']*)'", only_line(badging, "package:")))
    expected = {"name": app_id, "versionCode": str(version_code), "versionName": version_name}
    for key, value in expected.items():
        if package.get(key) != value:
            raise ValueError(f"{key}: expected {value!r}, found {package.get(key)!r}")

    sdk = only_line(badging, "minSdkVersion:").strip("'")
    if sdk != MIN_SDK:
        raise ValueError(f"min SDK: expected API {MIN_SDK}, found {sdk}")
    target_sdk = only_line(badging, "targetSdkVersion:").strip("'")
    if not target_sdk.isdecimal() or int(target_sdk) < MIN_TARGET_SDK:
        raise ValueError(f"target SDK: expected at least API {MIN_TARGET_SDK}, found {target_sdk}")

    abi = only_line(badging, "native-code:")
    if abi != "'arm64-v8a'":
        raise ValueError(f"expected Android ARM64 only, found {abi}")
    if "application-debuggable" in badging.splitlines():
        raise ValueError("release APK is debuggable")

    permissions = set()
    for line in badging.splitlines():
        if not line.startswith("uses-permission"):
            continue
        match = re.fullmatch(r"uses-permission: name='([^']+)'", line)
        if match is None:
            raise ValueError(f"unexpected permission declaration: {line}")
        permissions.add(match[1])
    if permissions != ALLOWED_PERMISSIONS:
        raise ValueError(f"APK permissions must be {sorted(ALLOWED_PERMISSIONS)}, found {sorted(permissions)}")


def declared_release(project_path: Path, presets_path: Path) -> tuple[str, int, str]:
    project = project_path.read_text(encoding="utf-8")
    app_id = re.search(r'^integrity/android_package="([^"]+)"$', project, re.MULTILINE)
    version = re.search(r'^config/version="([^"]+)"$', project, re.MULTILINE)
    if app_id is None or version is None:
        raise ValueError("missing project version or integrity/android_package")

    presets = configparser.ConfigParser(interpolation=None)
    with presets_path.open(encoding="utf-8") as config:
        presets.read_file(config)
    android = [
        name for name in presets.sections()
        if name.startswith("preset.") and presets[name].get("name") == '"Android"'
    ]
    if len(android) != 1:
        raise ValueError("expected exactly one Android APK export preset")
    options = presets[f"{android[0]}.options"]
    if options["package/unique_name"].strip('"') != app_id[1]:
        raise ValueError("project and Android export package names differ")
    if options["version/name"].strip('"') != version[1]:
        raise ValueError("project and Android export versions differ")
    return app_id[1], options.getint("version/code"), version[1]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=Path("project.godot"))
    parser.add_argument("--presets", type=Path, default=Path("export_presets.cfg"))
    args = parser.parse_args()
    try:
        check_badging(sys.stdin.read(), *declared_release(args.project, args.presets))
    except (ValueError, OSError, KeyError, configparser.Error) as exc:
        parser.exit(1, f"Android APK manifest validation failed: {exc}\n")


if __name__ == "__main__":
    main()
