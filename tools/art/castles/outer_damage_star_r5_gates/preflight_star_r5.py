"""Pin the proven canonical, R4 actor and R5 physical input files."""
import argparse
import hashlib
import json
from pathlib import Path

p = argparse.ArgumentParser(description=__doc__)
for k in ("repo", "r2", "r3", "r4", "r5", "support", "endcap-plan",
          "legacy", "endcap", "support-helper", "garden-helper", "owner",
          "proof", "wall-manifest", "actor-manifest"):
    p.add_argument("--" + k, type=Path, required=True)
a = p.parse_args()


def check(path, expected):
    actual = hashlib.sha256(path.read_bytes()).hexdigest()
    assert actual == expected, (str(path), actual, expected)


proof = json.loads(a.proof.read_text())
for path, sha in proof['static_sources'].items():
    check(a.legacy/path if path == 'bake_gate_pair_layers_all.py' else a.repo/path, sha)
for state, sha in proof['state_plan_sha256'].items():
    check(a.r2/f'ruin_{state}.json', sha)
for key, path in (('legacy', a.legacy/'outer_breach_rubble.py'), ('R5_endcaps', a.endcap),
                  ('R5_support', a.support_helper), ('R5_garden', a.garden_helper)):
    check(path, proof['bank_recipe_sha256'][key])
check(a.wall_manifest, proof['wall_source_manifest_sha256'])
for name, sha in json.loads(a.wall_manifest.read_text()).items():
    check(a.r5/name, sha)
check(a.r3/'star_2.json', '662f5e7ed4e400930fd9f6b855f4e28b3a27fc45827c672e293c5bc399038ed7')
check(a.r2/'star_2.json', '11eb083334d27e3373e034558d5c3229dee7b443b8682635ff03d0b5efb15ada')
check(a.endcap_plan, '289b6cb07dd240bdcc5f1eed3eb17e6c1b39c9a5b57826ac0f248db100e80e74')
check(a.support, 'd0ce69c93d8db64ea131016396e6efc442222dafe253ff53138743b92d124549')
check(a.owner, 'c82edbc2e5462dc843a0c778a34bbb6a9cabe354b0991e67a203a3753bf7d49c')
for row in (a.legacy/'production.sha256').read_text().splitlines():
    sha, name = row.split()
    check(a.r4/'production'/name, sha)
for gate, files in json.loads(a.actor_manifest.read_text())['immutable'].items():
    for name, sha in files.items():
        check(a.r4/'initial-raw'/gate/name, sha)
print('Known canonical source, R4 actors and R5 wall/bank inputs: exact.')
