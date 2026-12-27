#!/usr/bin/env python3
"""Audit the dormant captain gear draft. This is not a gameplay loader."""
import argparse
from collections import Counter
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "data/captain_equipment.json"
RUSSIAN = ROOT / "data/i18n/captain_equipment_ru.po"
SLOT_TIERS = {
    "ring": (15, 10, 5), "chest": (13, 8, 4), "weapon": (15, 10, 5),
    "greaves": (8, 5, 2), "boots": (8, 5, 2), "pendant": (10, 7, 3), "cloak": (10, 7, 3),
}
FORGE_SLOTS = frozenset({"chest", "weapon", "greaves", "boots"})
FORGE_TIERS = (44, 28, 13)
COMPANY_ROLES = ("foot", "ranged", "mounted", "engine")
ROLES = ("any", *COMPANY_ROLES)
PRICE = ((500, 1200), (1300, 2500), (2700, 4350))
# Individual caps by tier; the final number is an all-slots ceiling for that stat.
LIMITS = {
    "officer_hp_percent": (4, 5, 7, 20),
    "officer_attack_percent": (2, 4, 6, 15),
    "officer_armor": (2, 2, 3, 3),
    "officer_move_percent": (1, 2, 3, 8),
    "company_morale": (2, 3, 3, 4),
    "company_cohesion": (2, 3, 3, 5),
    "company_damage_percent": (3, 4, 4, 6),
    "company_guard_percent": (2, 3, 3, 5),
}
# What a piece lends to every squad of one arm: the ceilings are the whole army's.
ARMS = ("foot", "ranged", "mounted")
ARMY = {
    "attack_percent": (4, 5, 7, 12),
    "armor": (1, 1, 1, 2),
    "move_percent": (3, 4, 5, 10),
    "health_percent": (4, 6, 8, 12),
}
LIMITS.update({f"army_{arm}_{stat}": caps for arm in ARMS for stat, caps in ARMY.items()})
ITEM_FIELDS = {"id", "name", "slot", "tier", "price", "role", "bonuses"}
ID = re.compile(r"[a-z][a-z0-9]*(?:_[a-z0-9]+)+\Z")
SLOT_CAPACITY = {slot: 3 if slot == "ring" else 1 for slot in SLOT_TIERS}


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)


def strict_object(pairs: list[tuple[str, object]]) -> dict:
    result = {}
    for key, value in pairs:
        require(key not in result, f"duplicate JSON field {key}")
        result[key] = value
    return result


def read_catalog(path: Path = CATALOG) -> dict:
    return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=strict_object)


def read_labels(path: Path = RUSSIAN) -> dict[str, str]:
    """The draft uses standalone, one-line gettext messages, not active PO imports."""
    messages: dict[str, str] = {}
    seen_header = False
    for block in path.read_text(encoding="utf-8").strip().split("\n\n"):
        rows = [line for line in block.splitlines() if line and not line.startswith("#")]
        if not rows:
            continue
        if rows[0] == 'msgid ""':
            require(not seen_header and '"Language: ru\\n"' in rows, "expected one Russian PO header")
            seen_header = True
            continue
        require(
            len(rows) == 2 and rows[0].startswith("msgid ") and rows[1].startswith("msgstr "),
            f"expected a single-line msgid/msgstr pair near {rows[0]}",
        )
        en, ru = (json.loads(line.split(" ", 1)[1]) for line in rows)
        require(type(en) is str and bool(en) and en not in messages, f"duplicate/invalid label {en}")
        require(
            type(ru) is str and ru.strip() == ru and re.search(r"[А-Яа-яЁё]", ru) is not None,
            f"{en}: missing a Russian display label",
        )
        messages[en] = ru
    require(seen_header, "missing Russian PO header")
    require(len({s.casefold() for s in messages.values()}) == len(messages), "duplicate Russian names")
    return messages


def sources_for(slot: str) -> tuple[str, ...]:
    require(slot in SLOT_TIERS, f"unknown slot {slot}")
    return ("market", "forge") if slot in FORGE_SLOTS else ("market",)


def _entry(row: dict, number: int) -> tuple:
    path = f"items[{number}]"
    require(isinstance(row, dict) and set(row) == ITEM_FIELDS, f"{path}: incorrect fields")
    item_id, name, slot = row["id"], row["name"], row["slot"]
    require(type(slot) is str and slot in SLOT_TIERS, f"{path}: invalid slot")
    require(
        type(item_id) is str and ID.fullmatch(item_id) is not None and item_id.startswith(slot + "_"),
        f"{path}: expected stable ASCII {slot}_... ID",
    )
    path = item_id
    require(
        type(name) is str and name.isascii() and name.isprintable() and bool(name) and name.strip() == name,
        f"{path}: expected a non-empty English label",
    )
    tier, price, role, bonuses = (row[key] for key in ("tier", "price", "role", "bonuses"))
    require(type(tier) is int and 1 <= tier <= 3, f"{path}: invalid tier")
    low, high = PRICE[tier - 1]
    require(type(price) is int and low <= price <= high, f"{path}: price outside {low}..{high}")
    require(role in ROLES, f"{path}: unknown company role")
    require(
        isinstance(bonuses, dict) and 1 <= len(bonuses) <= (3 if tier == 3 else 2),
        f"{path}: expected 1 or 2 fixed bonuses, at most 3 for tier III",
    )
    for key, amount in bonuses.items():
        require(key in LIMITS, f"{path}: unknown stat {key}")
        ceiling = LIMITS[key][tier - 1]
        require(type(amount) is int and 1 <= amount <= ceiling, f"{path}: {key} outside 1..{ceiling}")
    require(
        role == "any" or any(key.startswith("company_") for key in bonuses),
        f"{path}: company role gates no company bonus",
    )
    return slot, role, tuple(sorted(bonuses.items()))


