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


def log(ready, changed=None, successors=None):
    changed = changed or {}
    successors = successors or {}
    rows = [header, "|---|---|---:|---:|---|---|"]
    for i, (scene, kind) in enumerate(ids):
        verdict = "C++" if i < ready else "d1: lost (C++ ran up to here)"
        verdict, battles = changed.get(scene, (verdict, 3 if verdict == "C++" else 1))
        rows.append(f"| {scene} | {'assault' if kind == 'штурм' else 'defense'} | 3 | {battles} | {verdict} | {successors.get(scene, '')} |")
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
        return data, rendered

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
    first, second, third, fourth = [scene for scene, _ in ids[:4]]

    known = {
        first: ("отказ в д1", "д1 и ночной рейд на C++, отказ в д2"),
        second: ("все 5 дней на C++, проигрыш в д5", "то же"),
        third: ("отказ в д1", "отказ в д1"),
        fourth: ("не проверено", "не проверено"),
    }

    def reference(match):
        scene = match[2]
        return match[1] + " | ".join(known[scene]) + " |" if scene in known else match[0]

    reference_doc = re.sub(r"^(\| ([a-z0-9_]+) \| (?:оборона|штурм) \| \d+ \| ).+ \|$",
                           reference, zero, flags=re.MULTILINE)
    admission = "refused at tick 0: the owner's admission checks refused this battle (state, roster or rules)"
    defeat = "d5: lost (C++ ran up to here)"
    prepared = log(0, {first: ("d1: " + admission, 0), second: (defeat, 5),
                       third: ("d1: " + admission, 0),
                       fourth: ("d2: Native siege stopped at tick 440: proof mismatch", 1)})
    without_preparation = log(0, {first: ("d3 raid: " + admission, 4), second: (defeat, 5),
                      third: ("d1: no outcome after 2280 ticks", 0),
                      fourth: ("d1: diagnostic ERROR: in scene result, not an engine log", 0)})
    data, output = check("admission groups, real defeats, and changed days at zero ready delta",
                         reference_doc, prepared, without_preparation, (0, 0))
    modes = data["modes"]
    assert modes["prepared"]["ready_delta"] == modes["no_prep"]["ready_delta"] == 0
    prep_rows = {row["scene_id"]: row for row in modes["prepared"]["scenes"]}
    no_prep_rows = {row["scene_id"]: row for row in modes["no_prep"]["scenes"]}
    grouped = next(g for g in modes["prepared"]["reason_groups"] if g["outcome"] == "admission_refusal")
    assert grouped["scene_ids"] == [first, third] and "refused this battle" in grouped["reason"]
    assert prep_rows[fourth]["observed"]["outcome"] == "native_stop"
    assert prep_rows[fourth]["observed"]["tick"] == 440
    assert no_prep_rows[first]["documented"]["day"] == 2
    assert no_prep_rows[first]["observed"]["phase"] == "raid" and no_prep_rows[first]["observed"]["tick"] == 0
    assert no_prep_rows[first]["comparison"] == {"status": "changed", "fields": ["day"]}
    assert no_prep_rows[second]["documented"] == {"result": "то же", "outcome": "defeat", "day": 5}
    assert no_prep_rows[second]["native_battles"] == 5
    assert no_prep_rows[second]["comparison"]["status"] == "same_on_known_fields"
    assert no_prep_rows[third]["comparison"]["fields"] == ["outcome"]
    assert no_prep_rows[fourth]["comparison"]["status"] == "not_comparable"
    assert f"| {first} | д1 и ночной рейд на C++, отказ в д2 | d3 raid: " in output
    assert "Defeat on C++ (not an engine error)" in output and "Native owner stopped" in output

    data, output = check("real engine diagnostic stays no-result, not admission or defeat",
                         reference_doc, prepared + "SCRIPT ERROR: deliberate test\n", without_preparation,
                         (None, 0), outcomes=("failure", "success"))
    engine = data["modes"]["prepared"]
    assert engine["failure_kind"] == "engine_error" and engine["ready_delta"] is None
    assert not engine["reason_groups"] and all(row["observed"] is None for row in engine["scenes"])
    assert "Godot reported an error: SCRIPT ERROR: deliberate test" in output
    assert "No comparison: this mode has no confirmed result" in output

    data, output = check("more than one reason and unknown documented fields are visible",
                         reference_doc, log(0, {first: ("d1: " + admission, 0),
                                               third: ("d1: refused at tick 0: version mismatch", 0)}),
                         without_preparation, (0, 0))
    admitted = [g for g in data["modes"]["prepared"]["reason_groups"] if g["outcome"] == "admission_refusal"]
    assert len(admitted) == 2 and {tuple(g["scene_ids"]) for g in admitted} == {(first,), (third,)}
    assert fourth in output.split("No comparable verdict: ")[-1]
    # The Act 1 tool checks the first tick of a successor, not its outcome. In
    # particular, a refused successor defense is not a refusal of a won assault.
    notes = {
        "ridge_pass": "iron_chapel C++",
        "iron_chapel": "watch_ford C++",
        "watch_ford": "reed_tower C++",
        "reed_tower": "pale_bridge not admitted (defense)",
        "oak_barrier": "silver_march C++",
    }
    assert set(notes) == {name for name, kind in ids if kind == "штурм"}
    five = zero.replace("Итог: 0 из 12", "Итог: 5 из 12")
    refusal = "d1: refused at tick 0: the owner's admission checks refused this battle (state, roster or rules)"
    prep_rows = {name: ("C++", 1) if name in notes else (refusal, 0) for name, _ in ids}
    raw_rows = {**prep_rows, "raven_keep": (refusal.replace("d1:", "d2:"), 2)}
    for name in ("salt_road", "linden_gate", "cinder_yard"):
        raw_rows[name] = ("d1: lost (C++ ran up to here)", 1)
    p_log, n_log = log(5, prep_rows, notes), log(5, raw_rows, notes)
    data, output = check("exact Next cells and first-tick-only admission in both modes",
                         five, p_log, n_log, (5, 5))
    for mode in ("prepared", "no_prep"):
        run = data["modes"][mode]
        rows = {row["scene_id"]: row for row in run["scenes"]}
        assert rows["reed_tower"]["next_scenes"] == [
            {"scene_id": "pale_bridge", "admission": "defense_not_admitted"}]
        assert rows["reed_tower"]["status"] == "complete"
        assert rows["pale_bridge"]["status"] == "not_complete"
        assert rows["oak_barrier"]["next_scenes"] == [
            {"scene_id": "silver_march", "admission": "cpp_first_tick"}]
        assert rows["raven_keep"]["next_scenes"] == []
        assert rows["raven_keep"]["native_battles"] == (0 if mode == "prepared" else 2)
        assert rows["raven_keep"]["observed"]["day"] == (1 if mode == "prepared" else 2)
        assert rows["salt_road"]["observed"]["outcome"] == (
            "admission_refusal" if mode == "prepared" else "defeat")
    assert "first tick only, not a victory" in output

    failed = "the next scene reed_tower is not admitted on C++: " + refusal.split("tick 0: ", 1)[1]
    blocked = log(4, {**prep_rows, "watch_ford": (failed, 2)},
                  {name: value for name, value in notes.items() if name != "watch_ford"})
    data, _ = check("required successor refusal is not a complete scene",
                    five, blocked, n_log, (4, 5), warning=True)
    watch = next(row for row in data["modes"]["prepared"]["scenes"] if row["scene_id"] == "watch_ford")
    assert watch["observed"]["outcome"] == "next_assault_refusal" and watch["next_scenes"] == []
    assert watch["native_battles"] == 2

    for bad, good in (("prepared", "no_prep"), ("no_prep", "prepared")):
        bad_outcome = "SCRIPT ERROR: scene engine failure\n"
        one, two = (p_log + bad_outcome, n_log) if bad == "prepared" else (p_log, n_log + bad_outcome)
        counts = (None, 5) if bad == "prepared" else (5, None)
        data, _ = check("engine error invalidates the " + bad + " mode even after its full table",
                        five, one, two, counts)
        run = data["modes"][bad]
        assert run["failure_kind"] == "engine_error" and run["ready_delta"] is None
        assert not run["reason_groups"] and all(row["next_scenes"] is None for row in run["scenes"])
        assert data["modes"][good]["ready_scenes"] == 5

    check("malformed successor is not trusted", five,
          p_log.replace("iron_chapel C++", "iron_chapel won"), n_log, (None, 5))
    check("duplicate successor is not trusted", five,
          p_log.replace("iron_chapel C++", "iron_chapel C++, iron_chapel C++"), n_log, (None, 5))
    check("a shifted legacy header is not accepted", five,
          p_log.replace(" | Result | Next |", " | Result |"), n_log, (None, 5))
