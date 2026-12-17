#!/usr/bin/env python3
"""Package the verified internal beta without changing the tested runtime bytes."""

import argparse
import json
import zipfile
from pathlib import Path

import release_check as rc

MISSIONS = {"raven": "Raven Keep", "ridge": "Ridge Pass"}


def pack(candidate, manifest_path, reports, commit, out, accepted):
    commit = rc.full_sha(commit)
    manifest = json.loads(manifest_path.read_bytes())
    input_facts, problems = rc.read_zip(candidate, manifest)
    if problems:
        raise rc.CheckError("; ".join(problems))
    with zipfile.ZipFile(candidate) as source:
        members = {name: source.read(name) for name in rc.FILES}
    identity, problems = rc.identity(members[rc.EXE], members[rc.DLL], commit)
    if problems:
        raise rc.CheckError("; ".join(problems))
    with_evidence, rows = [], []
    for key, name in MISSIONS.items():
        path = reports / key / "report.json"
        r = json.loads(path.read_bytes()) if path.is_file() else {}
        if key in accepted:
            if r.get("commit") != commit or r.get("mission") != key or r.get("ok") is not True:
                raise rc.CheckError(f"{name} does not match the accepted mission evidence")
            titles = r.get("title", [])
            outcome = r.get("terminal", {})
            if (r.get("zip", {}).get("sha256") != input_facts["sha256"] or
                    r.get("route") != "cpp" or not r.get("native_ticks_at_terminal") or
                    len(titles) != 2 or
                    not all(t.get("menu_rendered") is True and t.get("exit") == 0 for t in titles) or
                    outcome.get("winner") not in (0, 1) or not outcome.get("ticks")):
                raise rc.CheckError(f"{name} has an invalid acceptance witness")
            with_evidence.append(name)
            mode = "C++" if r["route"] == "cpp" else "explicit GDScript fallback"
            rows.append(f'{name}: PASS; {mode}; native terminal ticks {r.get("native_ticks_at_terminal")}; '
                        f'terminal tick {outcome["ticks"]}; winner team {outcome["winner"]}.')
            if r.get("fallback_reason"):
                rows.append(f'{name} fallback reason: {r["fallback_reason"]}')
        else:
            reason = r.get("failure") or r.get("fallback_reason") or "not accepted in this release scope"
            rows.append(f"{name}: NOT VERIFIED; {reason}")
    if not with_evidence:
        raise rc.CheckError("neither priority battle has a verified result; not packaging for delivery")
    scope = "two-scenario internal beta" if len(with_evidence) == 2 else "limited internal beta"
    version = manifest["version"]
    build_info = "\n".join([
        f"Black Day {version} / {scope} / Windows x64 Release",
        f"Source commit: {commit}",
        f"Verified runtime ZIP SHA-256: {input_facts['sha256']}",
        f"BlackDay.exe SHA-256: {identity['exe_sha256']}",
        f"Release C++ DLL SHA-256: {identity['dll_sha256']}",
        *rows, "",
    ])
    known = "\n".join([
        "Known issues and scope",
        *rows,
        "Normal double-click does not opt into the experimental full C++ owner.",
        "Native Raven defense can refuse ordinary fractional movement and selected attack orders; "
        "the automated command journal does not demonstrate arbitrary mouse controls.",
        "Native admission is scenario-specific and may refuse an unsupported situation.",
        "Windows checks used clean profiles and game command transport, not manual mouse, "
        "visual, performance, resume, or entire-campaign acceptance.",
        "This internal beta is not an update for an installed copy.",
        "",
    ])
    readme = "\n".join([
        "BLACK DAY — ВНУТРЕННЯЯ WINDOWS-БЕТА",
        f"Проверенные сценарии: {', '.join(with_evidence)}.",
        "1. Распакуй всё в новую папку. Не запускай EXE из архива.",
        "2. Оставь DLL рядом с BlackDay.exe. Для обычной игры запусти BlackDay.exe "
        "и создай отдельный профиль кампании. Не запускай BlackDayUpdater.exe для этой беты.",
        "3. Для проверки C++ из PowerShell в этой папке:",
        r"   & .\BlackDay.exe -- --experimental-native-defense --experimental-native-assault",
        "   Игра сама решает, допускает ли ситуацию нативное ядро. Флаг не гарантирует C++.",
        "В сюжетной кампании первая осада — Raven Keep. После её победного завершения "
        "на карте открывается Ridge Pass (штурм). Проверки использовали две отдельные карты в Day 1, "
        "не полный переход между ними.",
        "Ограничения, номер коммита и фактические результаты: BUILD_INFO.txt и KNOWN_ISSUES.txt.",
        "",
    ])
    out.mkdir(parents=True, exist_ok=False)
    final = out / f"BlackDay-{version}-InternalBeta-Windows-x64.zip"
    notes = {"BUILD_INFO.txt": build_info, "KNOWN_ISSUES.txt": known, "README.txt": readme}
    with zipfile.ZipFile(final, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        for name, data in members.items():
            archive.writestr(name, data)
        for name, doc in notes.items():
            archive.writestr(name, doc.encode("utf-8"))
    with zipfile.ZipFile(final) as verify:
        if any(verify.read(name) != data for name, data in members.items()):
            raise rc.CheckError("final documented ZIP changed the verified runtime bytes")
    digest = rc.sha256(final.read_bytes())
    (out / "SHA256SUMS.txt").write_text(f"{digest}  {final.name}\n", encoding="utf-8")
    (out / "delivery.json").write_text(json.dumps({
        "scope": scope, "commit": commit, "zip": final.name, "sha256": digest,
        "runtime_sha256": input_facts["sha256"], "verified_missions": with_evidence,
        "results": rows,
    }, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return final


def main():
    parser = argparse.ArgumentParser()
    for arg in ("candidate", "manifest", "reports", "out"):
        parser.add_argument("--" + arg, type=Path, required=True)
    parser.add_argument("--commit", required=True)
    parser.add_argument("--accepted-mission", choices=MISSIONS, action="append", required=True)
    args = parser.parse_args()
    try:
        pack(args.candidate, args.manifest, args.reports, args.commit, args.out, args.accepted_mission)
    except (OSError, ValueError, TypeError, KeyError, rc.CheckError) as exc:
        parser.exit(1, f"Internal beta withheld: {exc}\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
