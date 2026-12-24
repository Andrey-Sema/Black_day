"""Read-only check of the import staging folder against approved atlas receipts."""
from argparse import ArgumentParser
from hashlib import sha256
import json
from pathlib import Path

from PIL import Image

from score_gate import receipt


W, H, COLS = 192, 144, 6
TAGS = ('', '_attack2', '_front', '_front_attack2', '_back', '_back_attack2')
FACTIONS = ('erenwald', 'sarven')


def require(condition, label):
    if not condition:
        raise ValueError(label)


def check_variant(folder, kind, approved):
    prefix = f'unit_{kind}'
    crop = json.loads((folder / f'{prefix}_crop.json').read_text())
    require(isinstance(crop, list) and len(crop) == 4 and all(type(z) is int for z in crop),
            'invalid crop descriptor')
    x, y, w, h = crop
    require(0 <= x < x + w <= W and 0 <= y < y + h <= H, 'bad logical crop bounds')
    # Actual Godot procedural shadow minimum bounds, including linear texture padding.
    require(x <= 9 and y <= 109 and x + w >= 120 and y + h >= H, 'cuts shadow or padding')
    require(x <= 64 < x + w and y <= 121 < y + h, 'cuts planted support point')
    files = {}
    body_frames = 0
    for tag in TAGS:
        rows = 1 if tag.endswith('attack2') else 7
        for part in ('atlas', 'mask'):
            p = folder / f'{prefix}{tag}_{part}.png'
            files[p.name] = {'sha256': sha256(p.read_bytes()).hexdigest()}
            with Image.open(p) as image:
                require(image.mode == 'RGBA' and image.size == (W * COLS, H * rows), p.name)
                alpha = image.getchannel('A')
                for r in range(rows):
                    for c in range(COLS):
                        bounds = alpha.crop((W*c,H*r,W*(c+1),H*(r+1))).getbbox()
                        require(bounds is not None, f'empty {p.name} cell ({c},{r})')
                        l, t, rr, b = bounds
                        require(x+2 <= l and y+2 <= t and x+w-2 >= rr and y+h-2 >= b,
                                f'visible pixel or 2px sampling pad cut: {p.name} ({c},{r})')
            if part == 'atlas':
                body_frames += rows*COLS
    observed = receipt({'records': [{'files': files}]})
    require(observed == approved, f'painted revision changed: expected {approved}, got {observed}')
    require(body_frames == 144, f'expected 144 frames, found {body_frames}')
    return dict(crop=crop, receipt=observed, body_frames=body_frames, pngs=len(files),
                full_rgba8_bytes=2*body_frames*W*H*4, cropped_rgba8_bytes=2*body_frames*w*h*4)


def run():
    p = ArgumentParser(description=__doc__)
    p.add_argument('folder', type=Path, help='image staging root, with erenwald/ and sarven/')
    p.add_argument('gate', type=Path, help='authoritative stage receipt gate')
    p.add_argument('--prior-gate', action='append', default=[], type=Path,
                   help='also require these accepted packets to remain byte-identical')
    p.add_argument('--expected-types', type=int, help='fail if the accepted gate contains another count')
    p.add_argument('--out', type=Path, required=True)
    a = p.parse_args()
    accepted = set()
    approvals = []
    for gate in [*a.prior_gate, a.gate]:
        data = json.loads(gate.read_text())
        approved_types = {k for k, passing in data['types'].items() if passing}
        require(accepted.isdisjoint(approved_types), f'overlapping approved types in gate {gate.name}')
        accepted.update(approved_types)
        approvals.extend(z for z in data['appearances'] if z['kind'] in approved_types)
    require({(z['kind'], z['faction']) for z in approvals} == {(k, f) for k in accepted for f in FACTIONS}
            and len(approvals) == len(accepted) * 2, 'need two distinct approvals per type')
    staging = {f: {p.name.removeprefix('unit_').removesuffix('_crop.json')
                   for p in (a.folder/f).glob('unit_*_crop.json')} for f in FACTIONS}
    errors = [f'{f}: missing {sorted(accepted-kinds)}, extra {sorted(kinds-accepted)}'
              for f,kinds in staging.items() if kinds != accepted]
    if a.expected_types is not None and len(accepted) != a.expected_types:
        errors.append(f'expected {a.expected_types} approved types in gate, found {len(accepted)}')
    rows = []
    for rec in approvals:
        kind, f = rec['kind'],rec['faction']
        if kind not in accepted or kind not in staging[f]:
            continue
        try:
            require(rec['accepted'] and rec['technical'] and rec['exact_144'], 'inconsistent gate')
            rows.append(dict(kind=kind, faction=f,
                             **check_variant(a.folder/f, kind, rec['receipt'])))
        except (ValueError, OSError) as exc:
            errors.append(f'{kind}/{f}: {exc}')
    for f in FACTIONS:
        actual = {p.name for p in (a.folder/f).glob('unit_*.png')}
        expected = {f'unit_{k}{tag}_{part}.png' for k in accepted for tag in TAGS for part in ('atlas','mask')}
        if actual - expected:
            errors.append(f'{f} unexpected image(s): {sorted(actual-expected)}')
    result = dict(expected_types=len(accepted), verified_appearances=len(rows), appearances=rows,
                  errors=errors,
                  body_frames=sum(r['body_frames'] for r in rows),
                  pngs=sum(r['pngs'] for r in rows),
                  full_rgba8_bytes=sum(r['full_rgba8_bytes'] for r in rows),
                  cropped_rgba8_bytes=sum(r['cropped_rgba8_bytes'] for r in rows))
    a.out.write_text(json.dumps(result, ensure_ascii=False, indent=2)+'\n')
    print(f'{result["verified_appearances"]}/{len(accepted)*2} exact imported variants; '
          f'{result["pngs"]} PNG; {result["body_frames"]} frames; {len(errors)} errors')
    for e in errors:
        print(e)
    return bool(errors)


if __name__ == '__main__':
    raise SystemExit(run())
