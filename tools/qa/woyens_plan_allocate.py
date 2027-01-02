#!/usr/bin/env python3
"""Rebuild the two approved Woyens siege entries from the current price catalogue.

Usage:
    python3 tools/qa/woyens_plan_allocate.py --root . --output /tmp/prologue.generated.json

The destination must not exist and cannot be the source catalogue. Existing
ordinary/legacy metadata is copied byte-for-byte; only the generated suffix
can change. If a later balance edit invalidates the approved exact budgets,
the recipe refuses to write rather than silently changing the first siege.
This is authored allocation, not an observed native deployment or victory.
"""
import argparse
import copy
import csv
import hashlib
import itertools
import json
import math
from pathlib import Path

SIDES = ("east", "north", "south")
ORDER = (
    "rondashier", "pikeman", "spearman", "swordsman", "greatsword",
    "halberdier", "billman", "militia", "sapper", "crossbowman",
    "archer", "arquebusier",
)
WEIGHTS = {
    "east": {"pikeman": .13, "rondashier": .13, "crossbowman": .18,
             "greatsword": .25, "halberdier": .20, "arquebusier": .11},
    "north": {"pikeman": .20, "rondashier": .20, "crossbowman": .25,
              "greatsword": .16, "halberdier": .12, "arquebusier": .07},
    "south": {"pikeman": .15, "rondashier": .23, "crossbowman": .23,
              "greatsword": .17, "halberdier": .13, "arquebusier": .09},
}
FIRST = (
    (1, 15, 1200, {"east": {"militia": 4, "swordsman": 2, "archer": 2}}),
    (1, 120, 1800, {
        "east": {"militia": 2, "swordsman": 2, "archer": 2},
        "north": {"swordsman": 1, "archer": 1},
        "south": {"billman": 1, "archer": 1},
    }),
    (2, 15, 1700, {
        "east": {"pikeman": 1, "rondashier": 1, "crossbowman": 1, "spearman": 2},
        "north": {"swordsman": 1, "archer": 1},
        "south": {"billman": 1, "archer": 1},
    }),
    (2, 120, 2300, {
        "east": {"swordsman": 1, "billman": 1, "archer": 2, "ballista": 1},
        "north": {"pikeman": 1, "crossbowman": 1, "archer": 1},
        "south": {"rondashier": 1, "crossbowman": 1, "archer": 1},
    }),
    (3, 15, 2200, {
        "east": {"pikeman": 1, "rondashier": 1, "crossbowman": 1,
                 "spearman": 2, "militia": 1},
        "north": {"pikeman": 1, "crossbowman": 1, "archer": 2},
        "south": {"rondashier": 1, "crossbowman": 1},
    }),
    (3, 120, 2800, {
        "east": {"pikeman": 1, "crossbowman": 1, "spearman": 2,
                 "sapper": 2, "ballista": 1},
        "north": {"pikeman": 1, "crossbowman": 1, "archer": 1, "militia": 2},
        "south": {"rondashier": 1, "crossbowman": 1, "archer": 1},
    }),
)
SECOND = (
    (15, 5000, (2000, 1500, 1500)),
    (120, 7000, (2800, 2100, 2100)),
    (300, 70000, (28000, 21000, 21000)),
    (420, 60000, (24000, 18000, 18000)),
    (540, 58000, (23000, 17500, 17500)),
)
DOC = (
    "Strategic-chapter-only two distinct Woyens sieges. Original 'entries' remain for "
    "the ordinary and legacy routes. The catalog budget is a bounded seed/fallback term; "
    "exact_script.budget is the written column cost per active day, never multiplied by "
    "the difficulty or refreshed each day. Troops use whole squads at units.csv cost_gold "
    "and inclusive UnitDef.tier bounds; siege engines use rules.json director.engine_cost. "
    "A day missing from the calendar stays quiet. First siege: 3000+4000+5000=12000, "
    "no catapults, two ballistas. Second siege: 5000+7000+70000+60000+58000=200000 on "
    "the final active day, evacuation from second 300; one catapult per east/north/south "
    "in each full wave, one ballista per side sixty seconds later. One priced general "
    "(drill_captain, tier 4, 280 gold) leads the eastern column at second 300 inside the "
    "70000 budget. These are authored commitments, not claims that every column has "
    "landed before any loss or retreat."
)
GENERATED = ("_strategic_sieges_doc", "strategic_sieges")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def unique_json(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, f"duplicate JSON key: {key}")
        result[key] = value
    return result


