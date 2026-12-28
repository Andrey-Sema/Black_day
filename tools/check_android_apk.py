#!/usr/bin/env python3
"""Verify the exported Android APK, not just the input GDExtension."""
import argparse
import hashlib
from pathlib import Path, PurePosixPath
import re
import struct
import subprocess
import tempfile
import zipfile

PAGE = 16 * 1024
ANDROID_ENGINE = "libgodot_android.so"

# Godot 4.7.2 stores sparse PCK payload paths under the APK's assets/ directory.
EDITOR_ONLY_PREFIXES = (
    "assets/docs/",
    "assets/assets/art/units/painted/",
    "assets/tests/",
    "assets/tools/",
    "assets/scenes/dev/",
)


def verify_payload(archive: zipfile.ZipFile) -> None:
    for item in archive.infolist():
        if not item.is_dir() and item.filename.startswith(EDITOR_ONLY_PREFIXES):
            raise ValueError(f"editor-only payload shipped in APK: {item.filename}")


def apk_libraries(apk: Path, expected: Path, temp: Path) -> list[Path]:
    libraries: list[Path] = []
    with zipfile.ZipFile(apk) as archive, apk.open("rb") as stream:
        verify_payload(archive)
        for item in archive.infolist():
            parts = PurePosixPath(item.filename).parts
            if not parts or parts[0] != "lib" or not item.filename.endswith(".so"):
                continue
            if len(parts) != 3 or parts[1] != "arm64-v8a" or parts[2] in {p.name for p in libraries}:
                raise ValueError(f"unexpected or duplicate native library: {item.filename}")
            if item.compress_type == zipfile.ZIP_STORED:
                # ZIP data follows the fixed 30-byte header, filename, and extra fields.
                stream.seek(item.header_offset)
                header = stream.read(30)
                if len(header) != 30 or header[:4] != b"PK\x03\x04":
                    raise ValueError(f"invalid local ZIP header: {item.filename}")
                name_size, extra_size = struct.unpack_from("<HH", header, 26)
                if (item.header_offset + 30 + name_size + extra_size) % PAGE:
                    raise ValueError(f"uncompressed APK library is not 16 KiB aligned: {item.filename}")
            dest = temp / parts[2]
            dest.write_bytes(archive.read(item))
            libraries.append(dest)
    names = {p.name: p for p in libraries}
    if not {ANDROID_ENGINE, expected.name}.issubset(names):
        raise ValueError(f"missing Godot engine or Black Day extension; found: {', '.join(sorted(names))}")
    if hashlib.sha256(names[expected.name].read_bytes()).digest() != hashlib.sha256(expected.read_bytes()).digest():
        raise ValueError("packaged Black Day extension differs from the validated build input")
    return libraries


def verify_elf(library: Path) -> None:
    elf = subprocess.check_output(["readelf", "-h", "-lW", library], text=True)
    if not re.search(r"Machine:\s*AArch64\s*$", elf, re.MULTILINE):
        raise ValueError(f"not an AArch64 ELF: {library.name}")
    loads = [row.split() for row in elf.splitlines() if row.lstrip().startswith("LOAD ")]
    if not loads or any(
        int(row[-1], 0) < PAGE or (int(row[1], 0) - int(row[2], 0)) % PAGE for row in loads
    ):
        raise ValueError(f"invalid 16 KiB ELF LOAD segments: {library.name}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apk", type=Path)
    parser.add_argument("expected_extension", type=Path)
    args = parser.parse_args()
    try:
        with tempfile.TemporaryDirectory() as work:
            for library in apk_libraries(args.apk, args.expected_extension, Path(work)):
                verify_elf(library)
                print(f"{library.name}: Android ARM64 and 16 KiB ELF/ZIP checks passed")
            print(f"{args.apk.name}: {args.apk.stat().st_size:,} bytes; no editor-only payload paths")
    except (ValueError, OSError, zipfile.BadZipFile, subprocess.CalledProcessError) as exc:
        parser.exit(1, f"APK validation failed: {exc}\n")


if __name__ == "__main__":
    main()
