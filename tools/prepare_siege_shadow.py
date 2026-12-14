"""Install the stage-1 observer only in a fresh, disposable stage-0 copy."""
import argparse
import shutil
from pathlib import Path

from siege_baseline import replace


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("lab", type=Path)
    lab = parser.parse_args().lab.resolve()
    source = Path(__file__).resolve().parent
    if lab.is_relative_to(source.parent) or (lab / "src").is_symlink():
        parser.error("Expected an external lab, not the game")
    sim = lab / "src/sim"
    if "static var observe: Callable" not in (sim / "soldier_batch.gd").read_text():
        parser.error("Run tools/siege_baseline.py first")
    replace(sim / "siege/siege_segment.gd", "func _update_passage() -> void:",
            "static var shadow_epoch := 0\n\n\nfunc _update_passage() -> void:\n\tshadow_epoch += 1")
    shutil.copy(source / "siege_shadow/observer.gd.in", lab / "shadow.gd")


if __name__ == "__main__":
    main()
