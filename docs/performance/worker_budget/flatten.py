"""Flatten only the extra 600-fighter trial. Use an empty output directory."""
import csv
import json
from pathlib import Path
import sys

ATTRS = "n view arm warm ticks initial checksum events changed seen missed".split()
STATS = "mean_us p50_us p95_us p99_us".split()
PHASES = ("step queue input dispatch_or_inline gather wait join clip_sum "
          "overlap_sum after main_marks pair wall render end").split()
CPU = "elapsed user system peak_kib average_logical_cpus voluntary involuntary".split()


def export(folder, out):
    samples = [["run", *ATTRS, *[k+"_"+p for k in PHASES for p in STATS]]]
    signatures = [["run", *ATTRS, "sha256"]]
    process = [["run", *CPU]]
    runs = ["trial-"+str(i)+"-"+arm for i in (1, 2, 3) for arm in ("2", "ref")]
    for run in runs + ["verification"]:
        path = folder / ("rel-"+run+".jsonl")
        lines = path.read_text(encoding="utf-8").splitlines()
        if len(lines) != (4 if run == "verification" else 2):
            raise ValueError(f"Incomplete {run}")
        for line in lines:
            row = json.loads(line)
            base = [run, *[row[k] for k in ATTRS]]
            if run == "verification":
                signatures.append([*base, row["digest"]])
            else:
                samples.append([*base, *[row["stats"].get(k, {}).get(p, "")
                                         for k in PHASES for p in STATS]])
        if run != "verification":
            times = json.loads(path.with_suffix(".cpu").read_text(encoding="utf-8"))
            process.append([run, *[times[k] for k in CPU]])
    out.mkdir(exist_ok=False)
    for name, rows in (("samples", samples), ("signatures", signatures), ("process", process)):
        with (out / (name+".csv")).open("x", encoding="utf-8", newline="") as f:
            csv.writer(f, lineterminator="\n").writerows(rows)


if __name__ == "__main__":
    export(Path(sys.argv[1]), Path(sys.argv[2]))
