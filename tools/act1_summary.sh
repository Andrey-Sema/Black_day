#!/usr/bin/env bash
# Render an Act 1 report from two checked process outcomes and their logs.
# Usage: act1_summary.sh DOC PREP_LOG NO_PREP_LOG OUT_MD OUT_JSON SHA PREP_OUTCOME NO_PREP_OUTCOME
set -euo pipefail
if [[ $# == 1 && $1 == --self-test ]]; then
  python3 - "$0" <<'PYTEST'
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

script = str(Path(sys.argv[1]).resolve())
doc = Path("docs/ACT1_CPP.md").read_text(encoding="utf-8")
ids = re.findall(r"^\| ([a-z0-9_]+) \| (оборона|штурм) \|", doc, re.MULTILINE)
assert len(ids) == len({scene for scene, _ in ids}) == 12, "expected 12 documented scene IDs"
header = "| Scene | Kind | Days | Battles on C++ | Result | Next |"
sha = "a" * 40


def log(ready):
    rows = [header, "|---|---|---:|---:|---|---|"]
    for i, (scene, kind) in enumerate(ids):
        verdict = "C++" if i < ready else "d1: lost (C++ ran up to here)"
        rows.append(f"| {scene} | {'assault' if kind == 'штурм' else 'defense'} | 3 | 1 | {verdict} |  |")
    return "\n".join(rows) + f"\nAct 1 on C++: {ready}/12 scenes\n"


with tempfile.TemporaryDirectory() as directory:
    base = Path(directory)
    document, prep, no_prep, markdown, report = [
        base / name for name in ("doc", "prep", "no-prep", "summary.md", "scenes.json")
    ]
    zero = re.sub(r"Итог:\s*\d+\s+из\s+12", "Итог: 0 из 12", doc)
    two = zero.replace("Итог: 0 из 12", "Итог: 2 из 12")
    assert zero != two, "missing documented baseline"

    def check(label, source, first, second, counts, *, outcomes=("success", "success"),
              warning=False, baseline=True, revision=sha):
        document.write_text(source, encoding="utf-8")
        for path, contents in ((prep, first), (no_prep, second)):
            path.unlink(missing_ok=True)
            if contents is not None:
                path.write_text(contents, encoding="utf-8")
        result = subprocess.run(
            [script, str(document), str(prep), str(no_prep), str(markdown), str(report),
             revision, *outcomes], capture_output=True, text=True
        )
        assert result.returncode == (0 if None not in counts else 1), (
            label, result.stdout, result.stderr
        )
        assert ("::warning::" in result.stdout) == warning, label
        data = json.loads(report.read_text(encoding="utf-8"))
        rendered = markdown.read_text(encoding="utf-8")
        assert data["schema_version"] == data["act"] == 1, label
        assert data["source_commit"] == (sha if revision == sha else None), label
        assert data["documented_baseline"]["total_scenes"] == (12 if baseline else None), label
        assert rendered.count(header) == int(baseline) * 2, label
        for mode, count, argv in zip(("prepared", "no_prep"), counts, ([], ["--", "--no-prep"])):
            run = data["modes"][mode]
            assert run["arguments"] == argv and run["ready_scenes"] == count, (label, mode)
            assert run["status"] == ("no_result" if count is None else "confirmed"), (label, mode)
            expected = [scene for scene, _ in ids] if baseline else []
            assert [row["scene_id"] for row in run["scenes"]] == expected, (label, mode)
            if count is None:
                assert run["reason"] and all(
                    row["status"] == "no_result" and row["result"] is None
                    and row["native_battles"] is None for row in run["scenes"]
                ), (label, mode)
            else:
                assert run["reason"] is None
                assert count == sum(row["status"] == "complete" for row in run["scenes"])
                for row in run["scenes"]:
                    assert "| " + " | ".join(str(row[k]) for k in (
                        "scene_id", "kind", "days", "native_battles", "result", "next"
                    )) + " |" in rendered, (label, mode)
        assert rendered.count("No confirmed result") == counts.count(None), label
        print("PASS", label)

    scene = ids[0][0]
    check("confirmed zero", zero, log(0), log(0), (0, 0))
    check("regression only warns", two, log(1), log(2), (1, 2), warning=True)
    check("all scenes", zero, log(12), log(12), (12, 12))
    check("missing native library", zero, "The native library is not loaded\n" + log(0), log(0),
          (None, 0))
    check("engine error", zero, log(0) + "ERROR: failed\n", log(0), (None, 0))
    check("missing scene", zero, log(0).replace(f"| {scene} |", "| unknown |"), log(0), (None, 0))
    check("duplicate scene", zero, log(0).replace(f"| {ids[1][0]} |", f"| {scene} |"), log(0),
          (None, 0))
    check("wrong kind", zero, log(0).replace(f"| {scene} | defense", f"| {scene} | assault"), log(0),
          (None, 0))
    check("wrong total", zero, log(0).replace("0/12 scenes", "1/12 scenes"), log(0), (None, 0))
    check("truncated log", zero, header + "\n", log(0), (None, 0))
    check("failed process despite complete output", zero, log(12), log(0), (None, 0),
          outcomes=("failure", "success"))
    check("skipped after failed build", zero, None, None, (None, None),
          outcomes=("skipped", "skipped"))
    check("missing log after successful step", zero, None, log(12), (None, 12))
    check("missing baseline", zero.replace("Итог: 0 из 12", "Итог неизвестен"), log(0), log(0),
          (None, None), baseline=False)
    check("invalid baseline", zero.replace("Итог: 0 из 12", "Итог: 0 из 13"), log(0), log(0),
          (None, None), baseline=False)
    check("missing exact revision", zero, log(12), log(12), (None, None), revision="main")
print("16/16 act1_summary checks passed")
PYTEST
  exit 0
fi
if [[ $# != 8 ]]; then
  echo 'Usage: act1_summary.sh DOC PREP_LOG NO_PREP_LOG OUT_MD OUT_JSON SHA PREP_OUTCOME NO_PREP_OUTCOME' >&2
  exit 2
fi
python3 - "$@" <<'PY'
import html
import json
import re
import sys
from pathlib import Path


HEADER = "| Scene | Kind | Days | Battles on C++ | Result | Next |"
SEPARATOR = "|---|---|---:|---:|---|---|"
MODES = (
    ("prepared", "With preparation", []),
    ("no_prep", "Without preparation", ["--", "--no-prep"]),
)
ROW = re.compile(r"\| ([a-z0-9_]+) \| (assault|defense) \| (\d+) \| (\d+) \| (.+) \| (.*) \|")


def baseline(path):
    text = path.read_text(encoding="utf-8")
    totals = re.findall(r"Итог:\s*(\d+)\s+из\s+(\d+)", text)
    if len(totals) != 1:
        raise ValueError("Expected one documented 'Итог: N из M' baseline")
    passed, total = map(int, totals[0])
    if total != 12 or passed > total:
        raise ValueError("The documented act-one baseline must be N/12")
    # This table defines the scope. Incidental PR tables are not scene rows.
    block = re.search(r"\| Сцена \| Вид \| Дней \|[^\n]*\n\|[-|: ]+\|\n((?:\|[^\n]*\|\n)+)", text)
    if not block:
        raise ValueError("The documented act-one scene table is missing")
    kinds = {"оборона": "defense", "штурм": "assault"}
    scenes = {}
    for line in block.group(1).splitlines():
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if (len(cells) != 5 or not re.fullmatch(r"[a-z0-9_]+", cells[0])
                or cells[0] in scenes or cells[1] not in kinds):
            raise ValueError("Malformed or duplicate documented act-one scene row")
        scenes[cells[0]] = kinds[cells[1]]
    if len(scenes) != total:
        raise ValueError("The documented table must contain 12 distinct scenes")
    return passed, scenes


def parse(path, expected):
    lines = Path(path).read_text(encoding="utf-8").splitlines()
    if any("The native library is not loaded" in line for line in lines):
        raise ValueError("The native library did not load")
    if any(re.search(r"SCRIPT ERROR|Parse Error|ERROR:|Assertion failed", line) for line in lines):
        raise ValueError("Godot reported an error")
    headers = [i for i, line in enumerate(lines) if line.strip() == HEADER]
    totals = [(i, m) for i, line in enumerate(lines)
              if (m := re.fullmatch(r"Act 1 on C\+\+: (\d+)/(\d+) scenes", line.strip()))]
    if len(headers) != 1 or len(totals) != 1 or headers[0] >= totals[0][0]:
        raise ValueError("Missing, duplicate or misordered table/total")
    rows = {}
    for line in lines[headers[0] + 1:totals[0][0]]:
        match = ROW.fullmatch(line.strip())
        if not match:
            continue
        scene, kind, days, battles, result, next_text = match.groups()
        if scene in rows or expected.get(scene) != kind:
            raise ValueError(f"Unexpected or duplicate scene row: {scene}")
        status = "complete" if result == "C++" else "not_complete"
        rows[scene] = scene_row(scene, kind, status, result, int(days), int(battles), next_text)
    if rows.keys() != expected.keys():
        raise ValueError("Scene rows do not match the documented 12")
    done, total = map(int, totals[0][1].groups())
    if total != len(expected) or done != sum(row["status"] == "complete" for row in rows.values()):
        raise ValueError("Total does not match the scene rows")
    return done, [rows[scene] for scene in expected]


def scene_row(scene, kind, status, result=None, days=None, battles=None, next_text=None):
    return {
        "scene_id": scene, "kind": kind, "status": status, "result": result,
        "days": days, "native_battles": battles, "next": next_text,
    }


def summarize(path, outcome, arguments, expected, setup_error):
    run = {
        "arguments": arguments, "status": "no_result", "ready_scenes": None,
        "total_scenes": len(expected) or None, "reason": setup_error,
        "scenes": [scene_row(scene, kind, "no_result") for scene, kind in expected.items()],
    }
    if setup_error:
        return run
    if outcome != "success":
        run["reason"] = f"Godot step outcome: {outcome or 'unknown'}"
        return run
    try:
        count, rows = parse(path, expected)
    except (OSError, UnicodeError, ValueError) as error:
        run["reason"] = str(error)
    else:
        run.update(status="confirmed", ready_scenes=count, reason=None, scenes=rows)
    return run


def cell(value):
    return "—" if value is None else html.escape(str(value), quote=False).replace("|", "&#124;")


def markdown(report):
    lines = ["# Act 1 C++ ownership", ""]
    if report["source_commit"]:
        lines.extend((f"Tested source: {report['source_commit']}.", ""))
    documented = report["documented_baseline"]
    if documented["ready_scenes"] is not None:
        lines.extend((
            f"Documented baseline: **{documented['ready_scenes']}/{documented['total_scenes']}**.",
            "Losses and admissions that stop before the entire scene completes are not counted.",
            "",
        ))
    for key, label, _ in MODES:
        run = report["modes"][key]
        count = f"{run['ready_scenes']}/{run['total_scenes']}" if run["status"] == "confirmed" else "No confirmed result"
        lines.extend((f"## {label}: {count}", ""))
        if run["reason"]:
            lines.extend((f"Reason: {cell(run['reason'])}", ""))
        if run["scenes"]:
            lines.extend((HEADER, SEPARATOR))
            for row in run["scenes"]:
                verdict = row["result"] if row["status"] != "no_result" else "No result"
                fields = (row["scene_id"], row["kind"], row["days"], row["native_battles"], verdict, row["next"])
                lines.append("| " + " | ".join(cell(value) for value in fields) + " |")
            lines.append("")
    return "\n".join(lines)


def main():
    doc, prep_log, no_prep_log, out_md, out_json, sha, prep_outcome, no_prep_outcome = sys.argv[1:]
    document_error = None
    try:
        count, expected = baseline(Path(doc))
    except (OSError, UnicodeError, ValueError) as error:
        document_error = str(error)
        count, expected = None, {}
    source_commit = sha if re.fullmatch(r"[0-9a-f]{40}", sha) else None
    setup_error = document_error or (None if source_commit else "Exact checkout commit is missing")
    report = {
        "schema_version": 1, "act": 1, "source_commit": source_commit,
        "documented_baseline": {
            # The file is from this checkout; the historical baseline run has no recorded SHA.
            "path": doc, "document_commit": source_commit,
            "ready_scenes": count, "total_scenes": len(expected) or None,
        },
        "modes": {
            key: summarize(path, outcome, argv, expected, setup_error)
            for (key, _, argv), path, outcome in zip(
                MODES, (prep_log, no_prep_log), (prep_outcome, no_prep_outcome)
            )
        },
    }
    Path(out_json).write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8")
    Path(out_md).write_text(markdown(report), encoding="utf-8")
    failed = False
    for key, label, _ in MODES:
        run = report["modes"][key]
        if run["status"] == "no_result":
            print(f"act1_summary {label}: {run['reason']}", file=sys.stderr)
            failed = True
        elif run["ready_scenes"] < count:
            print(f"::warning::Act 1 C++ {label}: {run['ready_scenes']}/{len(expected)} "
                  f"is below the documented {count}/{len(expected)}")
    return int(failed)


try:
    sys.exit(main())
except OSError as error:
    print(f"act1_summary: {error}", file=sys.stderr)
    sys.exit(1)
PY
