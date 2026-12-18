#!/usr/bin/env python3
"""Build a separate editable StoryCatalog draft; never patch live story data."""
import argparse
from copy import deepcopy
import hashlib
import json
from pathlib import Path
import re


ID = re.compile(r"[a-z0-9_]{1,28}")
PORTABLE_OPENINGS = {"reserve"}
FLAGS = {"oaths", "budget", "seconds", "days", "difficulty"}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def write_new(path, payload):
    with path.open("x", encoding="utf-8") as stream:
        json.dump(payload, stream, ensure_ascii=False, indent=2)
        stream.write("\n")


def draft(base, recipes):
    templates = {row["id"]: row for row in base["entries"]}
    used_seeds = {row["seed"] for row in templates.values()}
    rows, report = [], []
    seen = set()
    default_seed = recipes["master_seed"]
    require(type(default_seed) is int and default_seed >= 0, "invalid master seed")
    require(len(recipes["maps"]) >= 2, "need a start route and a finale")
    routes = recipes["maps"]
    future_ids = [row["id"] for row in routes]
    for index, recipe in enumerate(routes):
        node, template, act = recipe["id"], recipe["template"], recipe["act"]
        require(isinstance(node, str) and ID.fullmatch(node), f"{node}: invalid ID")
        require(node not in templates and node not in seen, f"{node}: not an independent ID")
        require(template in templates, f"{node}: unknown template")
        row = deepcopy(templates[template])
        kind = row.get("opening", {}).get("kind")
        require(not kind or kind in PORTABLE_OPENINGS, f"{node}: legacy-only opening {kind}")
        require(type(act) is int and 1 <= act <= len(base["act_opponents"]), f"{node}: invalid act")
        require(not rows or act >= rows[-1]["act"], f"{node}: act order must not go backwards")
        mode = "assault" if row["at"][1] == 2 else "defense"
        flags = recipe.get("settings", {})
        require(set(flags) <= FLAGS, f"{node}: unknown recipe settings {sorted(set(flags)-FLAGS)}")
        row.update(flags)
        out_seed = int.from_bytes(
            hashlib.sha256(f"{default_seed}:{node}".encode()).digest()[:4], "big"
        ) & 0x7FFFFFFF
        require(out_seed not in used_seeds, f"{node}: seed collision; choose another master seed")
        used_seeds.add(out_seed)
        nxt = recipe.get("next", [])
        require(isinstance(nxt, list) and len(nxt) <= 2 and len(nxt) == len(set(nxt))
                and all(n in future_ids[index+1:] for n in nxt)
                and bool(nxt) == (index + 1 < len(routes)), f"{node}: bad forward links")
        seen.add(node)
        row.update(id=node, name=recipe["name"], seed=out_seed, act=act,
                   next=nxt, at=deepcopy(recipe.get("at", row["at"])),
                   scene=deepcopy(recipe["scene"]))
        require(("assault" if row["at"][1] == 2 else "defense") == mode,
                f"{node}: row at[1] may not change template mode")
        rows.append(row)
        report.append({"id": node, "template": template, "mode": mode, "seed": out_seed,
                       "checks": recipe["checks"], "qualification": "not_run"})
    require(rows[0]["act"] == 1 and rows[-1]["act"] >= 2, "draft must start in Act I and reach a later act")
    reachable = {rows[0]["id"]}
    for row in rows:
        if row["id"] in reachable:
            reachable.update(row["next"])
    require(reachable == seen, "catalog has unreachable routes")
    result = deepcopy(base)
    result.update(start=rows[0]["id"], finale=rows[-1]["id"], entries=rows)
    return result, {"schema": 1, "status": "authoring_draft_only", "routes": report}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--legacy", type=Path, required=True)
    parser.add_argument("--recipes", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True, help="new path only")
    parser.add_argument("--report", type=Path, required=True, help="new path only")
    args = parser.parse_args()
    try:
        protected = {args.legacy.resolve(), args.recipes.resolve()}
        dests = {args.out.resolve(), args.report.resolve()}
        require(len(dests) == 2 and not dests & protected, "outputs must differ from the inputs and each other")
        require(not args.out.exists() and not args.report.exists(), "will not overwrite an existing file")
        base = json.loads(args.legacy.read_bytes())
        recipes = json.loads(args.recipes.read_bytes())
        result, report = draft(base, recipes)
        write_new(args.out, result)
        write_new(args.report, report)
    except (OSError, KeyError, TypeError, ValueError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