print("26/26 act1_summary checks passed")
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
OUTCOMES = {
    "admission_refusal": "C++ admission refusal",
    "defeat": "Defeat on C++ (not an engine error)",
    "next_assault_refusal": "Required next assault did not start on C++",
    "verification_failure": "Native ownership or replay verification failed",
    "native_stop": "Native owner stopped",
    "no_outcome": "No battle outcome",
    "campaign_error": "Campaign flow failure",
    "partial": "Partial run",
    "unclassified": "Unclassified scene result",
}
MODES = (
    ("prepared", "With preparation", []),
    ("no_prep", "Without preparation", ["--", "--no-prep"]),
)
ROW = re.compile(r"\| ([a-z0-9_]+) \| (assault|defense) \| (\d+) \| (\d+) \| (.+) \| (.*) \|")
NEXT = re.compile(r"([a-z0-9_]+) (C\+\+|not admitted \(defense\))")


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
    references = {}
    for line in block.group(1).splitlines():
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if (len(cells) != 5 or not re.fullmatch(r"[a-z0-9_]+", cells[0])
                or cells[0] in scenes or cells[1] not in kinds):
            raise ValueError("Malformed or duplicate documented act-one scene row")
        scenes[cells[0]] = kinds[cells[1]]
        references[cells[0]] = {
            "prepared": documented_outcome(cells[3]),
            "no_prep": documented_outcome(cells[4], cells[3]),
        }
    if len(scenes) != total:
        raise ValueError("The documented table must contain 12 distinct scenes")
    return passed, scenes, references


