#!/usr/bin/env python3
"""Compare same later-player matrix records across the two native ABI candidates."""
from __future__ import annotations

import argparse
import collections
import json
import pathlib

INPUT_KEYS = frozenset({
    'id', 'source', 'source_sha', 'prepared_sha', 'scene', 'challenge', 'day',
    'night', 'battle_seed', 'policy', 'initial_gold', 'initial_roster',
    'ready_gold', 'ready_roster', 'prep', 'prep_accepted', 'prep_refused',
    'gate', 'gate_hp', 'gate_side', 'units', 'field_walls', 'field_towers',
})
OLD_DEFECT_CASE = 'salt2n-support'


def read(path: pathlib.Path) -> tuple[dict, dict]:
    cases = {}
    total = None
    for line in path.read_text().splitlines():
        if line.startswith('LATER_CASE '):
            row = json.loads(line[len('LATER_CASE '):])
            case_id = row['id']
            if case_id in cases:
                raise ValueError(f'{path}: duplicate case {case_id}')
            cases[case_id] = row
        elif line.startswith('LATER_TOTAL '):
            if total is not None:
                raise ValueError(f'{path}: duplicate LATER_TOTAL')
            total = json.loads(line[len('LATER_TOTAL '):])
    if total is None or total['count'] != 42 or len(cases) != 42:
        raise ValueError(f'{path}: must contain all 42 cases and final LATER_TOTAL')
    if collections.Counter(row['status'] for row in cases.values()) != total['statuses']:
        raise ValueError(f'{path}: summary does not match cases')
    return cases, total


def changes(a, b, ignore=()):
    return sorted(key for key in (a.keys() | b.keys()) - set(ignore) if a.get(key) != b.get(key))


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('abi98', type=pathlib.Path)
    p.add_argument('abi99', type=pathlib.Path)
    p.add_argument('--out', type=pathlib.Path)
    args = p.parse_args()
    old, ot = read(args.abi98)
    new, nt = read(args.abi99)
    if [ot['abi'], nt['abi']] != [98, 99] or list(old) != list(new):
        raise ValueError('Expected same ordered 42 case IDs, ABI98 and ABI99')
    if ot['statuses'] != {'checkpoint': 41, 'unexplained_refusals': 1}:
        raise ValueError('Expected exact red baseline: 41 clean and one unexplained refusal')
    clean, differing, input_changes, proof_changes, failed = [], {}, {}, [], []
    exact_records_including_proof = 0
    for case_id, a in old.items():
        b = new[case_id]
        changed = changes(a, b, {'ms', 'proof'})
        changed_input = sorted(INPUT_KEYS.intersection(changed))
        if changed_input:
            input_changes[case_id] = changed_input
        if changed:
            differing[case_id] = changed
        elif case_id != OLD_DEFECT_CASE:
            clean.append(case_id)
        if a['proof'] != b.get('proof'):
            proof_changes.append(case_id)
        elif not changed:
            exact_records_including_proof += 1
        if not (
            b['status'] == b['execution'] == 'checkpoint' and b['admission'] == 'admitted'
            and b['replay'] == 'verified' and b['tick'] == b['native_ticks'] == 720
            and b['winner'] == -1 and b['receipt'] == 'not_run'
            and b['dropped'] == 0 and not b['refused'] and not b['unexplained_refusals']
        ):
            failed.append(case_id)
    a, b = old[OLD_DEFECT_CASE], new[OLD_DEFECT_CASE]
    old_hire = [c for c in a['orders'] if c['action'] == 'raid_hire']
    new_hire = [c for c in b['orders'] if c['action'] == 'raid_hire']
    hire_corrected = (len(old_hire) == len(new_hire) == 1
                      and old_hire[0]['command'] == new_hire[0]['command']
                      and not old_hire[0]['accepted'] and new_hire[0]['accepted']
                      and not new_hire[0]['reason'] and not new_hire[0]['local'])
    audit = {
        'abi98': ot, 'abi99': nt,
        'input_identical': len(old) - len(input_changes), 'input_changes': input_changes,
        'unchanged_case_records_without_ms_or_proof': len(clean),
        'exact_case_records_including_proof_without_ms': exact_records_including_proof,
        'differing_records_without_ms_or_proof': differing,
        'proof_hash_changed': proof_changes,
        'failed_clean_checkpoint_contract': failed,
        'former_medic_defect': {
            'case': OLD_DEFECT_CASE,
            'corrected_same_paid_order': hire_corrected,
            'old_hire_order': old_hire,
            'new_hire_order': new_hire,
            'old_accepted': a['accepted'], 'new_accepted': b['accepted'],
            'old_proof': a['proof'], 'new_proof': b.get('proof'),
            'new_moves': [c for c in b['orders'] if c['action'] == 'move'],
            'existing_squad_and_gate_observations_identical': a['observations'] == b['observations'],
        },
    }
    output = json.dumps(audit, ensure_ascii=False, indent=2) + '\n'
    if args.out:
        args.out.write_text(output)
    print(output, end='')
    # Do not silently pass changes beyond the expected medic case; diagnose first.
    return int(bool(input_changes or failed or not hire_corrected or len(clean) != 41))


if __name__ == '__main__':
    raise SystemExit(main())
