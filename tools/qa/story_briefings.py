#!/usr/bin/env python3
"""Check the actual bilingual story briefings and stage reviewed dialogue drafts."""
from __future__ import annotations

import argparse
from collections import defaultdict
from copy import deepcopy
from dataclasses import dataclass
from hashlib import sha256
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[2]
CATALOGS = ("data/story.json", "data/prologue.json")
RUSSIAN = "data/i18n/ru.po"
EQUIPMENT = "data/i18n/captain_equipment_ru.po"
SCENE_ID = re.compile(r"[a-z0-9_]{1,28}\Z")
PO_FIELD = re.compile(r'(msgctxt|msgid(?:_plural)?|msgstr(?:\[\d+\])?)\s+(".*")\Z')
ALLY_SPEAKERS = frozenset({"captain", "marshal", "warden", "bruno"})


@dataclass(frozen=True)
class Message:
    where: str
    text: str
    fuzzy: bool
    plural: bool


def require(condition: bool, where: str, problem: str) -> None:
    if not condition:
        raise ValueError(f"{where}: {problem}")


def strict_object(pairs: list[tuple[str, object]]) -> dict:
    result = {}
    for key, value in pairs:
        require(key not in result, "JSON", f"duplicate field {key!r}")
        result[key] = value
    return result


def reject_constant(token: str) -> None:
    raise ValueError(f"non-JSON number {token!r}")


def parse_json(raw: str, where: str) -> dict:
    try:
        value = json.loads(raw, object_pairs_hook=strict_object, parse_constant=reject_constant)
    except ValueError as error:
        raise ValueError(f"{where}: {error}") from error
    require(isinstance(value, dict), where, "expected a JSON object")
    return value


def parse_po(raw: str, path: str) -> dict[str, list[Message]]:
    """Index active contextless keys, preserving ambiguity rather than choosing one."""
    result = defaultdict(list)
    fields: dict[str, str] = {}
    flags: set[str] = set()
    last = ""
    start = 1
    for line_no, line in enumerate([*raw.splitlines(), ""], 1):
        line = line.strip()
        match = PO_FIELD.fullmatch(line)
        name = match[1] if match else ""
        new_record = name in {"msgctxt", "msgid"} and "msgid" in fields
        if not line or new_record or (line.startswith("#") and "msgid" in fields):
            if fields:
                require("msgid" in fields, f"{path}:{start}", "missing msgid")
                key = fields["msgid"]
                plural = "msgid_plural" in fields
                require(
                    any(k.startswith("msgstr[") for k in fields) if plural else "msgstr" in fields,
                    f"{path}:{start}",
                    "missing msgstr",
                )
                if key and "msgctxt" not in fields:
                    result[key].append(
                        Message(f"{path}:{start}", fields.get("msgstr", ""), "fuzzy" in flags, plural)
                    )
                fields.clear()
            flags.clear()
            last = ""
        if not line:
            continue
        if line.startswith("#,"):
            flags.update(flag.strip() for flag in line[2:].split(","))
        elif line.startswith("#"):
            continue
        elif match:
            require(name not in fields, f"{path}:{line_no}", f"repeated PO field {name}")
            if not fields:
                start = line_no
            fields[name] = json.loads(match[2])
            last = name
        elif line.startswith('"') and last:
            value = json.loads(line)
            require(isinstance(value, str), f"{path}:{line_no}", "invalid PO continuation")
            fields[last] += value
        else:
            raise ValueError(f"{path}:{line_no}: expected a PO field or quoted continuation")
    return dict(result)


def text_value(value: object) -> bool:
    return isinstance(value, str) and bool(value.strip()) and "\0" not in value


def clean_line(value: object, where: str) -> str:
    require(text_value(value), where, "expected non-empty text")
    require(value == value.strip(), where, "leading/trailing whitespace changes the translation key")
    return value