def validate(catalog: dict, labels: dict[str, str]) -> list[dict]:
    require(isinstance(catalog, dict) and set(catalog) == {"version", "items"}, "incorrect root fields")
    require(type(catalog["version"]) is int and catalog["version"] == 1, "unsupported schema version")
    items = catalog["items"]
    require(isinstance(items, list) and len(items) == 155, "expected 155 literal item kinds")
    ids, names, profiles = set(), set(), set()
    counts: Counter = Counter()
    forge: Counter = Counter()
    for number, row in enumerate(items, 1):
        signature = _entry(row, number)
        item_id, name, slot, tier = (row[key] for key in ("id", "name", "slot", "tier"))
        require(item_id not in ids, f"duplicate ID {item_id}")
        require(name.casefold() not in names, f"duplicate English name {name}")
        require(signature not in profiles, f"{item_id}: duplicate bonus profile in {slot}")
        ids.add(item_id)
        names.add(name.casefold())
        profiles.add(signature)
        counts[slot, tier] += 1
        if "forge" in sources_for(slot):
            forge[tier] += 1
    _price_choices(items)
    for slot, expected in SLOT_TIERS.items():
        found = tuple(counts[slot, tier] for tier in (1, 2, 3))
        require(found == expected, f"{slot}: expected {expected}, got {found}")
    require(tuple(forge[tier] for tier in (1, 2, 3)) == FORGE_TIERS, f"invalid forge split: {forge}")
    require(sum(forge.values()) == 85, "expected 85 forge kinds and 70 market-only")
    require({row["name"] for row in items} == labels.keys(), "Russian labels do not match item names")
    require(min(row["price"] for row in items) == 500, "catalog must start at 500 gold")
    require(max(row["price"] for row in items) == 4350, "catalog must end at 4350 gold")
    return items


def _price_choices(items: list[dict]) -> None:
    for row in items:
        for other in items:
            dominated = (
                other is not row
                and (other["slot"], other["tier"]) == (row["slot"], row["tier"])
                and other["role"] in ("any", row["role"])
                and other["price"] <= row["price"]
                and all(other["bonuses"].get(key, 0) >= value for key, value in row["bonuses"].items())
            )
            require(not dominated, f'{row["id"]}: eclipsed by cheaper/equal {other["id"]}')


def _effective(row: dict, stat: str, company_role: str | None) -> int:
    if stat.startswith("company_") and (company_role is None or row["role"] not in {"any", company_role}):
        return 0
    return row["bonuses"].get(stat, 0)


def audit_loadout(items: list[dict], company_role: str | None) -> tuple[dict, dict]:
    """Reference sums for authoring tests only. No economy, saves, or native inputs."""
    require(company_role is None or company_role in COMPANY_ROLES, "invalid assigned company role")
    slots = Counter(row["slot"] for row in items)
    require(
        all(slot in SLOT_CAPACITY and count <= SLOT_CAPACITY[slot] for slot, count in slots.items()),
        "loadout exceeds slot capacity",
    )
    raw = {stat: sum(_effective(row, stat, company_role) for row in items) for stat in LIMITS}
    return raw, {stat: min(raw[stat], limits[-1]) for stat, limits in LIMITS.items()}


def worst_raw(items: list[dict], stat: str, company_role: str | None) -> int:
    """Independent per-stat upper bound, conservatively allowing three identical rings."""
    return sum(
        count * max(_effective(item, stat, company_role) for item in items if item["slot"] == slot)
        for slot, count in SLOT_CAPACITY.items()
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--catalog", type=Path, default=CATALOG)
    parser.add_argument("--ru-po", type=Path, default=RUSSIAN)
    parser.add_argument("--items", action="store_true", help="export a TSV with explicit item sources")
    args = parser.parse_args()
    try:
        labels = read_labels(args.ru_po)
        items = validate(read_catalog(args.catalog), labels)
    except (OSError, ValueError) as exc:
        parser.exit(1, f"Captain equipment draft invalid: {exc}\n")
    if args.items:
        print("id\tslot\ttier\tgold\trole\tsources\ten\tru\tbonuses")
        for row in items:
            en = row["name"]
            print("\t".join([
                row["id"], row["slot"], str(row["tier"]), str(row["price"]), row["role"],
                "+".join(sources_for(row["slot"])), en, labels[en],
                ",".join(f"{k}:+{v}" for k, v in row["bonuses"].items()),
            ]))
        return
    print("155 market items (79/52/24); 85 also forged (44/28/13); 70 market-only.")
    print("155 English + 155 Russian names; 9 equipped slots; no random bonus rolls.")
    for stat, limits in LIMITS.items():
        ceiling = limits[-1]
        raw = max(worst_raw(items, stat, role) for role in COMPANY_ROLES)
        print(f"{stat}: worst raw +{raw}, projected max +{min(ceiling, raw)} (cap +{ceiling})")


if __name__ == "__main__":
    main()
