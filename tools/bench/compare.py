#!/usr/bin/env python3
"""Summarise benchmark runs of the Black Day stand (docs/performance/WINDOWS_BENCH.md).

    python tools/bench/compare.py <results> [--baseline A] [--noise <aa-results>] [--require-cpp B]

<results> is the folder run.ps1 fills: raw/<label>-<run>{.json,-segments.csv,-frames.csv,
-ticks.csv} and runs.csv. Writes <results>/summary.csv and <results>/comparison.md.

Per run the game already computed each window's numbers. Here: the median and the range of
the runs of each build, pooled percentiles over all frames of a build, the difference of the
medians and whether it is larger than the stand's own spread (the larger of the two builds'
run-to-run ranges, or the A/A spread from --noise). That is a rule of thumb, not a test of
significance: with three runs a build, only differences well past the spread mean anything.
Standard library only.
"""

from __future__ import annotations

import argparse
import csv
import json
import re
import statistics
import sys
from collections import defaultdict
from pathlib import Path

# (column, label, higher is better)
METRICS = [
    ("fps", "FPS", True),
    ("fps_1pct_low", "1% low, FPS", True),
    ("frame_p95_ms", "кадр p95, мс", False),
    ("frame_p99_ms", "кадр p99, мс", False),
    ("frame_max_ms", "худший кадр, мс", False),
    ("frames_over_33ms", "кадров > 33 мс", False),
    ("frames_over_100ms", "кадров > 100 мс", False),
    ("tps", "тиков/с", True),
    ("tick_mean_ms", "тик, среднее, мс", False),
    ("tick_p95_ms", "тик p95, мс", False),
    ("tick_p99_ms", "тик p99, мс", False),
    ("tick_max_ms", "тик, худший, мс", False),
    ("switch_ms", "переключение, мс", False),
]
CHANGE_METRICS = {
    "switch_ms",
    "frame_max_ms",
    "frames_over_33ms",
    "frames_over_100ms",
    "frame_p99_ms",
    "fps",
}
COUNTS = {"frames_over_33ms", "frames_over_100ms"}
# Columns that must be the same in every run, or the comparison is not like for like.
SAME = ["scenario", "scenario_sha256", "save_sha256", "window", "renderer", "gpu", "cpu", "os"]
MATCHED = SAME + ["engine", "gpu_vendor", "gpu_api", "refresh_hz", "vsync", "max_fps", "camera_home"]
SHA256 = re.compile(r"[0-9a-f]{64}")


def read_csv(path: Path) -> list[dict[str, str]]:
    with path.open(newline="", encoding="utf-8-sig") as stream:
        return list(csv.DictReader(stream))


def number(value: str | None) -> float | None:
    if value is None or value == "":
        return None
    try:
        return float(value)
    except ValueError:
        return None