class Catalog:
    def __init__(self, root):
        with (root / "data/units.csv").open(encoding="utf-8") as source:
            self.units = {
                row["id"]: row
                for row in csv.DictReader(
                    line for line in source if line.strip() and not line.startswith("#")
                )
            }
        rules = json.loads((root / "data/rules.json").read_text(encoding="utf-8"))
        self.engines = rules["director"]["engine_cost"]

    def definition(self, kind):
        return self.units["drill_captain" if kind == "general" else kind]

    def price(self, kind):
        if kind in self.engines:
            return int(self.engines[kind])
        return int(self.definition(kind)["cost_gold"])

    def men(self, kind, count):
        return count if kind in self.engines else count * int(self.definition(kind)["squad_size"])

    def total(self, roster):
        return sum(self.price(kind) * count for kind, count in roster.items())


def mixed_column(catalog, budget, side):
    """Exact integer full-squad fit nearest to the approved direction's composition.

    The equal-priced tier-3 trio can be pooled before splitting it into types.
    Iteration and tie resolution match the originally accepted allocation.
    """
    weights = WEIGHTS[side]
    target = {kind: budget * weight / catalog.price(kind) for kind, weight in weights.items()}
    tied = ("pikeman", "rondashier", "crossbowman")
    flexible = ("greatsword", "halberdier", "arquebusier")
    price = catalog.price(tied[0])
    require(all(catalog.price(kind) == price for kind in tied),
            "rank-3 trio prices diverged: re-author the approved allocation")
    minimum = 0 if budget < 3000 else 1
    options = [
        range(max(minimum, math.floor(target[kind]) - 6),
              min(budget // catalog.price(kind), math.ceil(target[kind]) + 6) + 1)
        for kind in flexible
    ]
    best = None
    for counts in itertools.product(*options):
        remainder = budget - sum(n * catalog.price(k) for k, n in zip(flexible, counts))
        if remainder < 0 or remainder % price:
            continue
        pool = remainder // price
        for n0 in range(max(minimum, math.floor(target[tied[0]]) - 6),
                        min(pool, math.ceil(target[tied[0]]) + 6) + 1):
            for n1 in range(max(minimum, math.floor(target[tied[1]]) - 6),
                            min(pool - n0, math.ceil(target[tied[1]]) + 6) + 1):
                n2 = pool - n0 - n1
                if n2 < minimum:
                    continue
                mixed = dict(zip(flexible, counts)) | dict(zip(tied, (n0, n1, n2)))
                error = sum(
                    ((mixed[k] * catalog.price(k) / budget) - weights[k]) ** 2
                    for k in weights
                )
                error += sum(.00075 for k in weights if mixed[k] == 0)
                if best is None or error < best[0]:
                    best = (error, mixed)
    require(best is not None, f"no exact column fit: {side} {budget}")
    result = {k: n for k, n in best[1].items() if n}
    require(catalog.total(result) == budget, "column cost mismatch")
    return result


def second_waves(catalog):
    waves = []
    require(catalog.price("general") == 280 and catalog.men("general", 1) == 1
            and int(catalog.definition("general")["tier"]) == 4,
            "the approved paid general changed; re-author the plan")
    for index, (at, budget, side_budgets) in enumerate(SECOND, 1):
        columns = {}
        for side, share in zip(SIDES, side_budgets):
            machines = {"catapult": 1, "ballista": 1} if index >= 3 else {}
            captain = {"general": 1} if index == 3 and side == "east" else {}
            troop_budget = share - catalog.total(machines) - catalog.total(captain)
            columns[side] = mixed_column(catalog, troop_budget, side) | machines | captain
        waves.append((3, at, budget, columns))
    return waves


def calendar(catalog, waves, first):
    daily = {}
    for day, at, budget, columns in waves:
        require(sum(catalog.total(roster) for roster in columns.values()) == budget,
                f"authored cost changed at day {day}, second {at}; re-author")
        terms = daily.setdefault(day, {
            "day": day, "clock": 360 if first else 720, "hidden_purse": True,
            "vanguard": 0, "crowd": 300 if first else 6000,
            "exact_script": {"budget": 0, "min_tier": 1 if first else 3,
                             "max_tier": 3 if first else 4},
            **({} if first else {"exit_at": 300, "share": 50, "grace": 90, "residents": 6}),
            "marches": [],
        })
        terms["exact_script"]["budget"] += budget
        for side, roster in columns.items():
            # The general leads the eastern column at second 300; the engine follows.
            kinds = (["general"] if "general" in roster else [])
            kinds += ["catapult"] if "catapult" in roster else []
            kinds += [k for k in ORDER if k in roster]
            kinds += ["ballista"] if "ballista" in roster else []
            require(set(kinds) == set(roster), "unknown authored march kind")
            for kind in kinds:
                count = roster[kind]
                require(0 < count <= 1000, "march squad count outside bounds")
                if kind not in catalog.engines:
                    tier = int(catalog.definition(kind)["tier"])
                    require(terms["exact_script"]["min_tier"] <= tier
                            <= terms["exact_script"]["max_tier"], "authored unit tier changed")
                stamp = at + (60 if kind == "ballista" else 0)
                require(stamp < terms["clock"], "march starts outside battle clock")
                terms["marches"].append({
                    "at": stamp, "from": side, "kind": kind, "men": catalog.men(kind, count),
                })
    for terms in daily.values():
        terms["marches"].sort(key=lambda row: row["at"])  # stable order at equal ticks
        require(len(terms["marches"]) <= 128, "native march row cap")
    expected = {1: 3000, 2: 4000, 3: 5000} if first else {3: 200000}
    require({day: v["exact_script"]["budget"] for day, v in daily.items()} == expected,
            "approved daily budgets changed")
    return list(daily.values())


def strategic_entries(catalog, root):
    legacy = next(row for row in root["entries"] if row["id"] == "union_siege")
    first = copy.deepcopy(legacy)
    second = copy.deepcopy(legacy)
    first.update(id="woyens_first_siege", name="First siege of Woyens", seed=4103, days=3)
    second.update(id="woyens_second_siege", name="Second siege of Woyens", seed=4104, days=3)
    second["scene"] = [
        {"speaker": "bruno", "line": "The Union has returned to Woyens. Hold the castle, my lord."},
    ]
    first["calendar"] = calendar(catalog, FIRST, True)
    second["calendar"] = calendar(catalog, second_waves(catalog), False)
    return [first, second]


def field(key, value):
    return json.dumps(key) + ": " + json.dumps(value, ensure_ascii=False)


def append_rows(lines, rows, tabs):
    for i, row in enumerate(rows):
        lines.append("\t" * tabs + json.dumps(row, ensure_ascii=False)
                     + ("," if i + 1 < len(rows) else ""))


def strategic_suffix(entries):
    """Keep the established compact prologue layout for a reviewable output diff."""
    lines = ["\t" + field(GENERATED[0], DOC) + ",", '\t"strategic_sieges": [']
    for i, row in enumerate(entries):
        lines.append("\t\t{")
        for key, value in row.items():
            if key not in ("scene", "calendar"):
                lines.append("\t\t\t" + field(key, value) + ",")
        lines.append('\t\t\t"scene": [')
        append_rows(lines, row["scene"], 4)
        lines.extend(['\t\t\t],', '\t\t\t"calendar": ['])
        days = row["calendar"]
        for j, terms in enumerate(days):
            lines.append("\t\t\t\t{")
            for key, value in terms.items():
                if key != "marches":
                    lines.append("\t\t\t\t\t" + field(key, value) + ",")
            lines.append('\t\t\t\t\t"marches": [')
            append_rows(lines, terms["marches"], 6)
            lines.append("\t\t\t\t\t]")
            lines.append("\t\t\t\t}" + ("," if j + 1 < len(days) else ""))
        lines.append("\t\t\t]")
        lines.append("\t\t}" + ("," if i + 1 < len(entries) else ""))
    lines.extend(["\t]", "}"])
    return ("\n".join(lines) + "\n").encode("utf-8")


def render(source, entries):
    original = json.loads(source, object_pairs_hook=unique_json)
    legacy = {k: v for k, v in original.items() if k not in GENERATED}
    marker = b',\n\t"_strategic_sieges_doc": '
    if any(key in original for key in GENERATED):
        require(all(key in original for key in GENERATED) and source.count(marker) == 1,
                "unsupported generated suffix layout")
        prefix = source[:source.index(marker)]
    else:
        require(source.endswith(b"\n}\n"), "unsupported legacy prologue layout")
        prefix = source[:-len(b"\n}\n")]
    # Reject an unexpected field after/inside the generated suffix rather than
    # changing it or altering ordinary metadata. All original legacy bytes stay.
    require(json.loads(prefix + b"\n}\n", object_pairs_hook=unique_json) == legacy,
            "legacy metadata would change")
    candidate = prefix + b",\n" + strategic_suffix(entries)
    expected = legacy | {GENERATED[0]: DOC, GENERATED[1]: entries}
    require(json.loads(candidate, object_pairs_hook=unique_json) == expected,
            "generated candidate differs from requested data")
    return candidate


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    source = args.root / "data/prologue.json"
    if args.output.resolve() == source.resolve() or args.output.exists():
        parser.error("output must be a new non-source file")
    try:
        raw = source.read_bytes()
        original = json.loads(raw, object_pairs_hook=unique_json)
        entries = strategic_entries(Catalog(args.root), original)
        candidate = render(raw, entries)
        with args.output.open("xb") as out:
            out.write(candidate)
    except (ValueError, OSError, KeyError, StopIteration) as error:
        parser.exit(2, f"woyens allocator: {error}\n")
    print(f"SHA256 {hashlib.sha256(candidate).hexdigest()}")
    for row in entries:
        print(row["id"], [(d["day"], d["exact_script"]["budget"], len(d["marches"]))
                         for d in row["calendar"]])


if __name__ == "__main__":
    main()