class Briefings:
    def __init__(self, root: Path) -> None:
        self.raw = {
            name: (root / name).read_bytes().decode("utf-8") for name in (*CATALOGS, RUSSIAN)
        }
        if (root / EQUIPMENT).is_file():
            self.raw[EQUIPMENT] = (root / EQUIPMENT).read_bytes().decode("utf-8")
        self.catalogs = {name: parse_json(self.raw[name], name) for name in CATALOGS}
        self.index: dict[str, tuple[str, int, dict]] = {}
        self.messages = defaultdict(list)
        for name in (RUSSIAN, EQUIPMENT):
            if name in self.raw:
                for key, items in parse_po(self.raw[name], name).items():
                    self.messages[key].extend(items)
        self.errors: list[str] = []
        self.referenced: set[str] = set()
        self.views: dict[str, dict] = {}
        self._validate()

    def _translation(self, key: str, where: str) -> str:
        self.referenced.add(key)
        found = self.messages.get(key, [])
        if not found:
            raise ValueError(f"{where}: missing Russian msgid {key!r}")
        if len(found) != 1:
            locations = ", ".join(msg.where for msg in found)
            raise ValueError(f"{where}: ambiguous Russian msgid {key!r} ({locations})")
        msg = found[0]
        require(not msg.fuzzy, where, f"fuzzy Russian msgid at {msg.where}")
        require(not msg.plural, where, f"expected singular Russian msgid at {msg.where}")
        return clean_line(msg.text, f"{where}: Russian text at {msg.where}")

    def _line(self, raw: object, act: int, where: str) -> dict:
        require(isinstance(raw, dict) and raw.keys() == {"speaker", "line"}, where, "expected speaker and line")
        speaker = raw["speaker"]
        opponents = self.catalogs[CATALOGS[0]].get("act_opponents", [])
        require(
            isinstance(speaker, str) and (speaker in ALLY_SPEAKERS or speaker == opponents[act - 1]),
            where,
            f"speaker {speaker!r} is not a briefing speaker or this act's opponent",
        )
        return {"speaker": speaker, "line": clean_line(raw["line"], where)}

    def _validate(self) -> None:
        opponents = self.catalogs[CATALOGS[0]].get("act_opponents")
        require(isinstance(opponents, list) and opponents and all(text_value(x) for x in opponents),
                CATALOGS[0], "expected act_opponents")
        for path, catalog in self.catalogs.items():
            entries = catalog.get("entries")
            require(isinstance(entries, list) and entries, path, "expected nonempty entries")
            for ordinal, row in enumerate(entries):
                where = f"{path}:entries[{ordinal}]"
                try:
                    require(isinstance(row, dict), where, "expected a scene object")
                    identity = row.get("id")
                    require(isinstance(identity, str) and SCENE_ID.fullmatch(identity), where, "invalid scene ID")
                    where = f"{path}:{identity}"
                    require(identity not in self.index, where, "duplicate ID across story/prologue")
                    self.index[identity] = path, ordinal, row
                    self.views[identity] = self._view(identity, row, opponents, where)
                except ValueError as error:
                    self.errors.append(str(error))

    def _view(self, identity: str, row: dict, opponents: list[str], where: str) -> dict:
        act = row.get("act")
        require(type(act) is int and 1 <= act <= len(opponents), where, "invalid act for briefing speaker")
        title = clean_line(row.get("name"), f"{where}.name")
        title_ru = self._translation(f"mission.{identity}", f"{where}.name")
        scene = row.get("scene")
        require(isinstance(scene, list) and 1 <= len(scene) <= 6, where, "expected 1–6 briefing lines")
        lines = []
        for index, raw in enumerate(scene, 1):
            line_where = f"{where}.scene[{index}]"
            line = self._line(raw, act, line_where)
            lines.append({
                "speaker": line["speaker"],
                "en": line["line"],
                "ru": self._translation(line["line"], line_where),
            })
        view = {"id": identity, "title": {"en": title, "ru": title_ru}, "lines": lines}
        view["revision"] = sha256(dump(view).encode("utf-8")).hexdigest()
        return view

    def check(self) -> dict:
        require(not self.errors, "briefing preflight", "\n  " + "\n  ".join(self.errors))
        return {
            "missions": len(self.views),
            "lines": sum(len(view["lines"]) for view in self.views.values()),
            "translation_keys": len(self.referenced),
            "unrelated_duplicate_msgids": {
                key: [msg.where for msg in messages]
                for key, messages in sorted(self.messages.items())
                if len(messages) > 1 and key not in self.referenced
            },
        }

    def worksheet(self, identities: list[str]) -> dict:
        self.check()
        require(len(identities) == len(set(identities)), "export", "repeated scene ID")
        for identity in identities:
            require(identity in self.views, "export", f"unknown scene {identity!r}")
        chosen = set(identities) or set(self.views)
        return {"format": 1, "briefings": [v for k, v in self.views.items() if k in chosen]}

    def stage(self, draft: dict) -> tuple[dict[str, str], list[str]]:
        self.check()
        at = "worksheet"
        require(draft.keys() == {"format", "briefings"} and type(draft["format"]) is int
                and draft["format"] == 1, at, "expected briefing worksheet format 1")
        edits = draft["briefings"]
        require(isinstance(edits, list) and edits, at, "expected nonempty briefing list")
        out = dict(self.raw)
        changed_catalogs = deepcopy(self.catalogs)
        touched: set[str] = set()
        revised: list[str] = []
        changed_paths: set[str] = set()
        new_messages: dict[str, str] = {}
        for edit in edits:
            require(isinstance(edit, dict) and edit.keys() == {"id", "title", "lines", "revision"},
                    at, "each briefing needs id, title, lines and revision")
            identity = edit["id"]
            require(isinstance(identity, str) and identity in self.views, at, f"unknown scene {identity!r}")
            where = f"{at}:{identity}"
            require(identity not in touched, where, "duplicate draft scene")
            touched.add(identity)
            original = self.views[identity]
            require(edit["revision"] == original["revision"], where, "stale worksheet; export again")
            require(edit["title"] == original["title"], where, "title is a read-only reference")
            raw_lines = edit["lines"]
            require(isinstance(raw_lines, list) and 1 <= len(raw_lines) <= 6, where, "expected 1–6 lines")
            path, ordinal, record = self.index[identity]
            fresh = []
            for index, raw in enumerate(raw_lines, 1):
                line_where = f"{where}.lines[{index}]"
                require(isinstance(raw, dict) and raw.keys() == {"speaker", "en", "ru"}, line_where,
                        "expected speaker, en and ru")
                line = self._line({"speaker": raw["speaker"], "line": raw["en"]}, record["act"], line_where)
                translated = clean_line(raw["ru"], f"{line_where}.ru")
                key = line["line"]
                if key in self.messages:
                    require(
                        self._translation(key, line_where) == translated, line_where,
                        "different Russian text for an existing global msgid; review the PO separately",
                    )
                else:
                    require(new_messages.setdefault(key, translated) == translated, line_where,
                            "one new English msgid has multiple Russian translations")
                fresh.append(line)
            if fresh != record["scene"]:
                changed_catalogs[path]["entries"][ordinal]["scene"] = fresh
                changed_paths.add(path)
                revised.append(identity)
        for path in changed_paths:
            out[path] = dump(changed_catalogs[path])
        if new_messages:
            newline = "\r\n" if "\r\n" in out[RUSSIAN] else "\n"
            appended = newline.join(
                f"msgid {quoted(key)}{newline}msgstr {quoted(value)}{newline}"
                for key, value in sorted(new_messages.items())
            )
            out[RUSSIAN] = out[RUSSIAN].rstrip("\r\n") + 2 * newline + appended
        return out, revised