def documented_outcome(result, prepared=""):
    # The reference is prose, not a previous native log. Compare only facts written here.
    meaning = prepared if result.strip().casefold() == "то же" else result
    refusal = re.search(r"отказ в д(\d+)", meaning, re.IGNORECASE)
    defeat = re.search(r"проигрыш(?: в д(\d+))?", meaning, re.IGNORECASE)
    victory = re.match(r"C\+\+: победа в д(\d+)\b", meaning)
    if meaning == "C++" or victory:
        # "Days" is scheduling, not when a completed scene actually won.
        outcome, day = "complete", int(victory[1]) if victory else None
    elif refusal and not defeat:
        outcome, day = "admission_refusal", int(refusal[1])
    elif defeat and not refusal:
        start = re.fullmatch(r"д(\d+) на C\+\+, проигрыш", meaning, re.IGNORECASE)
        raw_day = defeat[1] or (start[1] if start else None)
        outcome, day = "defeat", int(raw_day) if raw_day else None
    else:
        outcome, day = "unclassified", None
    return {"result": result, "outcome": outcome, "day": day}


def scene_outcome(result):
    if result == "C++":
        return {"outcome": "complete", "day": None, "phase": None, "tick": None,
                "reason": None}
    phase = day = tick = None
    prefix = re.fullmatch(r"d(\d+)( raid)?: (.+)", result)
    detail = result
    if prefix:
        day, phase, detail = int(prefix[1]), "raid" if prefix[2] else "battle", prefix[3]
    refusal = re.fullmatch(r"refused at tick 0: (.+)", detail)
    stopped = re.fullmatch(r"Native siege stopped at tick (\d+): (.+)", detail)
    partial = re.fullmatch(r"C\+\+ through d(\d+) \(--max-days\)", detail)
    next_refused = re.fullmatch(r"the next scene ([a-z0-9_]+) is not admitted on C\+\+: (.+)", detail)
    if refusal:
        outcome, tick, reason = "admission_refusal", 0, refusal[1]
    elif detail == "lost (C++ ran up to here)":
        outcome, reason = "defeat", detail
    elif stopped:
        outcome, tick, reason = "native_stop", int(stopped[1]), stopped[2]
    elif re.fullmatch(r"no outcome after \d+ ticks", detail):
        outcome, reason = "no_outcome", "No winner before the run stopped"
    elif partial:
        outcome, day, reason = "partial", int(partial[1]), "Run limited by --max-days"
    elif next_refused:
        outcome, reason = "next_assault_refusal", detail
    elif detail.startswith(("the battle left the C++ owner ", "validate: ",
                            "the C++ owner did not replay ", "the owner published winner ")):
        outcome, reason = "verification_failure", detail
    elif detail.startswith(("the campaign ", "the story did not record the victory",
                            "the next scene ", "unexpected campaign phase ")):
        outcome, reason = "campaign_error", detail
    else:
        outcome, reason = "unclassified", detail
    return {"outcome": outcome, "day": day, "phase": phase, "tick": tick, "reason": reason}


