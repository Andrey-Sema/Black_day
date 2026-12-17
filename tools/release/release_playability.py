import argparse
import json
import os
import re
import subprocess
from pathlib import Path

import release_check as rc

CASES = {
    'raven': ('raven_keep', 'defense', 1026, False, 8, 'defense-v22'),
    'ridge': ('ridge_pass', 'assault', 208, True, 16, 'siege-v18'),
}


def need(ok, reason):
    if not ok:
        raise rc.CheckError(reason)


def title_evidence(trace, log):
    def tail(p):
        if not p.is_file():
            return []
        return p.read_text(encoding='utf-8', errors='replace').splitlines()[-20:]
    return {'trace_tail': tail(trace), 'log_tail': tail(log)}


def menu(exe, out, n):
    profile = out / 'profiles' / f'title-{n}'
    profile.mkdir(parents=True)
    log = out / f'title-{n}.log'
    trace = log.with_suffix('.trace')
    argv = [str(exe), '--windowed', '--resolution', '640x360', '--audio-driver',
            'Dummy', '--log-file', str(log), '--', '--release-playability-title',
            f'--bench-startup-trace={trace}']
    try:
        proc = subprocess.run(argv, cwd=exe.parent, env=rc.profile_env(profile),
                              capture_output=True, timeout=120, check=False)
    except subprocess.TimeoutExpired as exc:
        log.with_suffix('.console.txt').write_bytes((exc.stdout or b'') + (exc.stderr or b''))
        raise rc.CheckError(f'title launch {n} timed out: {title_evidence(trace, log)}') from exc
    log.with_suffix('.console.txt').write_bytes(proc.stdout + proc.stderr)
    rendered = sum(s.endswith(' release.title_rendered') for s in
                   trace.read_text(encoding='utf-8').splitlines()) if trace.is_file() else 0
    lines = log.read_text(encoding='utf-8', errors='replace') if log.is_file() else ''
    errors = rc.ERRORS.search(lines + (proc.stdout + proc.stderr).decode('utf-8', 'replace'))
    need(proc.returncode == 0 and rendered == 1 and not errors,
         f'title launch {n}: exit {proc.returncode}, menu markers {rendered}, errors {bool(errors)}; '
         f'{title_evidence(trace, log)}')
    return {'launch': n, 'menu_rendered': True, 'exit': proc.returncode}


def prepare_scenario(source, out, key):
    scenario = rc.write_scenario(source, out, key, 8, 60)
    spec = json.loads(scenario.read_bytes())
    need(re.fullmatch(r"[a-z0-9_-]{1,28}", spec["name"]),
         "generated scenario name is outside the game's story ID limit")
    return scenario, spec


