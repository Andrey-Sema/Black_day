import json
import sys
from pathlib import Path

prefix = sys.argv[1]
d = {}
for path in Path("results").glob("rel-" + prefix + "*.jsonl"):
    for line in path.read_text().splitlines():
        r = json.loads(line)
        key = r["n"], r["view"]
        arms = d.setdefault(key, {})
        assert r["arm"] not in arms
        arms[r["arm"]] = tuple(r[k] for k in (
            "initial", "checksum", "events", "changed", "seen", "missed", "digest"
        ))
assert d
expected = set(sys.argv[2:]) if len(sys.argv) > 2 else {"ref", "0", "1", "2"}
for key, data in d.items():
    assert set(data) == expected and len(set(data.values())) == 1, (key, data)
print("matched", len(d))
