#!/usr/bin/env bash
# Summarize complete act1_cpp.gd logs and compare the documented baseline.
# Usage: act1_summary.sh DOC PREP_LOG NO_PREP_LOG OUTPUT_MD
set -euo pipefail
if [[ ${1:-} == --self-test && $# == 1 ]]; then
  python3 - "$0" <<'PYTEST'
import re
import subprocess
import sys
import tempfile
from pathlib import Path

script = str(Path(sys.argv[1]).resolve())
doc = Path("docs/ACT1_CPP.md").read_text(encoding="utf-8")
ids = re.findall(r"^\| ([a-z0-9_]+) \| (?:оборона|штурм) \|", doc, re.MULTILINE)
assert len(ids) == len(set(ids)) == 12, "expected 12 documented scene IDs"


def log(ready):
    rows = ["| Scene | Kind | Days | Battles on C++ | Result | Next |", "|---|---|---:|---:|---|---|"]
    rows.extend(f"| {scene} | defense | 3 | 1 | " + ("C++" if i < ready else "d1: lost (C++ ran up to here)") + " |  |" for i, scene in enumerate(ids))
    return "\n".join(rows) + f"\nAct 1 on C++: {ready}/12 scenes\n"


with tempfile.TemporaryDirectory() as directory:
    base = Path(directory)
    document, prep, no_prep, output = [base / name for name in ("doc", "prep", "no-prep", "summary")]
    current = re.search(r"Итог:\s*\d+\s+из\s+12", doc)
    assert current, "missing documented baseline"
    zero = doc[:current.start()] + "Итог: 0 из 12" + doc[current.end():]
    two = doc[:current.start()] + "Итог: 2 из 12" + doc[current.end():]

    def check(label, source, first, second, success, warning=False):
        document.write_text(source, encoding="utf-8")
        prep.write_text(first, encoding="utf-8")
        no_prep.write_text(second, encoding="utf-8")
        result = subprocess.run([script, str(document), str(prep), str(no_prep), str(output)], capture_output=True, text=True)
        assert (result.returncode == 0) == success, (label, result.stdout, result.stderr)
        if success:
            assert ("::warning::" in result.stdout) == warning, label
            assert output.read_text(encoding="utf-8").count("| Scene | Kind | Days | Battles on C++ | Result | Next |") == 2, label
        print("PASS", label)

    check("baseline", zero, log(0), log(0), True)
    check("regression only warns", two, log(1), log(2), True, True)
    check("all scenes", zero, log(12), log(12), True)
    check("missing native library", zero, "The native library is not loaded: nothing runs on C++ here.\n" + log(0), log(0), False)
    check("engine error", zero, log(0) + "ERROR: failed\n", log(0), False)
    check("missing scene", zero, log(0).replace("| " + ids[0] + " |", "| unknown |"), log(0), False)
    check("duplicate scene", zero, log(0).replace("| " + ids[1] + " |", "| " + ids[0] + " |"), log(0), False)
    check("wrong total", zero, log(0).replace("0/12 scenes", "1/12 scenes"), log(0), False)
    check("truncated log", zero, "| Scene | Kind | Days | Battles on C++ | Result | Next |\n", log(0), False)
    check("missing baseline", zero.replace("Итог: 0 из 12", "Итог неизвестен"), log(0), log(0), False)
    check("invalid baseline", zero.replace("Итог: 0 из 12", "Итог: 0 из 13"), log(0), log(0), False)
print("11/11 act1_summary checks passed")
PYTEST
  exit 0
fi
if [[ $# != 4 ]]; then
  echo 'Usage: act1_summary.sh DOC PREP_LOG NO_PREP_LOG OUTPUT_MD' >&2
  exit 2
fi
python3 - "$@" <<'PY'
import re
import sys
from pathlib import Path


def fail(message):
    raise ValueError(message)


def baseline(path):
    text = Path(path).read_text(encoding="utf-8")
    totals = re.findall(r"Итог:\s*(\d+)\s+из\s+(\d+)", text)
    if len(totals) != 1:
        fail("Expected one documented 'Итог: N из M' baseline")
    passed, total = map(int, totals[0])
    if total != 12 or passed > total:
        fail("The documented act-one baseline must be N/12")
    # These IDs define the scope. Incidental PR tables are not scene rows.
    block = re.search(r"\| Сцена \| Вид \| Дней \|[^\n]*\n\|[-|: ]+\|\n((?:\|[^\n]*\|\n)+)", text)
    if not block:
        fail("The documented act-one scene table is missing")
    ids = []
    for line in block.group(1).splitlines():
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if len(cells) != 5 or not re.fullmatch(r"[a-z0-9_]+", cells[0]):
            fail("Malformed documented act-one scene row")
        ids.append(cells[0])
    if len(ids) != total or len(set(ids)) != total:
        fail("The documented table must contain 12 distinct scenes")
    return passed, set(ids)


def parse(path, expected):
    lines = Path(path).read_text(encoding="utf-8").splitlines()
    if any("The native library is not loaded" in line for line in lines):
        fail(f"{path}: the native library did not load")
    if any(re.search(r"SCRIPT ERROR|Parse Error|ERROR:|Assertion failed", line) for line in lines):
        fail(f"{path}: Godot reported an error")
    headers = [line for line in lines if line.strip() == "| Scene | Kind | Days | Battles on C++ | Result | Next |"]
    totals = [re.fullmatch(r"Act 1 on C\+\+: (\d+)/(\d+) scenes", line.strip()) for line in lines]
    totals = [match for match in totals if match]
    if len(headers) != 1 or len(totals) != 1:
        fail(f"{path}: missing or duplicate table/total")
    rows = []
    for line in lines:
        match = re.fullmatch(r"\| ([a-z0-9_]+) \| (assault|defense) \| (\d+) \| (\d+) \| (.+) \| (.*) \|", line.strip())
        if match:
            rows.append(match.groups())
    ids = [row[0] for row in rows]
    if len(ids) != len(expected) or len(set(ids)) != len(ids) or set(ids) != expected:
        fail(f"{path}: scene rows do not match the documented 12")
    done, total = map(int, totals[0].groups())
    if total != len(expected) or done != sum(row[4] == "C++" for row in rows):
        fail(f"{path}: total does not match the scene rows")
    return done, rows


def table(rows):
    result = ["| Scene | Kind | Days | Battles on C++ | Result | Next |", "|---|---|---:|---:|---|---|"]
    result.extend("| " + " | ".join(row) + " |" for row in rows)
    return "\n".join(result)


try:
    documented, expected = baseline(sys.argv[1])
    prepared, prep_rows = parse(sys.argv[2], expected)
    no_prep, no_prep_rows = parse(sys.argv[3], expected)
    output = (
        "# Act 1 C++ ownership\n\n"
        f"Documented baseline: **{documented}/{len(expected)}**. "
        "Losses and admissions that stop before the entire scene completes are not counted.\n\n"
        f"## With preparation: {prepared}/{len(expected)}\n\n{table(prep_rows)}\n\n"
        f"## Without preparation: {no_prep}/{len(expected)}\n\n{table(no_prep_rows)}\n"
    )
    Path(sys.argv[4]).write_text(output, encoding="utf-8")
    print(output, end="")
    for label, count in (("with preparation", prepared), ("without preparation", no_prep)):
        if count < documented:
            print(f"::warning::Act 1 C++ {label}: {count}/{len(expected)} is below the documented {documented}/{len(expected)}")
except (OSError, UnicodeError, ValueError) as error:
    print(f"act1_summary: {error}", file=sys.stderr)
    sys.exit(1)
PY