def percentile(values: list[float], ratio: float) -> float:
    ordered = sorted(values)
    index = max(0, min(len(ordered) - 1, -(-len(ordered) * ratio // 1) - 1))
    return ordered[int(index)]


def low_fps(values: list[float], share: float) -> float:
    ordered = sorted(values)
    count = max(1, -(-len(ordered) * share // 1))
    tail = ordered[len(ordered) - int(count) :]
    return 1000.0 * len(tail) / sum(tail)


def load(folder: Path) -> dict:
    raw = folder / "raw" if (folder / "raw").is_dir() else folder
    runs = []
    for path in sorted(raw.glob("*.json")):
        data = json.loads(path.read_text(encoding="utf-8"))
        meta = data.get("meta", {})
        stem = path.with_suffix("")
        runs.append(
            {
                "label": str(meta.get("label", "")),
                "run": int(meta.get("run", 0)),
                "status": data.get("status"),
                "reason": data.get("reason", ""),
                "meta": meta,
                "segments": (
                    read_csv(Path(f"{stem}-segments.csv"))
                    if Path(f"{stem}-segments.csv").exists()
                    else []
                ),
                "frames": (
                    read_csv(Path(f"{stem}-frames.csv"))
                    if Path(f"{stem}-frames.csv").exists()
                    else []
                ),
                "ticks": (
                    read_csv(Path(f"{stem}-ticks.csv"))
                    if Path(f"{stem}-ticks.csv").exists()
                    else []
                ),
            }
        )
    manifest = folder / "runs.csv"
    executables = {}
    manifest_rows = read_csv(manifest) if manifest.exists() else []
    for row in manifest_rows:
        executables[(row.get("label", ""), int(row.get("run") or 0))] = row
    return {"runs": runs, "executables": executables, "manifest_count": len(manifest_rows)}


def summarise(data: dict) -> dict:
    """label -> segment -> {metric: [run values]}, plus pooled frame and tick times."""
    values: dict = defaultdict(lambda: defaultdict(lambda: defaultdict(list)))
    pooled_frames: dict = defaultdict(lambda: defaultdict(list))
    pooled_ticks: dict = defaultdict(lambda: defaultdict(list))
    for run in data["runs"]:
        if run["status"] != "ok":
            continue
        label = run["label"]
        for row in run["segments"]:
            if row["kind"] == "other":
                continue
            for column, _, _ in METRICS:
                value = number(row.get(column))
                if value is not None:
                    values[label][row["segment"]][column].append(value)
        for row in run["frames"]:
            if row["kind"] != "other":
                pooled_frames[label][row["segment"]].append(float(row["frame_ms"]))
        for row in run["ticks"]:
            if row["kind"] != "other":
                pooled_ticks[label][row["segment"]].append(float(row["tick_ms"]))
    return {"values": values, "frames": pooled_frames, "ticks": pooled_ticks}


def spread(values: list[float]) -> float | None:
    """Range of the runs relative to their median (0.05 = 5%)."""
    if len(values) < 2:
        return None
    middle = statistics.median(values)
    if middle == 0:
        return None
    return (max(values) - min(values)) / abs(middle)


def opt_in_pair(data: dict) -> bool:
    return any(
        row.get(key) == "1"
        for row in data["executables"].values()
        for key in ("native_assault_opt_in", "native_defense_opt_in")
    )


def checks(data: dict) -> list[str]:
    notes = []
    ok = [run for run in data["runs"] if run["status"] == "ok"]
    for run in data["runs"]:
        if run["status"] != "ok":
            notes.append(f"Прогон {run['label']}-{run['run']} не завершён: {run['reason']}")
    for column in SAME:
        seen = {str(run["meta"].get(column, "")) for run in ok}
        if len(seen) > 1:
            notes.append(f"Разные `{column}` в прогонах: {', '.join(sorted(seen))}")
    if any(run["meta"].get("debug_build") for run in ok):
        notes.append("Есть отладочная сборка: для замеров нужны Release-сборки.")
    # The simulation is deterministic: at one tick every run must have one checksum. The window
    # opens on the first frame at or past its tick, so the tick itself may differ by a job.
    sums = defaultdict(set)
    ticks = defaultdict(set)
    native_pair = opt_in_pair(data)
    if native_pair:
        notes.append(
            "Checksum витрины C++ и полного SimWorld не сравниваются между режимами;"
            " паритет боя проверяется отдельно на том же сейве."
        )
    for run in ok:
        for row in run["segments"]:
            if row["kind"] == "battle" and row.get("checksum"):
                route = run["label"] if native_pair else ""
                sums[(row.get("start_tick"), route)].add(row["checksum"])
                ticks[run["label"]].add(row.get("start_tick"))
    for (tick, _), seen in sorted(sums.items()):
        if len(seen) > 1:
            notes.append(
                f"На тике {tick} у прогонов разные контрольные суммы мира: симуляции"
                " разошлись до окна боя, сравнение не один к одному."
            )
    spread_ticks = sorted({int(tick) for seen in ticks.values() for tick in seen if tick})
    if len(spread_ticks) > 1:
        notes.append(
            f"Окно боя открылось на тиках {spread_ticks[0]}–{spread_ticks[-1]}"
            " (граница — первый кадр на тике или позже)."
        )
    return notes


def require_cpp(data: dict, label: str) -> list[str]:
    """Fail closed unless each requested run proves every battle tick was native."""
    runs = [run for run in data["runs"] if run["label"] == label]
    expected = {key for key in data["executables"] if key[0] == label}
    errors = []
    if not runs:
        return [f"no runs for label {label}"]
    actual = {(label, run["run"]) for run in runs}
    if len(actual) != len(runs):
        errors.append(f"{label}: duplicate run numbers")
    if expected and actual != expected:
        errors.append(f"{label}: benchmark results do not match runs.csv")
    for run in runs:
        name = f"{label}-{run['run']}"
        if run["status"] != "ok":
            errors.append(f"{name}: run did not finish: {run['reason']}")
            continue
        battle = [row for row in run["segments"] if row.get("kind") == "battle"]
        if not battle:
            errors.append(f"{name}: no measured battle window")
        for row in battle:
            window = f"{name}/{row.get('segment', 'battle')}"
            path = row.get("sim_path") or "missing"
            if path != "cpp":
                errors.append(f"{window}: expected cpp, got {path}")
                continue
            try:
                start, end, applied = (
                    int(row.get(key) or "") for key in ("start_tick", "end_tick", "sim_cpp_ticks")
                )
            except ValueError:
                errors.append(f"{window}: missing or invalid applied C++ tick counter/window")
                continue
            if start < 0 or end <= start or applied != end - start:
                errors.append(f"{window}: {applied} applied C++ ticks for window {start}..{end}")
    return errors


def require_journal(data: dict, orders: int, seed: int) -> list[str]:
    """A matching scenario file does not prove the executable applied its orders."""
    runs = data["runs"]
    manifest = data["executables"]
    keys = {(run["label"], run["run"]) for run in runs}
    if not runs or len(keys) != len(runs) or (manifest and keys != manifest.keys()):
        return ["journal verification requires all recorded benchmark runs"]
    errors = []
    digests = set()
    for run in runs:
        name = f"{run['label']}-{run['run']}"
        meta = run["meta"]
        if run["status"] != "ok":
            errors.append(f"{name}: journal run did not complete successfully")
        digest = meta.get("journal_sha256")
        if not isinstance(digest, str) or not SHA256.fullmatch(digest):
            errors.append(f"{name}: no valid applied journal hash")
        else:
            digests.add(digest)
        for field, expected in (("journal_orders", orders), ("battle_seed", seed)):
            actual = meta.get(field)
            if isinstance(actual, bool) or actual != expected:
                errors.append(f"{name}: expected {field}={expected}, got {actual!r}")
    if len(digests) > 1:
        errors.append("journal hash differs between runs")
    return errors


def require_matched(data: dict, native_mode: str = "assault") -> list[str]:
    """Check the closed A/B pair without comparing a projection hash to a world hash."""
    runs = data["runs"]
    manifest = data["executables"]
    by_label = {
        label: {run["run"] for run in runs if run["label"] == label} for label in ("A", "B")
    }
    keys = {(run["label"], run["run"]) for run in runs}
    if (
        not runs or not by_label["A"] or by_label["A"] != by_label["B"]
        or keys != manifest.keys() or len(runs) != len(keys)
        or data["manifest_count"] != len(manifest)
        or set(by_label) != {key[0] for key in keys}
        or min(by_label["A"]) < 1
    ):
        return ["expected complete paired A/B run numbers in runs.csv and raw results"]
    errors = []
    for field in MATCHED:
        vals = [run["meta"].get(field) for run in runs]
        if (
            any(field not in run["meta"] for run in runs)
            or len({json.dumps(value, sort_keys=True) for value in vals}) != 1
            or (field in SAME and not vals[0])
        ):
            errors.append(f"missing or mismatched {field}")
    windows = []
    hashes = defaultdict(set)
    binaries = defaultdict(set)
    for run in runs:
        label = run["label"]
        name = f"{label}-{run['run']}"
        entry = manifest[(label, run["run"])]
        if run["status"] != "ok" or entry.get("status") != "ok" or entry.get("exit_code") != "0":
            errors.append(f"{name}: run failed or was not recorded as successful")
        active = f"native_{native_mode}_opt_in"
        other = "native_defense_opt_in" if native_mode == "assault" else "native_assault_opt_in"
        if entry.get(active) != ("1" if label == "B" else "0") or entry.get(other, "0") != "0":
            errors.append(f"{name}: native {native_mode} owner must be requested in B only")
        if run["meta"].get("debug_build") is not False:
            errors.append(f"{name}: expected Release build")
        exe = entry.get("exe_sha256") or ""
        dll = entry.get("native_library_sha256") or ""
        binaries[label].add((exe, dll))
        if not SHA256.fullmatch(exe) or (dll and not SHA256.fullmatch(dll)):
            errors.append(f"{name}: invalid executable or native library hash")
        if label == "B" and str(run["meta"].get("os", "")).startswith("Windows") and not dll:
            errors.append(f"{name}: missing Windows Release native library")
        for field in ("scenario_sha256", "save_sha256"):
            value = entry.get(field) or ""
            if not SHA256.fullmatch(value) or value != run["meta"].get(field):
                errors.append(f"{name}: {field} does not match the launcher input")
        battle = [row for row in run["segments"] if row.get("kind") == "battle"]
        if not battle:
            errors.append(f"{name}: no battle windows")
        current = []
        for row in battle:
            try:
                start, end = int(row["start_tick"]), int(row["end_tick"])
            except (KeyError, TypeError, ValueError):
                errors.append(f"{name}: invalid battle window")
                continue
            if (
                start < 0 or end <= start or row.get("worlds") != "0"
                or row.get("ended_early") != "0"
            ):
                errors.append(f"{name}: incomplete battle window or world change")
            # BenchReport encodes booleans as 0/1. "worlds" counts replacements
            # during this segment: the initial world was counted in an earlier one.
            if label == "A" and (
                row.get("sim_path") not in {"gdscript", "mixed"} or row.get("sim_cpp_ticks") != "0"
            ):
                errors.append(f"{name}: baseline must not use the full C++ owner")
            checksum = row.get("checksum")
            if not checksum:
                errors.append(f"{name}: missing battle window checksum")
            key = (row.get("segment"), start, end, row.get("speed"))
            hashes[label, key].add(checksum)
            current.append(key)
        windows.append(current)
    if any(len(values) != 1 for values in binaries.values()):
        errors.append("EXE or native library changed between repetitions of a label")
    if any(window != windows[0] for window in windows[1:]):
        errors.append("battle windows do not cover identical ticks and speeds")
    if any(len(values) != 1 for values in hashes.values()):
        errors.append("battle checksum differs between repetitions of the same path")
    return errors


def build_line(data: dict, label: str) -> str:
    ok = [run for run in data["runs"] if run["label"] == label and run["status"] == "ok"]
    if not ok:
        return f"- **{label}**: нет завершённых прогонов"
    meta = ok[0]["meta"]
    commits = sorted({str(run["meta"].get("commit", "")) for run in ok})
    paths = defaultdict(set)
    for run in ok:
        for row in run["segments"]:
            if row["kind"] == "battle":
                paths["sim_path"].add(row.get("sim_path", ""))
                paths["separation"].add(row.get("sim_separation", ""))
                paths["soldiers"].add(row.get("sim_soldiers", ""))
    hashes = sorted(
        {data["executables"].get((label, run["run"]), {}).get("exe_sha256", "")[:12] for run in ok}
        - {""}
    )
    return (
        f"- **{label}**: коммит {', '.join(commits)}, версия {meta.get('version')},"
        f" Release={'нет' if meta.get('debug_build') else 'да'}, прогонов {len(ok)};"
        f" путь симуляции в бою: **{', '.join(sorted(paths['sim_path']))}**"
        f" (расталкивание {', '.join(sorted(paths['separation']))},"
        f" бойцы {', '.join(sorted(paths['soldiers']))});"
        f" нативные ядра загружены: {meta.get('native_kernels_loaded')}"
        + (f"; exe {', '.join(hashes)}" if hashes else "")
    )


def fmt(value: float | None, digits: int = 2) -> str:
    if value is None:
        return "—"
    return f"{value:.{digits}f}".replace(".", ",")


def percent(value: float | None) -> str:
    if value is None:
        return "—"
    return f"{value * 100:+.1f}%".replace(".", ",")


def noise_of(summary: dict, label: str, segment: str, column: str) -> float | None:
    values = summary["values"].get(label, {}).get(segment, {}).get(column, [])
    return spread(values)


def aa_noise(path: Path | None) -> dict:
    """segment -> column -> relative difference of the medians of an A/A run."""
    if path is None:
        return {}
    summary = summarise(load(path))
    labels = sorted(summary["values"])
    if len(labels) != 2:
        return {}
    first, second = (summary["values"][label] for label in labels)
    noise: dict = defaultdict(dict)
    for segment in first:
        for column, values in first[segment].items():
            other = second.get(segment, {}).get(column, [])
            if values and other and statistics.median(values) != 0:
                a, b = statistics.median(values), statistics.median(other)
                noise[segment][column] = abs(b - a) / abs(a)
    return noise


def report(folder: Path, baseline: str | None, noise_dir: Path | None) -> str:
    data = load(folder)
    if not data["runs"]:
        raise SystemExit(f"no runs in {folder}")
    summary = summarise(data)
    labels = sorted({run["label"] for run in data["runs"]})
    if baseline and baseline in labels:
        labels.remove(baseline)
        labels.insert(0, baseline)
    exes = {
        label: {
            row.get("exe_sha256", "")
            for (row_label, _), row in data["executables"].items()
            if row_label == label
        }
        for label in labels
    }
    same_build = (
        not opt_in_pair(data) and len(labels) == 2
        and exes[labels[0]] and exes[labels[0]] == exes[labels[1]]
    )
    external = aa_noise(noise_dir)
    lines = ["# Стенд производительности: сводка", ""]
    if same_build:
        lines += [
            (
                "**A/A: обе метки — одна и та же сборка.** Разница ниже — разброс самого"
                " стенда, а не изменение кода."
            ),
            "",
        ]
    first = next((run for run in data["runs"] if run["status"] == "ok"), data["runs"][0])
    meta = first["meta"]
    lines += [
        (
            f"Сценарий `{meta.get('scenario')}`, окно {meta.get('window')},"
            f" {meta.get('renderer')}, {meta.get('gpu')}, {meta.get('cpu')}, {meta.get('os')}."
        ),
        "",
    ]
    lines += [build_line(data, label) for label in labels]
    notes = checks(data)
    lines += ["", "## Проверки", ""]
    lines += [f"- ⚠ {note}" for note in notes] or ["- Условия прогонов совпадают."]
    segments = []
    for label in labels:
        for segment in summary["values"].get(label, {}):
            if segment not in segments:
                segments.append(segment)
    segments.sort(key=lambda name: (name != "battle", name))
    for segment in segments:
        battle = segment == "battle"
        title = "Активный бой" if battle else f"Переход `{segment}`"
        lines += ["", f"## {title}", ""]
        header = "| Показатель |" + "".join(f" {label}: медиана (мин–макс) |" for label in labels)
        divider = "|---|" + "---:|" * len(labels)
        if len(labels) == 2:
            header += f" {labels[1]} к {labels[0]} | Шум стенда | Вывод |"
            divider += "---:|---:|---|"
        lines += [header, divider]
        for column, name, higher in METRICS:
            if not battle and column not in CHANGE_METRICS:
                continue
            row = f"| {name} |"
            medians = []
            for label in labels:
                values = summary["values"].get(label, {}).get(segment, {}).get(column, [])
                if not values:
                    row += " — |"
                    medians.append(None)
                    continue
                middle = statistics.median(values)
                medians.append(middle)
                digits = 0 if column in COUNTS else 2
                row += (
                    f" {fmt(middle, digits)} ({fmt(min(values), digits)}"
                    f"–{fmt(max(values), digits)}) |"
                )
            if all(value is None for value in medians):
                continue
            if len(labels) == 2:
                a, b = medians
                delta = (b - a) / abs(a) if a not in (None, 0) and b is not None else None
                spreads = [noise_of(summary, label, segment, column) for label in labels]
                noise = external.get(segment, {}).get(column)
                if noise is None:
                    known = [value for value in spreads if value is not None]
                    noise = max(known) if known else None
                verdict = "—"
                if delta is not None and noise is not None:
                    if same_build or abs(delta) <= noise:
                        verdict = "в пределах шума"
                    else:
                        better = (delta > 0) == higher
                        verdict = "лучше" if better else "хуже"
                row += f" {percent(delta)} | ±{fmt(noise * 100 if noise is not None else None, 1)}% | {verdict} |"
            lines.append(row)
        pooled = []
        for label in labels:
            frames = summary["frames"].get(label, {}).get(segment, [])
            ticks = summary["ticks"].get(label, {}).get(segment, [])
            if frames:
                part = (
                    f"{label}: {len(frames)} кадров, p95 {fmt(percentile(frames, 0.95))} мс,"
                    f" p99 {fmt(percentile(frames, 0.99))} мс, 1% low {fmt(low_fps(frames, 0.01))}"
                )
                if ticks:
                    part += (
                        f"; {len(ticks)} тиков, p95 {fmt(percentile(ticks, 0.95))} мс,"
                        f" p99 {fmt(percentile(ticks, 0.99))} мс"
                    )
                pooled.append(part)
        if pooled:
            lines += ["", "Все кадры прогонов вместе: " + "; ".join(pooled) + "."]
    lines += [
        "",
        (
            "Медиана и диапазон — по прогонам (каждый прогон — новый процесс и чистая папка"
            " профиля). «Шум стенда» — наибольший относительный разброс прогонов одной сборки"
            " (или разница A/A из `--noise`). «Лучше/хуже» — только если разница медиан больше"
            " шума; это правило, а не статистический тест."
        ),
        "",
    ]
    return "\n".join(lines)


def summary_rows(folder: Path) -> list[dict]:
    data = load(folder)
    summary = summarise(data)
    rows = []
    for label, segments in summary["values"].items():
        for segment, columns in segments.items():
            for column, values in columns.items():
                rows.append(
                    {
                        "label": label,
                        "segment": segment,
                        "metric": column,
                        "runs": len(values),
                        "median": statistics.median(values),
                        "min": min(values),
                        "max": max(values),
                        "spread": spread(values) if spread(values) is not None else "",
                    }
                )
    return rows


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("results", type=Path)
    parser.add_argument("--baseline", default="A", help="label compared against (default A)")
    parser.add_argument("--noise", type=Path, help="results folder of an A/A run")
    parser.add_argument(
        "--require-cpp", metavar="LABEL",
        help="reject the comparison unless all battle ticks of this label ran on C++",
    )
    parser.add_argument(
        "--require-matched", action="store_true",
        help="require complete Release A/B inputs, settings, window bounds, and B-only opt-in",
    )
    parser.add_argument(
        "--native-mode", choices=("assault", "defense"), default="assault",
        help="mode whose B-only opt-in must be proved by --require-matched",
    )
    parser.add_argument("--expect-journal-orders", type=int)
    parser.add_argument("--expect-battle-seed", type=int)
    args = parser.parse_args(argv)
    if (args.expect_journal_orders is None) != (args.expect_battle_seed is None):
        parser.error("specify both --expect-journal-orders and --expect-battle-seed")
    if args.expect_journal_orders is not None:
        if args.expect_journal_orders <= 0 or args.expect_battle_seed <= 0:
            parser.error("journal orders and seed must both be positive")
    if args.native_mode == "defense" and not args.require_matched:
        parser.error("--native-mode defense requires --require-matched")
    if args.require_matched and args.require_cpp != "B":
        parser.error("--require-matched must be used with --require-cpp B")
    if args.require_cpp or args.expect_journal_orders is not None:
        data = load(args.results)
        errors = require_cpp(data, args.require_cpp) if args.require_cpp else []
        if args.require_matched:
            errors.extend(require_matched(data, args.native_mode))
        if args.expect_journal_orders is not None:
            errors.extend(require_journal(data, args.expect_journal_orders, args.expect_battle_seed))
        if errors:
            error_kind = "Invalid C++ comparison" if args.require_cpp else "Invalid journal comparison"
            print(error_kind + ":\n- " + "\n- ".join(errors), file=sys.stderr)
            return 2
    text = report(args.results, args.baseline, args.noise)
    (args.results / "comparison.md").write_text(text, encoding="utf-8")
    rows = summary_rows(args.results)
    with (args.results / "summary.csv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(
            stream, ["label", "segment", "metric", "runs", "median", "min", "max", "spread"]
        )
        writer.writeheader()
        writer.writerows(rows)
    print(text)
    return 0


if __name__ == "__main__":
    # The report has Unicode text. Windows redirected stdout may default to CP1252.
    for stream in (sys.stdout, sys.stderr):
        stream.reconfigure(encoding="utf-8")
    sys.exit(main(sys.argv[1:]))
