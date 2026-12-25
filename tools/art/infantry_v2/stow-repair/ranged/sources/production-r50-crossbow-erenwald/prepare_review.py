"""Merge only completed, source-pinned ranged proof packages into one review."""
from __future__ import annotations
import argparse
from hashlib import sha256
import json
from pathlib import Path
import shutil

SOURCES={"archer":"production-r46",
         "crossbowman":"production-r49-crossbow",
         "pavise":"production-r48-pavise"}
FACTIONS=("erenwald","sarven")


def verified_sources(revision):
    manifest=revision/"source.sha256"
    for line in manifest.read_text().splitlines():
        digest,name=line.split(maxsplit=1)
        f=revision/"source"/name.strip()
        if sha256(f.read_bytes()).hexdigest()!=digest:
            raise SystemExit(f"Source checksum mismatch: {f.name}")
    return manifest


def stage(root, stage_root):
    report=[]; totals={}; credits=[]
    for role,rev in SOURCES.items():
        source=root/rev
        manifest=verified_sources(source)
        for fac in FACTIONS:
            key=f"{fac}_{role}"
            proof=source/"log"/f"{key}.complete"
            if not proof.is_file() or proof.read_text().strip()!=key:
                continue
            target=stage_root/"factions"/fac
            target.mkdir(parents=True,exist_ok=True)
            src=source/"atlases"/"factions"/fac
            files=list(sorted(src.glob(f"unit_{role}_*.png")))
            if len(files)!=12:
                raise SystemExit(f"{key}: expected 12 verified files; found {len(files)}")
            for p in files:
                shutil.copy2(p,target/p.name)
                description="оригинальный ассет Black Day; Blender, общий анатомический риг, Sol 6.2 (AI-assisted)"
                route=f"assets/art/units/army/factions/{fac}/{p.name}"
                credits.append(f"| `{route}` | {description} | собственность проекта | 2026-12-24 |")
            model=source/"frames"/key/f"{key}.blend"
            dest=stage_root/"editable"/role
            dest.mkdir(parents=True,exist_ok=True)
            staged=dest/model.name
            raw_sha=sha256(model.read_bytes()).hexdigest()
            marker=dest/f"{key}_original.sha256"
            if not staged.exists() or not marker.exists() or marker.read_text().strip()!=raw_sha:
                shutil.copy2(model,staged)
                marker.write_text(raw_sha+"\n")
            manifest_out=stage_root/"sources"/rev
            manifest_out.mkdir(parents=True,exist_ok=True)
            shutil.copy2(manifest, manifest_out/manifest.name)
            for p in (source/"source").iterdir():
                if p.is_file() and p.suffix in (".py",".sh"):
                    shutil.copy2(p,manifest_out/p.name)
            q=source/"atlases"/f"{key}_sprite_qa.json"
            m=stage_root/"qa"
            m.mkdir(parents=True,exist_ok=True)
            shutil.copy2(q,m/q.name)
            entry={"faction":fac,"kind":role,"directory":f"factions/{fac}",
                   "ranged":role!="pavise","source":rev}
            pose=m/f"{key}_pose.json"
            if pose.is_file() and json.loads(pose.read_text()).get("source_sha256")==sha256(staged.read_bytes()).hexdigest():
                entry["pose_report"]=str(pose.relative_to(stage_root))
            report.append(entry)
            totals[key]={"sprites":len(files),"bytes":sum(p.stat().st_size for p in files),"source":rev}
    stage_root.mkdir(parents=True,exist_ok=True)
    (stage_root/"audit_manifest.json").write_text(json.dumps(report,indent=2)+"\n")
    (stage_root/"pack_receipt.json").write_text(json.dumps(totals,indent=2)+"\n")
    (stage_root/"CREDITS_ROWS.md").write_text("\n".join(sorted(credits))+"\n",encoding="utf-8")
    print(json.dumps(totals,indent=2))
    print(f"{len(report)}/6 verified appearances staged; this is not artistic acceptance.")


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("root",type=Path)
    p.add_argument("out",type=Path)
    ns=p.parse_args()
    stage(ns.root,ns.out)


if __name__=="__main__":
    main()
