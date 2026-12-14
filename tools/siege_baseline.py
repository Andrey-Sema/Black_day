"""Build a disposable debug project, never a modified shipping simulation.

Run after Godot import: python3 tools/siege_baseline.py /tmp/new-audit
Then: godot --headless --path /tmp/new-audit -s res://audit.gd
"""
import argparse
import json
import os
import subprocess
from pathlib import Path
import shutil


ROOT = Path(__file__).resolve().parents[1]


def replace(path, old, new):
    text = path.read_text(encoding="utf-8")
    if text.count(old) != 1:
        raise RuntimeError(f"Review changed instrumentation anchor: {path.name}: {old!r}")
    path.write_text(text.replace(old, new), encoding="utf-8")


def observe(path, name, args, inputs):
    # Observe the unmodified return value at the call site, including early returns.
    header = next(line for line in path.read_text(encoding="utf-8").splitlines()
                  if line.startswith((f"func {name}(", f"static func {name}(")))
    if not header.endswith(":"):
        raise RuntimeError("Review multiline geometry declaration")
    renamed = header.replace(f"func {name}(", f"func _reference_{name}(")
    replace(path, header, f'''{header}
	var answer := _reference_{name}({args})
	if SoldierBatch.observe.is_valid():
		SoldierBatch.observe.call("{name}", {inputs}, answer)
	return answer


{renamed}''')


def instrument(sim):
    batch = sim / "soldier_batch.gd"
    siege = sim / "siege/siege_battle.gd"
    movement = sim / "native_bridge.gd"
    ai = sim / "systems/unit_ai.gd"
    replace(batch, "static var enabled: bool = true", """static var enabled: bool = true
static var observe: Callable
static var negative_control := false
static var metrics: Dictionary[String, int] = {}


static func record(key: String, amount: int = 1) -> void:
	metrics[key] = metrics.get(key, 0) + amount
""")
    gate = "return world.siege == null and world.water == null and world.front == null"
    replace(batch, gate, "return negative_control or (" + gate[7:] + ")")
    replace(ai, ") -> void:\n\tif not unit.is_alive():\n\t\treturn\n\tif unit.cooldown_ticks > 0:",
            """) -> void:
	SoldierBatch.record("unit_ai")
	if not unit.is_alive():
		return
	if unit.cooldown_ticks > 0:""")
    for name, point in [("unit_goal", "destination"), ("unit_step", "to")]:
        observe(siege, name, f"unit, {point}, tunneling",
                f"self, unit, null, {point}, tunneling, false")
    observe(siege, "melee_possible", "a, b", "self, a, b, Vector2.ZERO, false, false")
    observe(sim / "systems/combat.gd", "shot_clear", "world, shooter, target",
            "world.siege, shooter, target, Vector2.ZERO, false, world.army_balance")
    replace(movement, "\t_positions.resize(count)", """	var begin_pack := Time.get_ticks_usec()
	_positions.resize(count)""")
    replace(movement, "\tvar found: PackedVector2Array", """	var begin_kernel := Time.get_ticks_usec()
	SoldierBatch.record("separation_pack_us", begin_kernel - begin_pack)
	SoldierBatch.record("separation_in_bytes", count * (8 + 8 + 8 + 8 + 1))
	var found: PackedVector2Array""")
    replace(movement, "\tif found.size() != count:", """	if found.size() != count:
		SoldierBatch.record("separation_fallback")""")
    replace(movement, "\tpushes.resize(count)", """	var begin_copy := Time.get_ticks_usec()
	pushes.resize(count)""")
    replace(movement, "\t\tpushes[i] = found[i]", """		pushes[i] = found[i]
	SoldierBatch.record("separation_unpack_us", Time.get_ticks_usec() - begin_copy)
	SoldierBatch.record("separation_ok")
	SoldierBatch.record("separation_out_bytes", count * 8)""")
    replace(batch, "\t_gather(world, squad, marching, settled)", """	var pack := Time.get_ticks_usec()
	_gather(world, squad, marching, settled)
	record("batch_pack_us", Time.get_ticks_usec() - pack)""")
    replace(batch, "\t\tif not _mirror.flush():", """		var sync := Time.get_ticks_usec()
		if not _mirror.flush():
			record("mirror_failed")""")
    replace(batch, "\t\tvar result := _mirror.soldiers(_input, start)", """		record("mirror_flush_us", Time.get_ticks_usec() - sync)
		var result := _mirror.soldiers(_input, start)
		record("batch_in_bytes", _input.size() * 8)
		record("batch_out_bytes", result.size() * 8)
		var unpack := Time.get_ticks_usec()""")
    replace(batch, "\t\t\tor result.size() != RESULT_HEADER + rows * OUT_STRIDE\n\t\t):",
            """			or result.size() != RESULT_HEADER + rows * OUT_STRIDE
		):
			record("bad_result")""")
    replace(batch, "\t\tstepped += stop - start", """		record("batch_unpack_us", Time.get_ticks_usec() - unpack)
		stepped += stop - start""")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--run", action="store_true", help="Run the complete parity suite")
    parser.add_argument("--trace", help="Record one case, e.g. siege:132:133")
    args = parser.parse_args()
    out = args.destination.resolve()
    if out.is_relative_to(ROOT):
        parser.error("Use a fresh directory outside the project")
    out.mkdir()
    shutil.copytree(ROOT / "src", out / "src")
    shutil.copytree(ROOT / "tools", out / "tools")
    for name in ("bin", "data", "assets", "scenes", "project.godot", "icon.svg"):
        (out / name).symlink_to(ROOT / name)
    cache = out / ".godot"
    cache.mkdir()
    for name in ("extension_list.cfg", "global_script_class_cache.cfg", "uid_cache.bin"):
        shutil.copy(ROOT / ".godot" / name, cache)
    (cache / "imported").symlink_to(ROOT / ".godot/imported")
    instrument(out / "src/sim")
    for path in (ROOT / "tools/siege_baseline").glob("*.gd.in"):
        shutil.copy(path, out / path.stem)
    legacy = out / "legacy.gd"
    shutil.copy(ROOT / "tools/profile_sim.gd", legacy)
    replace(legacy, "siege.damage_wall(world, section, section.hp)", "section.hp = 0")
    print(f"Created isolated diagnostic project in {out}", flush=True)
    if args.run or args.trace:
        command = [os.getenv("GODOT", "godot"), "--headless", "--path", str(out),
                   "-s", "res://audit.gd"]
        expected = ["field", "siege", "stress", "ridge", "defense"]
        if args.trace:
            command.extend(["--", "--trace=" + args.trace])
            expected = [args.trace.split(":")[0]]
        result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                text=True, timeout=1800)
        print(result.stdout, end="")
        result.check_returncode()
        completed = []
        for line in result.stdout.splitlines():
            if "ERROR:" in line:
                raise RuntimeError("Godot reported errors")
            if line.startswith("SIEGE_AUDIT "):
                row = json.loads(line.removeprefix("SIEGE_AUDIT "))
                if row.get("ok") is True:
                    completed.append(row["case"])
        if completed != expected:
            raise RuntimeError(f"Incomplete audit: {completed!r} instead of {expected!r}")


if __name__ == "__main__":
    main()
