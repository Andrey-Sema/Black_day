#!/usr/bin/env python3
"""Audit the author-approved Woyens plan against the current actual catalogue.

This validates authored allocations only. It never claims that scheduled actors
have landed, that the enemy spent a budget before defeat, or that a battle won.
Actual native deployed/paid receipts and replay are separate tests.
"""
import argparse
import collections
import csv
import json
from pathlib import Path

SIDES = ('east', 'north', 'south')
WAVE_STARTS = (15, 120, 300, 420, 540)
WAVE_BUDGETS = (5000, 7000, 70000, 60000, 58000)


def load(root: Path):
    with (root / 'data/units.csv').open(encoding='utf-8') as source:
        units = {r['id']: r for r in csv.DictReader(line for line in source if not line.startswith('#') and line.strip())}
    rules = json.loads((root / 'data/rules.json').read_text())
    prologue = json.loads((root / 'data/prologue.json').read_text())
    return units, rules['director']['engine_cost'], {r['id']: r for r in prologue['strategic_sieges']}


def verify(root: Path):
    units, engines, sieges = load(root)
    assert set(sieges) == {'woyens_first_siege', 'woyens_second_siege'}
    results = {}
    for scene_id, scene in sieges.items():
        first = scene_id == 'woyens_first_siege'
        assert scene['days'] == 3
        daily, wave_costs = {}, collections.Counter()
        army = collections.Counter()
        side_costs = collections.Counter()
        formations = collections.Counter()
        for day in scene['calendar']:
            number, clock = day['day'], day['clock']
            assert 1 <= number <= 3 and number not in daily
            exact = day['exact_script']
            assert day['vanguard'] == 0
            assert 0 < len(day['marches']) <= 128
            assert exact['max_tier'] == 3 if first else exact['min_tier'] == 3
            budget = 0
            actors = 0
            for row in day['marches']:
                kind, n, at, side = row['kind'], row['men'], row['at'], row['from']
                assert isinstance(n, int) and n > 0 and 0 <= at < clock and side in SIDES
                if kind == 'general':
                    assert not first and at == WAVE_STARTS[2] and side == 'east' and n == 1
                    info = units['drill_captain']
                    assert int(info['tier']) >= 3
                    cost = n * int(info['cost_gold'])
                    army['general'] += n
                    army['fighters'] += n
                    actors += n
                    wave = 2
                elif kind in engines:
                    assert kind in ('ballista',) if first else kind in ('catapult', 'ballista')
                    cost = n * engines[kind]
                    army[kind] += n
                    if not first:
                        wave = max(i for i, start in enumerate(WAVE_STARTS) if at >= start)
                        assert wave >= 2
                        assert at == WAVE_STARTS[wave] + (60 if kind == 'ballista' else 0)
                        formations[wave, side, kind] += n
                else:
                    info = units[kind]
                    tier, size = int(info['tier']), int(info['squad_size'])
                    assert exact['min_tier'] <= tier <= exact['max_tier']
                    assert tier <= 3 if first else tier >= 3
                    assert n % size == 0 and n // size <= 1000
                    cost = (n // size) * int(info['cost_gold'])
                    army['fighters'] += n
                    army['squads'] += n // size
                    actors += n
                    if not first:
                        wave = max(i for i, start in enumerate(WAVE_STARTS) if at >= start)
                        assert at == WAVE_STARTS[wave]
                if not first:
                    wave_costs[wave] += cost
                side_costs[side] += cost
                budget += cost
            assert budget == exact['budget'], (scene_id, number, budget, exact['budget'])
            assert actors <= day['crowd'], (scene_id, number, actors, day['crowd'])
            daily[number] = budget
        assert sum(daily.values()) == (12000 if first else 200000)
        if first:
            assert daily == {1: 3000, 2: 4000, 3: 5000}
            assert army['ballista'] == 2 and army['catapult'] == 0
            assert side_costs['south'] < side_costs['north']
        else:
            assert daily == {3: 200000}
            assert tuple(wave_costs[i] for i in range(5)) == WAVE_BUDGETS
            assert army['ballista'] == army['catapult'] == 9
            assert army['general'] == 1
            for i in (2, 3, 4):
                for side in SIDES:
                    for machine in ('catapult', 'ballista'):
                        assert formations[i, side, machine] == 1
        results[scene_id] = {'allocated_gold': sum(daily.values()), 'days': daily, 'wave_gold': dict(wave_costs), 'army': dict(army), 'side_gold': dict(side_costs)}
    return results


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[2])
    result = verify(parser.parse_args().root)
    print(json.dumps(result, ensure_ascii=False, indent=2, sort_keys=True))
