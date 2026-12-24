"""Fail-closed Star source/plan/pack verification using the published manifests.

No Blender, no repository writes, no new external material. Renderer color bytes
are pinned for the actual source passes; raw renders on a different hardware or
software version need their own equivalent visual QA rather than a fake pass.
"""
import argparse
import hashlib
import json
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent


def digest(path):
    with path.open("rb") as src:
        return hashlib.file_digest(src, "sha256").hexdigest()


def verify(path, expected):
    actual = digest(path)
    if actual != expected:
        raise RuntimeError(f"{path.name}: expected {expected}, got {actual}")


def main():
    cli = argparse.ArgumentParser()
    cli.add_argument("--canonical-root", type=Path, required=True)
    cli.add_argument("--r2", type=Path)
    cli.add_argument("--r3", type=Path)
    cli.add_argument("--packed", action="store_true", help="Verify completed R2/R3 textures and R2 reveal masks.")
    args = cli.parse_args()
    manifest = json.loads((HERE / "manifests/star-source-sha256.json").read_text())
    for name, expected in manifest["castle_2_original_input_sha256"].items():
        verify(args.canonical_root / name, expected)

    owner = manifest["castle_2_gate_owner"]
    gate_path = HERE / owner["relative_path"]
    verify(gate_path, owner["sha256"])
    with Image.open(gate_path) as gate:
        if gate.size != (2560, 1824) or gate.mode != "L":
            raise RuntimeError("Unexpected Star gate mask layout or sample format")
        if sum(gate.histogram()[1:]) != owner["nonzero_native_pixels"]:
            raise RuntimeError("Unexpected Star gate mask ownership")
    print("Canonical Star artwork, renderer inputs and L8 gates: exact")

    r2, r3 = args.r2, args.r3
    for revision, folder in (("R2", r2), ("R3", r3)):
        if folder is None:
            continue
        plans = manifest["generated_plan_sha256"][revision]
        for name, expected in plans.items():
            verify(folder / name, expected)
        print(f"{revision}: {len(plans)}/{len(plans)} deterministic plan byte hashes match")

    if args.packed:
        if r2 is None or r3 is None:
            cli.error("--packed requires both --r2 and --r3")
        for revision, folder in (("r2", r2), ("r3", r3)):
            packed = json.loads((HERE / f"manifests/star-{revision}-packed-sha256.json").read_text())
            for name, expected in packed.items():
                path = r2 / name if name.startswith("cutaway_") else folder / "export" / name
                verify(path, expected)
            print(f"{revision.upper()}: all five textures and three reveal masks match recorded SHA-256")


if __name__ == "__main__":
    main()