def quoted(text: str) -> str:
    return json.dumps(text, ensure_ascii=False)


def dump(value: object) -> str:
    return json.dumps(value, ensure_ascii=False, indent="\t") + "\n"


def write_new_tree(files: dict[str, str], output: Path) -> None:
    # Reserve a new destination; validation occurs before creating any candidate files.
    output.mkdir()
    for name, content in files.items():
        target = output / name
        target.parent.mkdir(parents=True, exist_ok=True)
        with target.open("x", encoding="utf-8", newline="") as stream:
            stream.write(content)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=ROOT)
    sub = parser.add_subparsers(dest="mode", required=True)
    sub.add_parser("check", help="check installed-format catalogs and exact Russian keys")
    export = sub.add_parser("export", help="print a bilingual worksheet for edits")
    export.add_argument("--scene", action="append", default=[])
    stage = sub.add_parser("stage", help="write a candidate to a new directory, never to live data")
    stage.add_argument("worksheet", type=Path)
    stage.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    try:
        source = Briefings(args.root)
        if args.mode == "check":
            result = source.check()
        elif args.mode == "export":
            result = source.worksheet(args.scene)
        else:
            draft = parse_json(args.worksheet.read_text(encoding="utf-8"), args.worksheet.name)
            files, modified = source.stage(draft)
            write_new_tree(files, args.out)
            result = {"revised": modified, "output": str(args.out)}
        print(dump(result), end="")
        return 0
    except (OSError, ValueError) as error:
        print(error, file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