def verify(a, out, result):
    need(os.name == 'nt', 'requires actual hosted Windows, not Wine')
    mission, mode, seed, expedition, count, domain = CASES[a.mission]
    commit = rc.full_sha(a.commit)
    manifest = json.loads(a.manifest.read_bytes())
    result['zip'], problems = rc.read_zip(a.zip, manifest)
    need(not problems, '; '.join(problems))
    folder = rc.unpack(a.zip, out / 'extracted')
    exe, dll = folder / rc.EXE, (folder / rc.DLL).read_bytes()
    _, problems = rc.identity(exe.read_bytes(), dll, commit)
    need(not problems, '; '.join(problems))
    source = Path(__file__).resolve().parents[1] / 'bench' / 'scenarios' / f'{mission}_contact.json'
    scenario, spec = prepare_scenario(source, out, a.mission)
    signed = json.loads(Path(spec['save']).read_bytes())['profile']
    state = json.loads(signed['battle'])['state']
    orders = spec['journal']['orders']
    need(state['story'] == mission and state['day'] == 1 and state['phase'] == 0
         and state['expedition'] is expedition and state['seed'] + 137 == seed
         and spec['journal']['seed'] == seed and len(orders) == count,
         'wrong mission, Day 1 profile, mode, seed or stock order count')
    if expedition:
        kinds = [o['type'] for o in orders]
        need(kinds.count('story_assault') == 4 and kinds.count('attack_move') == 12,
             'Ridge requires the checked-in engine and squad assault orders')
    spec['battle'].update(skip_speed=1, speed=1, warmup_s=1, stop_after_window=False)
    spec['finish'].update(speed=3, max_s=540)
    spec['day_change']['switch_max_s'] = 150
    spec['max_s'] = 720
    raw = (json.dumps(spec, indent=2) + '\n').encode('utf-8')
    scenario.write_bytes(raw)
    result['fixture'] = {'mission': mission, 'mode': mode, 'seed': seed,
                         'source': source.name, 'sha256': rc.sha256(raw)}
    original_profile = rc.player_folder()
    before = rc.listing(original_profile)
    try:
        for n in (1, 2):
            result['title'].append(menu(exe, out, n))
        run = rc.play(exe, scenario, out, mission, commit, mode, 780,
                      extra_args=('--bench-release-playability',))
        facts, problems = rc.run_problems(run, commit, manifest['version'], rc.sha256(dll), folder,
                                         expect_cpp=not expedition)
        result['battle'] = facts
        need(not problems, '; '.join(problems))
        report = run['report']
        m = report['meta']
        need(m.get('scenario_sha256') == rc.sha256(raw) and m.get('journal_orders') == count
             and m.get('battle_seed') == seed
             and re.fullmatch(r'[0-9a-f]{64}', str(m.get('journal_sha256', ''))),
             'the game did not accept the complete stock command journal')
        result['accepted_orders'] = orders
        changes = [s for s in report['segments'] if s.get('kind') == 'day_change']
        phases = [(s.get('phase_from'), s.get('phase_to')) for s in changes]
        result['phases'] = phases
        end_phase = phases[1][1] if len(phases) == 2 else ''
        assault_dawn = expedition and end_phase == 'morning' and changes[1].get('settled_day') == 2
        need(len(phases) == 2 and phases[0] == ('morning', 'assault')
             and phases[1][0] == 'assault'
             and (end_phase in ('night', 'victory', 'defeat') or assault_dawn),
             'normal first-day settlement was not observed')
        history = Path(run['profile']).joinpath(*rc.USER_DATA, 'battle-history.jsonl')
        rows = [json.loads(s) for s in history.read_text(encoding='utf-8').splitlines() if s.strip()]
        need(len(rows) == 1, 'expected exactly one recorded real battle terminal')
        h, b = rows[0], facts['battle']
        need(h.get('schema') == h.get('day') == 1 and h.get('seed') == seed
             and h.get('mission') == mission and type(h.get('winner')) is int
             and h['winner'] in (0, 1) and type(h.get('ticks')) is int
             and h['ticks'] >= b['to_tick'], 'terminal did not come from this actual Day 1 battle')
        result['terminal'] = {k: h[k] for k in ('day', 'seed', 'mission', 'ticks', 'winner', 'checksum')}
        digest = str(h.get('checksum', ''))
        reason = (rc.battle_of(report) or {}).get('cpp_core_reason')
        need(b.get('cpp_core_requested') is True, 'native route was not requested')
        if (b.get('cpp_core_admitted') is True and b['sim_path'] == 'cpp'
                and b['cpp_ticks'] == b['ticks_observed'] > 0
                and re.fullmatch(domain + r':[0-9a-f]{64}', digest)):
            result.update(route='cpp', native_ticks_at_terminal=h['ticks'])
        elif (expedition and b.get('cpp_core_admitted') is False and b['cpp_ticks'] == 0
              and b['sim_path'] != 'cpp' and reason and re.fullmatch(r'-?\d+', digest)):
            result.update(route='documented_gdscript_fallback', native_ticks_at_terminal=0,
                          fallback_reason=reason)
        else:
            raise rc.CheckError('native terminal receipt or explicit Ridge GDScript fallback missing')
    finally:
        need(before == rc.listing(original_profile), 'ordinary profile changed')


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--mission', choices=CASES, required=True)
    p.add_argument('--commit', required=True)
    for name in ('zip', 'manifest', 'out'):
        p.add_argument('--' + name, type=Path, required=True)
    a = p.parse_args()
    out = a.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    result = {'commit': a.commit, 'mission': a.mission, 'title': [], 'ok': False}
    try:
        verify(a, out, result)
        result['ok'] = True
    except (OSError, ValueError, TypeError, KeyError, subprocess.TimeoutExpired, rc.CheckError) as exc:
        result['failure'] = str(exc) or type(exc).__name__
    (out / 'report.json').write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
    lines = ['# Windows release playability', f'Mission: {a.mission}; commit: {a.commit}',
             f'Gate: {"PASS" if result["ok"] else "FAIL"}']
    for key in ('fixture', 'title', 'phases', 'terminal', 'route', 'native_ticks_at_terminal',
                'fallback_reason', 'failure'):
        if key in result:
            lines.append(f'{key}: {result[key]}')
    (out / 'report.md').write_text('\n'.join(lines) + '\n', encoding='utf-8')
    print('\n'.join(lines))
    return 0 if result['ok'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
