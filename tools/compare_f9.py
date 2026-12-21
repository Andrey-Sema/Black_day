#!/usr/bin/env python3
"""Compare two explicitly selected local F9 reports; never chooses a baseline."""
import argparse
import json
import math
from pathlib import Path

METRICS = (
    ("fps", "Средний FPS", True),
    ("one_percent_low_fps", "1% low FPS", True),
    ("frame_p95_ms", "p95 кадра, мс", False),
    ("frame_p99_ms", "p99 кадра, мс", False),
    ("sim_tick_ms", "Симуляция, мс/тик", False),
    ("handover_ms", "Публикация, мс/задачу", False),
    ("render_cpu_ms", "Рендер CPU, мс", False),
    ("render_gpu_ms", "Рендер GPU, мс", False),
    ("draw_calls", "Draw calls / кадр", False),
    ("held_frame_pct", "Кадры в ожидании симуляции, %", False),
)
RENDER_KEYS = {"renderer", "driver", "render_thread_setting", "render_thread_override"}


def number(value):
    return type(value) in (int, float) and math.isfinite(value)


def read(path):
    doc = json.loads(path.read_text(encoding="utf-8-sig"))
    tag = doc["performance"]["f9_comparison"]
    if not isinstance(tag, dict) or tag.get("schema") != 1:
        raise ValueError("F9 schema")
    return tag


def check(a, b, vary):
    """Gate comparable scene/config; this is screening, never a causal claim."""
    problems = []
    for label, trial in (("A", a), ("B", b)):
        m = trial.get("measurement", {})
        if not isinstance(m, dict):
            problems.append(f"{label}: нет выборки")
            continue
        if reason := m.get("reason"):
            problems.append(f"{label}: {reason}")
        for k, minimum in (("seconds", 10), ("frames", 300), ("ticks", 1)):
            if not number(m.get(k)) or m[k] < minimum:
                problems.append(f"{label}: мало данных ({k})")
        if not isinstance(trial.get("display"), dict) or trial["display"].get("kind") == "headless":
            problems.append(f"{label}: нет оконного замера")
        if trial.get("simulation") not in {"gdscript", "gdscript_with_native_modules", "cpp_core"}:
            problems.append(f"{label}: бэкенд симуляции не подтверждён")
    if problems:
        return problems
    for key in ("engine", "build_kind", "battle", "seed", "setup_hash", "orders_hash"):
        if key not in a or key not in b or a[key] != b[key]:
            problems.append(f"отличается {key}")
    d1, d2 = a["display"], b["display"]
    render_changed = False
    for key in sorted(d1.keys() | d2.keys()):
        if d1.get(key) == d2.get(key):
            continue
        if key in RENDER_KEYS and vary == "renderer":
            render_changed = True
        else:
            problems.append(f"отличается экран/настройка: {key}")
    for key in ("width", "height", "refresh_hz", "vsync_mode", "frame_ceiling", "renderer"):
        if d1.get(key) is None or d2.get(key) is None:
            problems.append(f"неизвестная настройка: {key}")
    sim_changed = a["simulation"] != b["simulation"]
    if sim_changed and vary != "simulation":
        problems.append("отличается фактическая симуляция (явный опыт: --vary simulation)")
    if (vary == "renderer" and not render_changed) or (vary == "simulation" and not sim_changed):
        problems.append("заявленный фактор не изменился")
    ma, mb = a["measurement"], b["measurement"]
    wa, wb = ma.get("window"), mb.get("window")
    if not isinstance(wa, dict) or not isinstance(wb, dict):
        return problems + ["нет привязки к окну боя"]
    for key in ("mode", "day", "speed", "camera"):
        if wa.get(key) is None or wa.get(key) != wb.get(key):
            problems.append(f"отличается окно: {key}")
    for key in ("tick_start", "tick_end"):
        x, y = wa.get(key), wb.get(key)
        if not number(x) or not number(y) or abs(x - y) > 20:
            problems.append(f"отличается окно: {key} (>20 тиков)")
    for key in ("ticks", "seconds"):
        if abs(ma[key] - mb[key]) / max(ma[key], mb[key]) > 0.05:
            problems.append(f"отличается объём окна: {key} (>5%)")
    ua, ub = wa.get("units_min_max"), wb.get("units_min_max")
    if (
        not isinstance(ua, list) or not isinstance(ub, list) or len(ua) != 2 or len(ub) != 2
        or any(not number(x) or not number(y) or abs(x - y) > max(3, max(x, y) * 0.05)
               for x, y in zip(ua, ub))
    ):
        problems.append("отличается нагрузка: число бойцов")
    return problems


def compare(a, b, vary):
    reasons = check(a, b, vary)
    if reasons:
        return reasons, []
    ma, mb = a["measurement"], b["measurement"]
    rows = []
    for key, label, higher in METRICS:
        x, y = ma.get(key), mb.get(key)
        if key in ("render_cpu_ms", "render_gpu_ms"):
            samples = key.removesuffix("_ms") + "_samples"
            ratios = [m.get(samples, 0) / m["frames"] if number(m.get(samples)) else 0
                      for m in (ma, mb)]
            if min(ratios) < 0.9 or vary == "renderer":
                rows.append((label, "нет сопоставимых покадровых замеров"))
                continue
        if not number(x) or not number(y):
            rows.append((label, "нет измерения в одном из отчётов"))
            continue
        delta = (y - x) * 100.0 / x if x != 0 else None
        if key == "held_frame_pct":
            detail = f"{y - x:+.2f} п.п."
        elif delta is None:
            detail = "без относительного процента: база 0"
        elif abs(delta) < 3.0:
            detail = f"{delta:+.1f}%; меньше порога первичной проверки 3%"
        else:
            detail = f"{delta:+.1f}%; {'лучше' if (delta > 0) == higher else 'хуже'} в этой паре"
        rows.append((label, f"{x:.3f} → {y:.3f} ({detail})"))
    return [], rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--vary", choices=("simulation", "renderer"))
    args = parser.parse_args()
    try:
        a, b = read(args.baseline), read(args.candidate)
    except (OSError, ValueError, TypeError, KeyError):
        print("Нет сравнимой базы: нужны два читаемых F9 отчёта нового формата.")
        return 2
    for label, path, trial in (("A (база)", args.baseline, a), ("B", args.candidate, b)):
        m = trial.get("measurement", {})
        if not isinstance(m, dict):
            m = {}
        print(f"{label}: {path.name} | {trial.get('version')} / {trial.get('revision')}"
              f" | {m.get('frames', '?')} кадров, {m.get('seconds', '?')} с"
              f" | {trial.get('simulation')}")
    if args.baseline.resolve() == args.candidate.resolve() or a == b:
        print("Нет сравнимой базы: выбран один и тот же замер.")
        return 2
    reasons, rows = compare(a, b, args.vary)
    if reasons:
        print("Нет сравнимой базы:")
        for reason in reasons:
            print(f"  - {reason}")
        return 2
    if "unstamped" in (a.get("revision"), b.get("revision")):
        print("Внимание: ревизия не указана в одном из отчётов.")
    print("Приближённое сравнение, не доказательство эффекта патча. Для вывода повтори A/B.")
    for label, row in rows:
        print(f"{label}: {row}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