def process_error(lines):
    for line in lines:
        if ROW.fullmatch(line.strip()):
            continue
        if re.search(r"SCRIPT ERROR|Parse Error|ERROR:|Assertion failed", line):
            return "engine_error", "Godot reported an error: " + line.strip()
    if any("The native library is not loaded" in line for line in lines):
        return "native_unavailable", "The native library did not load"
    return None, None


def parse(lines, expected):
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
        if result != "C++" and next_text:
            raise ValueError(f"Next scenes on an incomplete scene row: {scene}")
        rows[scene] = scene_row(scene, kind, status, result, int(days), int(battles), next_text)
    if rows.keys() != expected.keys():
        raise ValueError("Scene rows do not match the documented 12")
    done, total = map(int, totals[0][1].groups())
    if total != len(expected) or done != sum(row["status"] == "complete" for row in rows.values()):
        raise ValueError("Total does not match the scene rows")
    return done, [rows[scene] for scene in expected]


def parse_next(text):
    if text is None:
        return None
    if not text:
        return []
    result = []
    seen = set()
    for entry in text.split(", "):
        match = NEXT.fullmatch(entry)
        if not match or match[1] in seen:
            raise ValueError("Malformed or duplicate next-scene entry")
        scene, raw = match.groups()
        seen.add(scene)
        # This is admission plus one tick, not a completed successor battle or a victory.
        admission = "cpp_first_tick" if raw == "C++" else "defense_not_admitted"
        result.append({"scene_id": scene, "admission": admission})
    return result


def scene_row(scene, kind, status, result=None, days=None, battles=None, next_text=None):
    return {
        "scene_id": scene, "kind": kind, "status": status, "result": result,
        "days": days, "native_battles": battles, "next": next_text, "next_scenes": parse_next(next_text),
    }


def compare(observed, documented):
    if not observed or "unclassified" in (observed["outcome"], documented["outcome"]):
        return {"status": "not_comparable", "fields": []}
    fields = [name for name in ("outcome", "day")
              if observed[name] is not None and documented[name] is not None
              and observed[name] != documented[name]]
    return {"status": "changed" if fields else "same_on_known_fields", "fields": fields}


def with_details(rows, references, mode):
    for row in rows:
        documented = references[row["scene_id"]][mode]
        observed = scene_outcome(row["result"]) if row["result"] is not None else None
        row.update(documented=documented, observed=observed, comparison=compare(observed, documented))
    return rows


def reason_groups(rows):
    groups = {}
    for row in rows:
        observed = row["observed"]
        if observed is None or observed["outcome"] == "complete":
            continue
        key = (observed["outcome"], observed["reason"])
        groups.setdefault(key, []).append(row["scene_id"])
    return [{"outcome": outcome, "reason": reason, "scene_ids": ids}
            for (outcome, reason), ids in sorted(
                groups.items(), key=lambda entry: (-len(entry[1]), entry[0])
            )]


def summarize(path, outcome, arguments, expected, setup_error, references, mode, baseline_count):
    run = {
        "arguments": arguments, "status": "no_result", "ready_scenes": None,
        "total_scenes": len(expected) or None, "reason": setup_error,
        "failure_kind": "setup_error" if setup_error else None,
        "ready_delta": None, "reason_groups": [],
        "scenes": with_details(
            [scene_row(scene, kind, "no_result") for scene, kind in expected.items()],
            references, mode,
        ),
    }
    if setup_error:
        return run
    if outcome not in ("success", "failure"):
        run.update(failure_kind="step_not_completed", reason=f"Godot step outcome: {outcome or 'unknown'}")
        return run
    lines = []
    try:
        lines = Path(path).read_text(encoding="utf-8").splitlines()
    except (OSError, UnicodeError) as error:
        if outcome == "success":
            run.update(failure_kind="invalid_report", reason=str(error))
            return run
    error_kind, error = process_error(lines)
    if error:
        run.update(failure_kind=error_kind, reason=error)
    elif outcome == "failure":
        run.update(failure_kind="process_exit", reason="Godot step outcome: failure")
    else:
        try:
            count, rows = parse(lines, expected)
        except ValueError as error:
            run.update(failure_kind="invalid_report", reason=str(error))
        else:
            rows = with_details(rows, references, mode)
            run.update(status="confirmed", ready_scenes=count, ready_delta=count - baseline_count,
                       reason_groups=reason_groups(rows), scenes=rows)
    return run


def cell(value):
    return "—" if value is None else html.escape(str(value), quote=False).replace("|", "&#124;")


def comparison_markdown(run):
    delta = run["ready_delta"]
    if delta is None:
        return ["No comparison: this mode has no confirmed result.", ""]
    lines = [f"Change vs. documented ready count: **{delta:+d}**.", ""]
    if run["reason_groups"]:
        lines.extend(("### Where scenes stopped", ""))
        for group in run["reason_groups"]:
            ids = ", ".join(group["scene_ids"])
            heading = OUTCOMES[group["outcome"]]
            lines.append(f"- {heading} ({len(group['scene_ids'])}): {cell(group['reason'])} — {ids}")
        lines.append("")
    changed = [row for row in run["scenes"] if row["comparison"]["status"] == "changed"]
    if changed:
        lines.extend((
            "### Changes from the documented scene results",
            "",
            "| Scene | Documented | Observed | Changed fields |",
            "|---|---|---|---|",
        ))
        for row in changed:
            fields = (row["scene_id"], row["documented"]["result"], row["result"],
                      ", ".join(row["comparison"]["fields"]))
            lines.append("| " + " | ".join(cell(value) for value in fields) + " |")
        lines.append("")
    else:
        lines.extend(("No changes on comparable scene fields (outcome and recorded day).", ""))
    unknown = [row["scene_id"] for row in run["scenes"] if row["comparison"]["status"] == "not_comparable"]
    if unknown:
        lines.extend(("No comparable verdict: " + ", ".join(unknown) + ".", ""))
    return lines


def markdown(report):
    lines = ["# Act 1 C++ ownership", ""]
    if report["source_commit"]:
        lines.extend((f"Tested source: {report['source_commit']}.", ""))
    documented = report["documented_baseline"]
    if documented["ready_scenes"] is not None:
        lines.extend((
            f"Documented baseline: **{documented['ready_scenes']}/{documented['total_scenes']}**.",
            "Defeats and refused or interrupted scenes do not count as complete.",
            "A C++ next-scene entry proves its first tick only, not a victory or completed scene.",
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
                fields = (row["scene_id"], row["kind"], row["days"], row["native_battles"],
                          verdict, row["next"])
                lines.append("| " + " | ".join(cell(value) for value in fields) + " |")
            lines.append("")
        lines.extend(comparison_markdown(run))
    return "\n".join(lines)


def main():
    doc, prep_log, no_prep_log, out_md, out_json, sha, prep_outcome, no_prep_outcome = sys.argv[1:]
    document_error = None
    try:
        count, expected, references = baseline(Path(doc))
    except (OSError, UnicodeError, ValueError) as error:
        document_error = str(error)
        count, expected, references = None, {}, {}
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
            key: summarize(path, outcome, argv, expected, setup_error, references, key, count)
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
